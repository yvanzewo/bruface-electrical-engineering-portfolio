;========================================================
; Final calculator project
; ATmega328P
;
; Features:
; - 4x4 keypad scanned with the 2-step method on PORTD
; - 16-character LED matrix display
; - Multiple operations with operator precedence
; - Nested parentheses
; - Decimal input with up to two fractional digits
; - Signed 32-bit Q17.15 fixed-point evaluation
; - Backspace by long press on SW15
; - Error indication on display and buzzer
; - One-row-per-interrupt screen multiplexing with Timer0
;
; Key mapping:
;   SW1=7   SW2=8   SW3=9   SW4=+
;   SW5=4   SW6=5   SW7=6   SW8=-
;   SW9=1   SW10=2  SW11=3  SW12=x
;   SW13=context key for parentheses/decimal point
;   SW14=0  SW15 short='=' / long=BACKSPACE  SW16=/
;========================================================

.INCLUDE "m328pdef.inc"

;========================================================
; Constants
;========================================================
.EQU TIMER0_RELOAD = 6            ; ~1 ms hardware dwell per row with prescaler 64
.EQU KEY_NONE      = 0xFF
.EQU KEY_PAREN      = 0xFE         ; SW13 parenthesis action (long press while entering a number)
.EQU KEY_DECIMAL    = 0xFD         ; software-only key code for decimal point
.EQU KEY_BACKSPACE  = 0xFC         ; software-only key code for long SW15 press
.EQU DEBOUNCE_TICKS = 10           ; key must stay stable about 10 ms
.EQU PAREN_LONG_TICKS = 120        ; ~120 ms: long SW13 press closes a parenthesis
.EQU BACKSPACE_LONG_TICKS = 180    ; ~180 ms: long SW15 press removes previous character


; Timer1 buzzer constants
; PB1 = OC1A. Toggle OC1A in CTC mode to generate the sound.
; f = F_CPU / (2 * N * (1 + OCR1A))
; with F_CPU = 16MHz, N = 8, OCR1A = 2272 gives about 440 Hz
.EQU OCR1A_BUZZER  = 2272
.EQU BUZZER_TICKS  = 200          ; about 200 ms with ~1 ms row service period

; Expression/evaluation limits
.EQU MAX_NUMBER_DIGITS = 8        ; total digits in one literal (decimal point not counted)
.EQU MAX_FRAC_DIGITS   = 2        ; maximum decimal digits entered after the point
.EQU VALUE_STACK_MAX   = 8        ; maximum stored fixed-point values
.EQU OP_STACK_MAX      = 8        ; maximum stored operators

; Character indices in CharTable
.EQU CH_BLANK = 0
.EQU CH_0     = 1
.EQU CH_1     = 2
.EQU CH_2     = 3
.EQU CH_3     = 4
.EQU CH_4     = 5
.EQU CH_5     = 6
.EQU CH_6     = 7
.EQU CH_7     = 8
.EQU CH_8     = 9
.EQU CH_9     = 10
.EQU CH_PLUS  = 11
.EQU CH_MINUS = 12
.EQU CH_MUL   = 13
.EQU CH_DIV   = 14
.EQU CH_EQ    = 15
.EQU CH_E     = 16
.EQU CH_R     = 17
.EQU CH_DOT   = 18               ; decimal point used for fixed-point results
.EQU CH_LPAREN= 19               ; left parenthesis (
.EQU CH_RPAREN= 20               ; right parenthesis )

; Calculator input states
.EQU ST_EXPECT_VALUE = 0          ; expression is empty, after an operator, or after "("
.EQU ST_IN_NUMBER    = 1          ; at least one digit of the current number entered
.EQU ST_AFTER_RPAREN = 2          ; a closed parenthesized value was just entered
.EQU ST_RESULT       = 3          ; result displayed
.EQU ST_ERROR        = 4          ; error displayed

;========================================================
; SRAM
;========================================================
.DSEG
charbuffer:        .BYTE 16       ; characters currently shown/entered
charbuffer_cursor: .BYTE 1
screenbuffer:      .BYTE 70       ; 7 rows x 10 bytes

; Screen multiplexing state: kept between Timer0 interrupts
screen_rowcnt:     .BYTE 1        ; current slot: 8(dummy), then 7..1
screen_rowpat:     .BYTE 1        ; one-hot row selection pattern
timer0_tick:       .BYTE 1        ; incremented every Timer0 interrupt, used for debounce timing

; Expression parser and precedence evaluator
calc_state:        .BYTE 1
expr_digit_count:  .BYTE 1        ; total number of digits in the current literal
expr_decimal_seen: .BYTE 1        ; 1 once a decimal point was entered in current literal
expr_frac_digits:  .BYTE 1        ; digits entered after decimal point (0..2)
paren_depth:       .BYTE 1        ; number of currently open parentheses during user input
value_stack:       .BYTE 32       ; 8 signed 32-bit fixed-point values (4 bytes each)
value_sp:          .BYTE 1
operator_stack:    .BYTE 8        ; operators waiting to be evaluated
operator_sp:       .BYTE 1

; Fixed-point representation:
; every evaluated value is signed 32-bit Q17.15:
;     real value = stored integer / 32768
; example: 4.66 is represented approximately by 4.66*32768
; representable real range: -65536.0 ... +65535.99997

; Temporary arithmetic/display storage
math_divisor:      .BYTE 4        ; absolute 32-bit divisor saved during fixed-point division
decimal_digits:    .BYTE 10       ; temporary reversed decimal digits for result display

buzzer_active:     .BYTE 1        ; 1 = buzzer active, 0 = off
buzzer_ticks_lo:   .BYTE 1        ; 16-bit beep-duration counter
buzzer_ticks_hi:   .BYTE 1

;========================================================
; Register aliases
;========================================================
.CSEG
.DEF temp      = R16
.DEF temp2     = R17
.DEF cnt       = R18
.DEF datareg   = R19
.DEF rowpat    = R20
.DEF rowcnt    = R21
.DEF work      = R22
.DEF work2     = R23

;========================================================
; Vectors
;========================================================
.ORG 0x0000
    RJMP init

.ORG OVF0addr
    RJMP Timer0_OVF_ISR

;========================================================
; INIT
;========================================================
init:
    ; Stack pointer for RCALL / PUSH / interrupts
    LDI temp, HIGH(RAMEND)
    OUT SPH, temp
    LDI temp, LOW(RAMEND)
    OUT SPL, temp

    ; Screen pins: PB3=SDI, PB4=LE/OE, PB5=CLK set as output
    SBI DDRB, 3
    SBI DDRB, 4
    SBI DDRB, 5

    CBI PORTB, 3
    CBI PORTB, 5
    SBI PORTB, 4                  ; outputs disabled initially

    ; Buzzer pin: PB1 = OC1A set as output
    SBI DDRB, 1
    CBI PORTB, 1                  ; buzzer off initially

    ; Start with empty display and empty calculator state
    RCALL clear_charbuffer
    RCALL clear_calc_state
    RCALL render_charbuffer_to_screenbuffer

    ; Initialize screen multiplexing state
    LDI temp, 8
    STS screen_rowcnt, temp         ; first slot is dummy row8
    LDI temp, 0x01
    STS screen_rowpat, temp         ; initial row-selection pattern

    ; Timer0 software tick for keyboard timing
    CLR temp
    STS timer0_tick, temp

    ; Initialize buzzer state
    CLR temp
    STS buzzer_active, temp
    STS buzzer_ticks_lo, temp
    STS buzzer_ticks_hi, temp

    ; Timer0 normal mode, prescaler 64
    ; One interrupt updates one row; Timer0 sets the row dwell interval
    CLR temp
    OUT TCCR0A, temp

    LDI temp, (1<<CS01) | (1<<CS00)
    OUT TCCR0B, temp

    LDI temp, (1<<TOIE0)
    STS TIMSK0, temp

    LDI temp, TIMER0_RELOAD
    OUT TCNT0, temp

    ; Timer1 for buzzer on OC1A / PB1
    ; normal output disconnected for now, CTC mode, prescaler 8
    CLR temp
    STS TCCR1A, temp

    LDI temp, (1<<WGM12) | (1<<CS11)
    STS TCCR1B, temp

    ; OCR1A = 2272 for about 440Hz when toggling OC1A
    LDI temp, HIGH(OCR1A_BUZZER)
    STS OCR1AH, temp
    LDI temp, LOW(OCR1A_BUZZER)
    STS OCR1AL, temp

    ; reset Timer1 counter
    CLR temp
    STS TCNT1H, temp
    STS TCNT1L, temp

    SEI

;========================================================
; MAIN
;========================================================
main:
main_loop:
    RCALL keyboard_scan_2step     ; R16 = pressed key or KEY_NONE
    CPI   R16, KEY_NONE
    BREQ  main_loop

    ; Store candidate key
    MOV   R24, R16

    ; Wait for debounce interval
    RCALL debounce_wait

    ; Confirm that the same key remains pressed after debounce
    RCALL keyboard_scan_2step
    CP    R16, R24
    BRNE  main_loop

    ;----------------------------------------------------
    ; SW15 now has two roles:
    ;   short press -> '='
    ;   long press  -> BACKSPACE (remove previous character)
    ; The classification is done before process_key so a long press does
    ; Classification occurs before expression processing.
    ;----------------------------------------------------
    CPI R24, CH_EQ
    BRNE main_check_sw13

    RCALL classify_sw15_equal     ; R16 = CH_EQ or KEY_BACKSPACE
    MOV R24, R16
    RJMP main_process_key

main_check_sw13:
    ;----------------------------------------------------
    ; SW13 has two roles while a number is being entered:
    ;   short press -> decimal point
    ;   long press  -> close parenthesis
    ; In other states SW13 is interpreted as a parenthesis key.
    ;----------------------------------------------------
    CPI R24, KEY_PAREN
    BRNE main_process_key

    LDS R17, calc_state
    CPI R17, ST_IN_NUMBER
    BRNE main_process_key

    RCALL classify_sw13_number    ; R16 = KEY_DECIMAL or KEY_PAREN
    MOV R24, R16

main_process_key:
    ; BACKSPACE edits the current expression instead of appending a token.

    CPI R24, KEY_BACKSPACE
    BRNE main_normal_process

    RCALL handle_backspace
    RJMP main_render

main_normal_process:
    ; Process one validated key event
    MOV   R16, R24
    RCALL process_key

main_render:
    ; Update screenbuffer with interrupts disabled
    ; Disable display outputs during buffer update.
    CLI
    SBI PORTB, 4
    RCALL render_charbuffer_to_screenbuffer
    SEI

wait_release:
    ; Confirm a stable released state to reject switch bounce
    RCALL keyboard_scan_2step
    CPI   R16, KEY_NONE
    BRNE  wait_release

    ; Require stable release for the debounce interval
    RCALL debounce_wait
    RCALL keyboard_scan_2step
    CPI   R16, KEY_NONE
    BRNE  wait_release

    ; Ready for the next key press
    RJMP  main_loop

;========================================================
; ISR
;========================================================
Timer0_OVF_ISR:
    ; Save ISR context
    PUSH R16
    IN   R16, SREG
    PUSH R16
    PUSH R17
    PUSH R18
    PUSH R19
    PUSH R20
    PUSH R21
    PUSH ZL
    PUSH ZH

    ; Increment keyboard timing tick
    LDS R16, timer0_tick
    INC R16
    STS timer0_tick, R16

    ; Refresh one row
    ; Selected row remains enabled until the next interrupt
    RCALL screen_refresh_one_row

    ; Handle buzzer duration
    RCALL buzzer_service

    ; Reload Timer0 after row update
    ; Approximate row dwell: 1 ms
    LDI R16, TIMER0_RELOAD
    OUT TCNT0, R16

    POP  ZH
    POP  ZL
    POP  R21
    POP  R20
    POP  R19
    POP  R18
    POP  R17
    POP  R16
    OUT  SREG, R16
    POP  R16
    RETI

;========================================================
; KEYBOARD: 2-step scan
; Output:
;   R16 = character index, or KEY_NONE
;========================================================
keyboard_scan_2step:
    PUSH R17

    ; STEP 1: rows = outputs low (PD7..PD4) and cols = inputs pullup (PD3..PD0)
    LDI R16, 0x0F
    OUT PORTD, R16               ; write PORTD first
    LDI R16, 0xF0
    OUT DDRD, R16

    NOP
    NOP
    NOP
    NOP

    IN  R16, PIND
    ANDI R16, 0x0F               ; keep only columns
    CPI R16, 0x0F
    BRNE ks_step2
    RJMP no_key_pressed

ks_step2:
    ; STEP 2: rows = inputs pullup (PD7..PD4) and cols = outputs low (PD3..PD0)
    LDI R17, 0xF0
    OUT PORTD, R17
    LDI R17, 0x0F
    OUT DDRD, R17

    NOP
    NOP
    NOP
    NOP

    IN  R17, PIND
    ANDI R17, 0xF0               ; keep only rows

    ; ----- Row PD7: SW1 SW2 SW3 SW4 -> 7 8 9 +
    CPI R17, 0x70
    BRNE ks_check_row_pd6

    CPI R16, 0x07
    BRNE ks_pd7_not_7
    RJMP key_7
ks_pd7_not_7:
    CPI R16, 0x0B
    BRNE ks_pd7_not_8
    RJMP key_8
ks_pd7_not_8:
    CPI R16, 0x0D
    BRNE ks_pd7_not_9
    RJMP key_9
ks_pd7_not_9:
    CPI R16, 0x0E
    BRNE ks_pd7_none
    RJMP key_plus
ks_pd7_none:
    RJMP key_none_return

ks_check_row_pd6:
    ; ----- Row PD6: SW5 SW6 SW7 SW8 -> 4 5 6 -
    CPI R17, 0xB0
    BRNE ks_check_row_pd5

    CPI R16, 0x07
    BRNE ks_pd6_not_4
    RJMP key_4
ks_pd6_not_4:
    CPI R16, 0x0B
    BRNE ks_pd6_not_5
    RJMP key_5
ks_pd6_not_5:
    CPI R16, 0x0D
    BRNE ks_pd6_not_6
    RJMP key_6
ks_pd6_not_6:
    CPI R16, 0x0E
    BRNE ks_pd6_none
    RJMP key_minus
ks_pd6_none:
    RJMP key_none_return

ks_check_row_pd5:
    ; ----- Row PD5: SW9 SW10 SW11 SW12 -> 1 2 3 x
    CPI R17, 0xD0
    BRNE ks_check_row_pd4

    CPI R16, 0x07
    BRNE ks_pd5_not_1
    RJMP key_1
ks_pd5_not_1:
    CPI R16, 0x0B
    BRNE ks_pd5_not_2
    RJMP key_2
ks_pd5_not_2:
    CPI R16, 0x0D
    BRNE ks_pd5_not_3
    RJMP key_3
ks_pd5_not_3:
    CPI R16, 0x0E
    BRNE ks_pd5_none
    RJMP key_mul
ks_pd5_none:
    RJMP key_none_return

ks_check_row_pd4:
    ; ----- Row PD4: SW13 SW14 SW15 SW16 -> bracket 0 = /
    CPI R17, 0xE0
    BRNE key_none_return

    CPI R16, 0x07               ; SW13: context-sensitive parenthesis key
    BRNE ks_pd4_not_paren
    RJMP key_parenthesis_return
ks_pd4_not_paren:
    CPI R16, 0x0B
    BRNE ks_pd4_not_0
    RJMP key_0
ks_pd4_not_0:
    CPI R16, 0x0D
    BRNE ks_pd4_not_eq
    RJMP key_eq
ks_pd4_not_eq:
    CPI R16, 0x0E
    BRNE ks_pd4_none
    RJMP key_div
ks_pd4_none:
    RJMP key_none_return

key_parenthesis_return:
    LDI R16, KEY_PAREN
    RJMP key_return
key_0:
    LDI R16, CH_0
    RJMP key_return
key_1:
    LDI R16, CH_1
    RJMP key_return
key_2:
    LDI R16, CH_2
    RJMP key_return
key_3:
    LDI R16, CH_3
    RJMP key_return
key_4:
    LDI R16, CH_4
    RJMP key_return
key_5:
    LDI R16, CH_5
    RJMP key_return
key_6:
    LDI R16, CH_6
    RJMP key_return
key_7:
    LDI R16, CH_7
    RJMP key_return
key_8:
    LDI R16, CH_8
    RJMP key_return
key_9:
    LDI R16, CH_9
    RJMP key_return
key_plus:
    LDI R16, CH_PLUS
    RJMP key_return
key_minus:
    LDI R16, CH_MINUS
    RJMP key_return
key_mul:
    LDI R16, CH_MUL
    RJMP key_return
key_div:
    LDI R16, CH_DIV
    RJMP key_return
key_eq:
    LDI R16, CH_EQ
    RJMP key_return

no_key_pressed:
key_none_return:
    LDI R16, KEY_NONE

key_return:
    POP R17
    RET

;========================================================
; Keyboard debounce wait
; Wait DEBOUNCE_TICKS Timer0 interrupts instead of using a CPU busy delay.
; Timer0 interrupts remain enabled during the debounce interval.
;========================================================
debounce_wait:
    PUSH R16
    PUSH R17

    ; Save starting Timer0 tick
    LDS R16, timer0_tick

debounce_wait_loop:
    ; elapsed = current_tick - start_tick
    ; 8-bit subtraction also works correctly if timer0_tick wraps at 255
    LDS R17, timer0_tick
    SUB R17, R16
    CPI R17, DEBOUNCE_TICKS
    BRLO debounce_wait_loop

    POP R17
    POP R16
    RET

;========================================================
; Classify SW15 as '=' or BACKSPACE
; Output:
;   R16 = CH_EQ          for a short press
;   R16 = KEY_BACKSPACE  for a long press (~180 ms)
;
; SW15 press duration selects between equal and backspace.
;========================================================
classify_sw15_equal:
    PUSH R17
    PUSH R18

    LDS R17, timer0_tick         ; starting time

classify_sw15_loop:
    RCALL keyboard_scan_2step

    ; Released before the threshold -> normal '=' key
    CPI R16, KEY_NONE
    BREQ classify_sw15_equal_short

    ; Ignore a short inconsistent scan caused by switch bounce
    CPI R16, CH_EQ
    BRNE classify_sw15_loop

    ; elapsed = current_tick - starting_tick
    LDS R18, timer0_tick
    SUB R18, R17
    CPI R18, BACKSPACE_LONG_TICKS
    BRLO classify_sw15_loop

    ; Still held after threshold -> BACKSPACE
    LDI R16, KEY_BACKSPACE
    POP R18
    POP R17
    RET

classify_sw15_equal_short:
    LDI R16, CH_EQ
    POP R18
    POP R17
    RET

;========================================================
; Classify SW13 while entering a number
; Output:
;   R16 = KEY_DECIMAL for a short press
;   R16 = KEY_PAREN   for a long press (~120 ms)
;
; SW13 press duration selects the required context action:
; - short SW13 press enters '.'
; - long SW13 press closes the current parenthesis
; Opening '(' remains immediate when a new value is expected.
;========================================================
classify_sw13_number:
    PUSH R17
    PUSH R18

    LDS R17, timer0_tick         ; starting time

classify_sw13_loop:
    RCALL keyboard_scan_2step

    ; Released before the threshold -> decimal point
    CPI R16, KEY_NONE
    BREQ classify_sw13_decimal

    ; During the hold, ignore a very short inconsistent scan caused by bounce
    CPI R16, KEY_PAREN
    BRNE classify_sw13_loop

    ; elapsed = current_tick - starting_tick
    LDS R18, timer0_tick
    SUB R18, R17
    CPI R18, PAREN_LONG_TICKS
    BRLO classify_sw13_loop

    ; Still held after threshold -> parenthesis action
    LDI R16, KEY_PAREN
    POP R18
    POP R17
    RET

classify_sw13_decimal:
    LDI R16, KEY_DECIMAL
    POP R18
    POP R17
    RET

;========================================================
; Clear calculator/expression state
;========================================================
clear_calc_state:
    PUSH R16

    CLR R16
    STS expr_digit_count, R16
    STS expr_decimal_seen, R16
    STS expr_frac_digits, R16
    STS paren_depth, R16
    STS value_sp, R16
    STS operator_sp, R16

    LDI R16, ST_EXPECT_VALUE
    STS calc_state, R16

    POP R16
    RET

;========================================================
; Start short buzzer beep when Err occurs
; Timer1 toggles OC1A/PB1 in hardware
;========================================================
start_error_beep:
    PUSH R16

    ; reset Timer1 counter to start cleanly
    CLR R16
    STS TCNT1H, R16
    STS TCNT1L, R16

	; Configuration to turn PB1 automatically
    ; Toggle OC1A on every Timer1 compare match
    LDI R16, (1<<COM1A0) ; toggle OC1A on compare match
    STS TCCR1A, R16

    ; load beep duration counted by Timer0 ISR
    LDI R16, 1
    STS buzzer_active, R16

    LDI R16, LOW(BUZZER_TICKS)
    STS buzzer_ticks_lo, R16
    LDI R16, HIGH(BUZZER_TICKS)
    STS buzzer_ticks_hi, R16

    POP R16
    RET

;========================================================
; Stop buzzer
;========================================================
stop_buzzer:
    PUSH R16

    ; disconnect OC1A from Timer1: PB1 no longer toggles automatically
    CLR R16
    STS TCCR1A, R16

    CLR R16
    STS buzzer_active, R16
    STS buzzer_ticks_lo, R16
    STS buzzer_ticks_hi, R16

    CBI PORTB, 1                ; force PB1 low

    POP R16
    RET

;========================================================
; Buzzer duration service
;========================================================
buzzer_service: ; update remaining beep duration
    PUSH R16
    PUSH R17

    LDS R16, buzzer_active ; 1 = active, 0 = off
    TST R16
    BREQ buzzer_service_done

    ; 16-bit down counter: buzzer_ticks_hi:buzzer_ticks_lo -= 1
    LDS R16, buzzer_ticks_lo
    LDS R17, buzzer_ticks_hi

    ; Decrement the 16-bit duration counter
    SUBI R16, 1
    SBCI R17, 0

    STS buzzer_ticks_lo, R16
    STS buzzer_ticks_hi, R17

    ; Stop when the duration counter reaches zero
    TST R16
    BRNE buzzer_service_done
    TST R17
    BRNE buzzer_service_done

    RCALL stop_buzzer

buzzer_service_done:
    POP R17
    POP R16
    RET
;========================================================
; BACKSPACE / clear-last-character support
;
; Long SW15 press removes the last entered token from charbuffer.
; Input state is rebuilt from the remaining expression.
; Parser state is reconstructed from the remaining expression.
;
; If a result or Err is displayed, BACKSPACE clears the display
; and resets the expression state.
;========================================================
handle_backspace:
    PUSH R16
    PUSH R17
    PUSH ZL
    PUSH ZH

    ; Result and error screens are cleared instead of edited.
    ; Long SW15 acts as clear in these states.
    LDS R16, calc_state
    CPI R16, ST_RESULT
    BREQ backspace_clear_all
    CPI R16, ST_ERROR
    BREQ backspace_clear_all

    ; Nothing to erase when the expression is empty
    LDS R17, charbuffer_cursor
    TST R17
    BREQ backspace_done

    ; cursor = cursor - 1 -> points to the last entered character
    DEC R17
    STS charbuffer_cursor, R17

    ; Z = &charbuffer[cursor]
    LDI ZL, LOW(charbuffer)
    LDI ZH, HIGH(charbuffer)

backspace_offset_loop:
    TST R17
    BREQ backspace_erase_char
    ADIW ZL, 1
    DEC R17
    RJMP backspace_offset_loop

backspace_erase_char:
    LDI R16, CH_BLANK
    ST Z, R16                    ; replace last character with blank

    ; Reconstruct parser/input state from the remaining valid expression prefix
    RCALL rebuild_input_state_from_charbuffer
    RJMP backspace_done

backspace_clear_all:
    RCALL clear_charbuffer
    RCALL clear_calc_state
    RCALL stop_buzzer

backspace_done:
    POP ZH
    POP ZL
    POP R17
    POP R16
    RET

;========================================================
; Rebuild the user-input state after BACKSPACE
;
; Reconstruct input state from the remaining charbuffer prefix.

; Reconstructed state:
; - calc_state
; - current literal digit/decimal counters
; - parenthesis depth
;


;========================================================
rebuild_input_state_from_charbuffer:
    PUSH R16
    PUSH R17
    PUSH R18
    PUSH R19
    PUSH YL
    PUSH YH

    RCALL clear_calc_state

    LDS R18, charbuffer_cursor   ; number of remaining tokens
    TST R18
    BRNE rebuild_state_start
    RJMP rebuild_state_done

rebuild_state_start:
    LDI YL, LOW(charbuffer)
    LDI YH, HIGH(charbuffer)

rebuild_state_loop:
    LD R16, Y+

    ;----------------------------------------------------
    ; Digit token
    ;----------------------------------------------------
    CPI R16, CH_0
    BRLO rebuild_check_dot
    CPI R16, CH_9 + 1
    BRSH rebuild_check_dot

    LDS R17, calc_state
    CPI R17, ST_EXPECT_VALUE
    BRNE rebuild_digit_existing

    ; First digit of a new literal
    CLR R19
    STS expr_digit_count, R19
    STS expr_decimal_seen, R19
    STS expr_frac_digits, R19

rebuild_digit_existing:
    LDS R19, expr_digit_count
    INC R19
    STS expr_digit_count, R19

    LDS R19, expr_decimal_seen
    TST R19
    BREQ rebuild_digit_set_state

    LDS R19, expr_frac_digits
    INC R19
    STS expr_frac_digits, R19

rebuild_digit_set_state:
    LDI R17, ST_IN_NUMBER
    STS calc_state, R17
    RJMP rebuild_next_token

    ;----------------------------------------------------
    ; Decimal point
    ;----------------------------------------------------
rebuild_check_dot:
    CPI R16, CH_DOT
    BRNE rebuild_check_lparen

    LDI R19, 1
    STS expr_decimal_seen, R19
    CLR R19
    STS expr_frac_digits, R19
    LDI R17, ST_IN_NUMBER
    STS calc_state, R17
    RJMP rebuild_next_token

    ;----------------------------------------------------
    ; Left parenthesis
    ;----------------------------------------------------
rebuild_check_lparen:
    CPI R16, CH_LPAREN
    BRNE rebuild_check_rparen

    LDS R19, paren_depth
    INC R19
    STS paren_depth, R19

    CLR R19
    STS expr_digit_count, R19
    STS expr_decimal_seen, R19
    STS expr_frac_digits, R19
    LDI R17, ST_EXPECT_VALUE
    STS calc_state, R17
    RJMP rebuild_next_token

    ;----------------------------------------------------
    ; Right parenthesis
    ;----------------------------------------------------
rebuild_check_rparen:
    CPI R16, CH_RPAREN
    BRNE rebuild_operator_token

    LDS R19, paren_depth
    TST R19
    BREQ rebuild_rparen_no_dec
    DEC R19
    STS paren_depth, R19

rebuild_rparen_no_dec:
    CLR R19
    STS expr_digit_count, R19
    STS expr_decimal_seen, R19
    STS expr_frac_digits, R19
    LDI R17, ST_AFTER_RPAREN
    STS calc_state, R17
    RJMP rebuild_next_token

    ;----------------------------------------------------
    ; Any remaining stored token is an arithmetic operator
    ;----------------------------------------------------
rebuild_operator_token:
    CLR R19
    STS expr_digit_count, R19
    STS expr_decimal_seen, R19
    STS expr_frac_digits, R19
    LDI R17, ST_EXPECT_VALUE
    STS calc_state, R17

rebuild_next_token:
    DEC R18
    BREQ rebuild_state_done
    RJMP rebuild_state_loop

rebuild_state_done:
    POP YH
    POP YL
    POP R19
    POP R18
    POP R17
    POP R16
    RET

;========================================================
; process_key
; Input: R16 = character index, KEY_PAREN or KEY_DECIMAL
;
; SW13 is context-sensitive:
; - when a value is expected -> append "("
; - after a number / ")"     -> append ")"
;========================================================
process_key:
    PUSH R16
    PUSH R17
    PUSH R18
    PUSH R19
    PUSH R20
    PUSH R21
    PUSH R22
    PUSH R23
    PUSH R24
    PUSH R25

    MOV R23, R16                 ; save pressed key

    ;----------------------------------------------------
    ; Software decimal key generated from a short SW13 press
    ;----------------------------------------------------
    CPI R23, KEY_DECIMAL
    BRNE pk_check_parenthesis_key
    RJMP pk_decimal_point

pk_check_parenthesis_key:
    ; SW13 parenthesis action
    CPI R23, KEY_PAREN
    BRNE pk_check_digit_low
    RJMP pk_parenthesis

pk_check_digit_low:
    ;----------------------------------------------------
    ; Check whether the pressed key is a digit
    ;----------------------------------------------------
    CPI R23, CH_0
    BRSH pk_check_digit_upper
    RJMP pk_not_digit

pk_check_digit_upper:
    CPI R23, CH_9 + 1
    BRLO pk_digit
    RJMP pk_not_digit

pk_digit:
    ; A digit after result/error starts a new expression
    LDS R17, calc_state
    CPI R17, ST_RESULT
    BREQ pk_reset_then_digit
    CPI R17, ST_ERROR
    BREQ pk_reset_then_digit
    RJMP pk_check_digit_state

pk_reset_then_digit:
    RCALL clear_charbuffer
    RCALL clear_calc_state
    RCALL stop_buzzer

pk_check_digit_state:
    LDS R17, calc_state
    CPI R17, ST_EXPECT_VALUE
    BREQ pk_first_digit
    CPI R17, ST_IN_NUMBER
    BREQ pk_additional_digit
    ; digit directly after ')' is invalid: an operator is required
    RJMP pk_error

pk_first_digit:
    ; Start a new numeric literal
    CLR R19
    STS expr_digit_count, R19
    STS expr_decimal_seen, R19
    STS expr_frac_digits, R19
    RJMP pk_store_digit

pk_additional_digit:
    ; Limit total number of numeric digits (the decimal point is not counted)
    LDS R19, expr_digit_count
    CPI R19, MAX_NUMBER_DIGITS
    BRLO pk_check_fraction_limit
    RJMP pk_error

pk_check_fraction_limit:
    ; If '.' was already entered, allow at most two fractional digits
    LDS R20, expr_decimal_seen
    TST R20
    BREQ pk_store_digit

    LDS R20, expr_frac_digits
    CPI R20, MAX_FRAC_DIGITS
    BRLO pk_store_digit
    RJMP pk_error

pk_store_digit:
    MOV R16, R23
    RCALL append_char_to_charbuffer
    BRCC pk_digit_stored
    RJMP pk_error

pk_digit_stored:
    LDS R19, expr_digit_count
    INC R19
    STS expr_digit_count, R19

    ; Count digits after the decimal point separately
    LDS R20, expr_decimal_seen
    TST R20
    BREQ pk_digit_state_update

    LDS R20, expr_frac_digits
    INC R20
    STS expr_frac_digits, R20

pk_digit_state_update:
    LDI R17, ST_IN_NUMBER
    STS calc_state, R17
    RJMP pk_done

;--------------------------------------------------------
; Decimal point input
; A decimal point is valid only inside an existing number,
; only once per literal, and must be followed by 1 or 2 digits.
; Example: 15.3 and 12.70 are valid; .5 and 12. are rejected.
;--------------------------------------------------------
pk_decimal_point:
    LDS R17, calc_state
    CPI R17, ST_IN_NUMBER
    BREQ pk_decimal_state_ok
    RJMP pk_error

pk_decimal_state_ok:
    LDS R19, expr_decimal_seen
    TST R19
    BREQ pk_decimal_store
    RJMP pk_error                ; second decimal point in same literal

pk_decimal_store:
    LDI R16, CH_DOT
    RCALL append_char_to_charbuffer
    BRCC pk_decimal_stored
    RJMP pk_error

pk_decimal_stored:
    LDI R19, 1
    STS expr_decimal_seen, R19
    CLR R19
    STS expr_frac_digits, R19
    RJMP pk_done

;--------------------------------------------------------
; Handle the single physical parenthesis key SW13
;--------------------------------------------------------
pk_parenthesis:
    LDS R17, calc_state

    ; After result/error, SW13 starts a new expression with '('
    CPI R17, ST_RESULT
    BREQ pk_paren_reset_open
    CPI R17, ST_ERROR
    BREQ pk_paren_reset_open

    ; If a value is expected, SW13 means '('
    CPI R17, ST_EXPECT_VALUE
    BREQ pk_open_parenthesis

    ; After a number or another ')', SW13 means ')'
    CPI R17, ST_IN_NUMBER
    BREQ pk_close_parenthesis
    CPI R17, ST_AFTER_RPAREN
    BREQ pk_close_parenthesis
    RJMP pk_error

pk_paren_reset_open:
    RCALL clear_charbuffer
    RCALL clear_calc_state
    RCALL stop_buzzer

pk_open_parenthesis:
    ; Limit nesting to operator-stack capacity
    LDS R19, paren_depth
    CPI R19, OP_STACK_MAX
    BRLO pk_open_space
    RJMP pk_error

pk_open_space:
    LDI R16, CH_LPAREN
    RCALL append_char_to_charbuffer
    BRCC pk_open_stored
    RJMP pk_error

pk_open_stored:
    LDS R19, paren_depth
    INC R19
    STS paren_depth, R19

    CLR R19
    STS expr_digit_count, R19
    STS expr_decimal_seen, R19
    STS expr_frac_digits, R19
    LDI R17, ST_EXPECT_VALUE
    STS calc_state, R17
    RJMP pk_done

pk_close_parenthesis:
    ; Validate the current decimal literal before closing parenthesis
    LDS R17, calc_state
    CPI R17, ST_IN_NUMBER
    BRNE pk_close_decimal_ok
    RCALL validate_current_literal_complete
    BRCC pk_close_decimal_ok
    RJMP pk_error

pk_close_decimal_ok:
    ; Require a matching open parenthesis
    LDS R19, paren_depth
    TST R19
    BRNE pk_close_has_open
    RJMP pk_error

pk_close_has_open:
    LDI R16, CH_RPAREN
    RCALL append_char_to_charbuffer
    BRCC pk_close_stored
    RJMP pk_error

pk_close_stored:
    LDS R19, paren_depth
    DEC R19
    STS paren_depth, R19

    CLR R19
    STS expr_digit_count, R19
    STS expr_decimal_seen, R19
    STS expr_frac_digits, R19
    LDI R17, ST_AFTER_RPAREN
    STS calc_state, R17
    RJMP pk_done

pk_not_digit:
    ;----------------------------------------------------
    ; Check whether the key is an arithmetic operator
    ;----------------------------------------------------
    CPI R23, CH_PLUS
    BREQ pk_operator
    CPI R23, CH_MINUS
    BREQ pk_operator
    CPI R23, CH_MUL
    BREQ pk_operator
    CPI R23, CH_DIV
    BREQ pk_operator

    CPI R23, CH_EQ
    BREQ pk_equal
    RJMP pk_error

pk_operator:
    ; Operator is valid after a number or a closed parenthesis
    LDS R17, calc_state
    CPI R17, ST_IN_NUMBER
    BREQ pk_operator_valid
    CPI R17, ST_AFTER_RPAREN
    BREQ pk_operator_valid
    RJMP pk_error

pk_operator_valid:
    ; Reject an operator after an incomplete decimal literal
    LDS R17, calc_state
    CPI R17, ST_IN_NUMBER
    BRNE pk_operator_literal_ok
    RCALL validate_current_literal_complete
    BRCC pk_operator_literal_ok
    RJMP pk_error

pk_operator_literal_ok:
    MOV R16, R23
    RCALL append_char_to_charbuffer
    BRCC pk_operator_stored
    RJMP pk_error

pk_operator_stored:
    CLR R17
    STS expr_digit_count, R17
    STS expr_decimal_seen, R17
    STS expr_frac_digits, R17

    LDI R17, ST_EXPECT_VALUE
    STS calc_state, R17
    RJMP pk_done

pk_equal:
    ; '=' is valid after a number or ')' and only if all parentheses are closed
    LDS R17, calc_state
    CPI R17, ST_IN_NUMBER
    BREQ pk_equal_state_ok
    CPI R17, ST_AFTER_RPAREN
    BREQ pk_equal_state_ok
    RJMP pk_error

pk_equal_state_ok:
    ; Reject an expression ending with an incomplete decimal literal
    LDS R17, calc_state
    CPI R17, ST_IN_NUMBER
    BRNE pk_equal_literal_ok
    RCALL validate_current_literal_complete
    BRCC pk_equal_literal_ok
    RJMP pk_error

pk_equal_literal_ok:
    LDS R19, paren_depth
    TST R19
    BREQ pk_evaluate
    RJMP pk_error

pk_evaluate:
    RCALL evaluate_expression
    BRCC pk_evaluation_ok
    RJMP pk_error

pk_evaluation_ok:
    ; R25:R24:R23:R22 contains the signed 32-bit fixed-point result
    ; Clear the expression and show only the final result
    RCALL clear_charbuffer
    RCALL display_fixed_result
    BRCC pk_result_displayed
    RJMP pk_error

pk_result_displayed:
    LDI R17, ST_RESULT
    STS calc_state, R17
    RJMP pk_done

pk_error:
    RCALL display_error

pk_done:
    POP R25
    POP R24
    POP R23
    POP R22
    POP R21
    POP R20
    POP R19
    POP R18
    POP R17
    POP R16
    RET

;========================================================
; Validate the numeric literal currently being entered
; Output: C=0 complete, C=1 invalid
; A decimal point, when present, must have at least one fractional digit.
;========================================================
validate_current_literal_complete:
    PUSH R16

    LDS R16, expr_decimal_seen
    TST R16
    BREQ validate_literal_ok

    LDS R16, expr_frac_digits
    TST R16
    BREQ validate_literal_error

validate_literal_ok:
    POP R16
    CLC
    RET

validate_literal_error:
    POP R16
    SEC
    RET

;========================================================
; Show Err and trigger the error beep
;========================================================
display_error:
    PUSH R16

    RCALL clear_charbuffer
    RCALL clear_calc_state

    LDI R16, CH_E
    RCALL append_char_to_charbuffer
    LDI R16, CH_R
    RCALL append_char_to_charbuffer
    LDI R16, CH_R
    RCALL append_char_to_charbuffer

    LDI R16, ST_ERROR
    STS calc_state, R16
    RCALL start_error_beep

    POP R16
    RET

;========================================================
; Evaluate complete expression with precedence and parentheses
;
; Algorithm (two stacks / shunting-yard style):
; - literal numbers are converted to signed 32-bit Q17.15 fixed-point values
; - values are pushed on value_stack
; - operators and '(' are pushed on operator_stack
; - before pushing a new operator, operators with equal/higher precedence are applied
; - on ')', operators are applied until the matching '(' is reached
;
; Input:  charbuffer and charbuffer_cursor
; Output: R25:R24:R23:R22 = signed 32-bit Q17.15 fixed-point result
;         C = 0 success, C = 1 error
;========================================================
evaluate_expression:
    PUSH R12
    PUSH R13
    PUSH R14
    PUSH R15
    PUSH R16
    PUSH R17
    PUSH R18
    PUSH R19
    PUSH R20
    PUSH R21
    PUSH YL
    PUSH YH

    CLR R16
    STS value_sp, R16
    STS operator_sp, R16

    LDI YL, LOW(charbuffer)
    LDI YH, HIGH(charbuffer)

    LDS R17, charbuffer_cursor   ; remaining characters
    TST R17
    BRNE eval_start32
    RJMP eval_error32

eval_start32:
    ; Current literal mantissa: R21:R20:R19:R18 (MSB:LSB)
    CLR R18
    CLR R19
    CLR R20
    CLR R21
    CLR R12                     ; digit count in current literal
    CLR R13                     ; parser state: 0 = expect value, 1 = complete value
    CLR R15                     ; bit7 = decimal seen, bits1:0 = fractional digit count

eval_token_loop32:
    TST R17
    BRNE eval_have_token32
    RJMP eval_end_of_tokens32

eval_have_token32:
    LD R16, Y+

    ; Is token a digit?
    CPI R16, CH_0
    BRSH eval_check_digit_upper32
    RJMP eval_non_digit_token32

eval_check_digit_upper32:
    CPI R16, CH_9 + 1
    BRLO eval_digit_token32
    RJMP eval_non_digit_token32

eval_digit_token32:
    ; A digit cannot directly follow a closed parenthesized value
    TST R13
    BREQ eval_digit_count_check32
    TST R12
    BRNE eval_digit_count_check32
    RJMP eval_error32

eval_digit_count_check32:
    PUSH R16
    LDI R16, MAX_NUMBER_DIGITS
    CP R12, R16
    POP R16
    BRLO eval_build_number32
    RJMP eval_error32

eval_build_number32:
    ; Convert character index to numeric digit 0..9
    SUBI R16, CH_0

    ; new_number = old_number * 10 + digit
    ; R21:R18 -> *2, copy R25:R22 -> *8, then add
    MOV R22, R18
    MOV R23, R19
    MOV R24, R20
    MOV R25, R21

    LSL R18
    ROL R19
    ROL R20
    ROL R21                     ; old * 2

    LSL R22
    ROL R23
    ROL R24
    ROL R25
    LSL R22
    ROL R23
    ROL R24
    ROL R25
    LSL R22
    ROL R23
    ROL R24
    ROL R25                     ; old * 8

    ADD R18, R22
    ADC R19, R23
    ADC R20, R24
    ADC R21, R25                ; old * 10

    ADD R18, R16
    CLR R16
    ADC R19, R16
    ADC R20, R16
    ADC R21, R16                ; + digit

    INC R12

    ; If decimal point was already seen, increment fractional digit count
    SBRS R15, 7
    RJMP eval_digit_fraction_done32
    MOV R16, R15
    ANDI R16, 0x03
    CPI R16, MAX_FRAC_DIGITS
    BRLO eval_digit_fraction_inc32
    RJMP eval_error32

eval_digit_fraction_inc32:
    INC R15

eval_digit_fraction_done32:
    DEC R17
    RJMP eval_token_loop32

eval_non_digit_token32:
    CPI R16, CH_DOT
    BREQ eval_decimal_token32

    CPI R16, CH_LPAREN
    BREQ eval_left_parenthesis32
    CPI R16, CH_RPAREN
    BREQ eval_right_parenthesis32

    CPI R16, CH_PLUS
    BREQ eval_operator_token32
    CPI R16, CH_MINUS
    BREQ eval_operator_token32
    CPI R16, CH_MUL
    BREQ eval_operator_token32
    CPI R16, CH_DIV
    BREQ eval_operator_token32
    RJMP eval_error32

eval_decimal_token32:
    ; Decimal point requires at least one preceding digit
    TST R12
    BRNE eval_decimal_has_digit32
    RJMP eval_error32

eval_decimal_has_digit32:
    ; Allow one decimal point per literal
    SBRS R15, 7
    RJMP eval_decimal_first32
    RJMP eval_error32

eval_decimal_first32:
    ; LDI only works on R16..R31, so load the immediate in R16 first
    LDI R16, 0x80
    MOV R15, R16                ; decimal seen, zero fractional digits so far
    DEC R17
    RJMP eval_token_loop32

eval_left_parenthesis32:
    ; '(' is valid only where a new value is expected
    TST R12
    BREQ eval_left_no_digits32
    RJMP eval_error32

eval_left_no_digits32:
    TST R13
    BREQ eval_left_context_ok32
    RJMP eval_error32

eval_left_context_ok32:
    LDI R16, CH_LPAREN
    RCALL operator_push
    BRCC eval_left_pushed32
    RJMP eval_error32

eval_left_pushed32:
    DEC R17
    RJMP eval_token_loop32

eval_right_parenthesis32:
    ; If ')' follows a literal, first push that literal value
    TST R12
    BREQ eval_right_no_number32

    RCALL eval_push_current_number32
    BRCC eval_right_number_pushed32
    RJMP eval_error32

eval_right_number_pushed32:
    CLR R18
    CLR R19
    CLR R20
    CLR R21
    CLR R12
    CLR R15
    LDI R16, 1
    MOV R13, R16
    RJMP eval_reduce_parenthesis32

eval_right_no_number32:
    ; ')' may also follow another ')' but never an operator/'('
    TST R13
    BRNE eval_reduce_parenthesis32
    RJMP eval_error32

eval_reduce_parenthesis32:
    RCALL reduce_until_lparen
    BRCC eval_right_done32
    RJMP eval_error32

eval_right_done32:
    LDI R16, 1
    MOV R13, R16                ; parenthesized expression is one complete value
    DEC R17
    RJMP eval_token_loop32

eval_operator_token32:
    ; Preserve operator while a pending literal is pushed
    MOV R14, R16

    ; If operator follows a literal, push the literal first
    TST R12
    BREQ eval_operator_no_number32

    RCALL eval_push_current_number32
    BRCC eval_operator_number_pushed32
    RJMP eval_error32

eval_operator_number_pushed32:
    CLR R18
    CLR R19
    CLR R20
    CLR R21
    CLR R12
    CLR R15
    LDI R16, 1
    MOV R13, R16

eval_operator_no_number32:
    ; Operator requires a complete left operand
    TST R13
    BRNE eval_operator_has_left32
    RJMP eval_error32

eval_operator_has_left32:
    ; reduce_for_operator expects the new operator in R20
    MOV R20, R14
    RCALL reduce_for_operator
    BRCC eval_reduction_ok32
    RJMP eval_error32

eval_reduction_ok32:
    MOV R16, R14
    RCALL operator_push
    BRCC eval_operator_pushed32
    RJMP eval_error32

eval_operator_pushed32:
    ; R20 was temporarily used for the operator, clear the complete literal register
    CLR R18
    CLR R19
    CLR R20
    CLR R21
    CLR R12
    CLR R15
    CLR R13                     ; next token must provide a value
    DEC R17
    RJMP eval_token_loop32

eval_end_of_tokens32:
    ; Push a final literal if the expression ends with one
    TST R12
    BREQ eval_end_no_number32

    RCALL eval_push_current_number32
    BRCC eval_last_number_pushed32
    RJMP eval_error32

eval_last_number_pushed32:
    CLR R18
    CLR R19
    CLR R20
    CLR R21
    CLR R12
    CLR R15
    LDI R16, 1
    MOV R13, R16

eval_end_no_number32:
    ; Expression cannot end while a value is expected
    TST R13
    BRNE eval_reduce_all32
    RJMP eval_error32

eval_reduce_all32:
    RCALL reduce_all_operators
    BRCC eval_check_final_stack32
    RJMP eval_error32

eval_check_final_stack32:
    LDS R16, value_sp
    CPI R16, 1
    BREQ eval_pop_result32
    RJMP eval_error32

eval_pop_result32:
    RCALL value_pop
    BRCC eval_success32
    RJMP eval_error32

eval_success32:
    POP YH
    POP YL
    POP R21
    POP R20
    POP R19
    POP R18
    POP R17
    POP R16
    POP R15
    POP R14
    POP R13
    POP R12
    CLC
    RET

eval_error32:
    POP YH
    POP YL
    POP R21
    POP R20
    POP R19
    POP R18
    POP R17
    POP R16
    POP R15
    POP R14
    POP R13
    POP R12
    SEC
    RET

;========================================================
; Convert current unsigned decimal literal to Q17.15 and push it
;
; Input:
;   R21:R20:R19:R18 = all literal digits interpreted as one integer mantissa
;   R15 bit7         = decimal point seen
;   R15 bits1:0      = number of fractional decimal digits (0..2)
;
; Examples:
;   "15"   -> mantissa 15,  frac_count 0
;   "15.3" -> mantissa 153, frac_count 1
;   "15.30"-> mantissa 1530,frac_count 2
;
; Q17.15 value = mantissa * 32768 / 10^frac_count
; Output: C=0 success, C=1 on malformed literal or range overflow
;========================================================
eval_push_current_number32:
    PUSH R13
    PUSH R14

    ; Decimal literals require at least one fractional digit after the point
    SBRS R15, 7
    RJMP eval_decimal_literal_ready

    MOV R16, R15
    ANDI R16, 0x03
    TST R16
    BRNE eval_decimal_literal_ready
    RJMP eval_literal_scale_error_new

eval_decimal_literal_ready:
    ; Preserve fractional digit count while R18:R21 are used by multiplication
    ; ANDI only works on R16..R31, therefore mask in R16 then copy to R14
    MOV R16, R15
    ANDI R16, 0x03
    MOV R14, R16

    ; Multiplicand: mantissa in R25:R22
    MOV R22, R18
    MOV R23, R19
    MOV R24, R20
    MOV R25, R21

    ; Multiplier: 32768 = 2^15
    CLR R18
    LDI R19, 0x80
    CLR R20
    CLR R21

    RCALL unsigned_mul32_32_64  ; R7:R0 = mantissa * 32768

    ; Apply decimal scale according to the number of fractional digits
    TST R14
    BREQ eval_decimal_scaled_ready

    ; CPI only works on R16..R31
    MOV R16, R14
    CPI R16, 1
    BREQ eval_decimal_div10

    ; frac_count = 2 -> divisor 100
    LDI R18, 100
    CLR R19
    CLR R20
    CLR R21
    RCALL unsigned_div64_32
    RJMP eval_decimal_scaled_ready

eval_decimal_div10:
    LDI R18, 10
    CLR R19
    CLR R20
    CLR R21
    RCALL unsigned_div64_32

eval_decimal_scaled_ready:
    CLR R13                     ; Input literals are stored as positive magnitudes
    RCALL finish_signed32_from_u64
    BRCC eval_literal_scaled_ok_new
    RJMP eval_literal_scale_error_new

eval_literal_scaled_ok_new:
    RCALL value_push
    CLR R1
    POP R14
    POP R13
    RET                         ; carry returned by value_push

eval_literal_scale_error_new:
    CLR R1
    POP R14
    POP R13
    SEC
    RET

;========================================================
; Reduce operators while top precedence >= new precedence
; Input: R20 = new operator
; Reduction stops at an opening parenthesis.
;========================================================
reduce_for_operator:
    PUSH R16
    PUSH R17
    PUSH R18
    PUSH R19

    MOV R19, R20                ; preserve new operator

reduce_for_operator_loop:
    LDS R16, operator_sp
    TST R16
    BREQ reduce_for_operator_done

    RCALL operator_peek         ; R16 = top operator
    BRCC reduce_have_top
    RJMP reduce_for_operator_error

reduce_have_top:
    ; Opening parenthesis terminates precedence reduction
    CPI R16, CH_LPAREN
    BREQ reduce_for_operator_done

    RCALL get_precedence        ; R17 = top precedence
    MOV R18, R17

    MOV R16, R19
    RCALL get_precedence        ; R17 = new precedence

    CP R18, R17
    BRSH reduce_apply_top
    RJMP reduce_for_operator_done

reduce_apply_top:
    PUSH R19
    RCALL apply_top_operator
    POP R19
    BRCC reduce_for_operator_loop
    RJMP reduce_for_operator_error

reduce_for_operator_done:
    POP R19
    POP R18
    POP R17
    POP R16
    CLC
    RET

reduce_for_operator_error:
    POP R19
    POP R18
    POP R17
    POP R16
    SEC
    RET

;========================================================
; Reduce operators until the matching '(' is reached
; Used when ')' is encountered.
;========================================================
reduce_until_lparen:
    PUSH R16

reduce_until_lparen_loop:
    LDS R16, operator_sp
    TST R16
    BRNE reduce_until_have_operator
    RJMP reduce_until_lparen_error       ; no matching '('

reduce_until_have_operator:
    RCALL operator_peek
    BRCC reduce_until_peek_ok
    RJMP reduce_until_lparen_error

reduce_until_peek_ok:
    CPI R16, CH_LPAREN
    BREQ reduce_until_remove_lparen

    RCALL apply_top_operator
    BRCC reduce_until_lparen_loop
    RJMP reduce_until_lparen_error

reduce_until_remove_lparen:
    ; Discard '(' from operator stack
    RCALL operator_pop
    BRCC reduce_until_lparen_done
    RJMP reduce_until_lparen_error

reduce_until_lparen_done:
    POP R16
    CLC
    RET

reduce_until_lparen_error:
    POP R16
    SEC
    RET

;========================================================
; Reduce all operators remaining after parsing
; An unmatched '(' left on the stack is an error.
;========================================================
reduce_all_operators:
    PUSH R16

reduce_all_loop:
    LDS R16, operator_sp
    TST R16
    BREQ reduce_all_done

    RCALL operator_peek
    BRCC reduce_all_peek_ok
    RJMP reduce_all_error

reduce_all_peek_ok:
    CPI R16, CH_LPAREN
    BREQ reduce_all_error

    RCALL apply_top_operator
    BRCC reduce_all_loop
    RJMP reduce_all_error

reduce_all_done:
    POP R16
    CLC
    RET

reduce_all_error:
    POP R16
    SEC
    RET

;========================================================
; Return operator precedence
; Input:  R16 = operator character index
; Output: R17 = 1 for +/-, 2 for x/
;========================================================
get_precedence:
    LDI R17, 1
    CPI R16, CH_PLUS
    BREQ precedence_done
    CPI R16, CH_MINUS
    BREQ precedence_done

    LDI R17, 2

precedence_done:
    RET

;========================================================
; Apply the operator on top of operator_stack
; Uses the top two 32-bit fixed-point values: lhs operator rhs
;
; Value register convention:
;   lhs/result = R25:R24:R23:R22 (MSB:LSB)
;   rhs        = R21:R20:R19:R18 (MSB:LSB)
;========================================================
apply_top_operator:
    PUSH R16
    PUSH R17
    PUSH R18
    PUSH R19
    PUSH R20
    PUSH R21
    PUSH R22
    PUSH R23
    PUSH R24
    PUSH R25

    RCALL operator_pop
    BRCC apply_operator_available32
    RJMP apply_top_error32

apply_operator_available32:
    MOV R17, R16                ; preserve selected operator

    RCALL value_pop             ; pop right-hand operand -> R25:R22
    BRCC apply_rhs_available32
    RJMP apply_top_error32

apply_rhs_available32:
    ; Move rhs to R21:R18
    MOV R18, R22
    MOV R19, R23
    MOV R20, R24
    MOV R21, R25

    RCALL value_pop             ; pop left-hand operand -> R25:R22
    BRCC apply_lhs_available32
    RJMP apply_top_error32

apply_lhs_available32:
    CPI R17, CH_PLUS
    BREQ apply_add32
    CPI R17, CH_MINUS
    BREQ apply_sub32
    CPI R17, CH_MUL
    BREQ apply_mul32
    CPI R17, CH_DIV
    BREQ apply_div32
    RJMP apply_top_error32

apply_add32:
    RCALL fixed_add32
    RJMP apply_check_result32

apply_sub32:
    RCALL fixed_sub32
    RJMP apply_check_result32

apply_mul32:
    RCALL fixed_mul32
    RJMP apply_check_result32

apply_div32:
    RCALL fixed_div32

apply_check_result32:
    BRCC apply_push_result32
    RJMP apply_top_error32

apply_push_result32:
    RCALL value_push
    BRCC apply_top_success32
    RJMP apply_top_error32

apply_top_success32:
    POP R25
    POP R24
    POP R23
    POP R22
    POP R21
    POP R20
    POP R19
    POP R18
    POP R17
    POP R16
    CLC
    RET

apply_top_error32:
    POP R25
    POP R24
    POP R23
    POP R22
    POP R21
    POP R20
    POP R19
    POP R18
    POP R17
    POP R16
    SEC
    RET

;========================================================
; Signed 32-bit fixed-point addition
; Inputs:
;   lhs = R25:R24:R23:R22
;   rhs = R21:R20:R19:R18
; Output:
;   result = R25:R24:R23:R22
;   C=1 on signed 32-bit overflow
;========================================================
fixed_add32:
    ADD R22, R18
    ADC R23, R19
    ADC R24, R20
    ADC R25, R21
    BRVC fixed_add32_ok
    SEC
    RET

fixed_add32_ok:
    CLC
    RET

;========================================================
; Signed 32-bit fixed-point subtraction
; Inputs:
;   lhs = R25:R24:R23:R22
;   rhs = R21:R20:R19:R18
; Output:
;   result = R25:R24:R23:R22
;   C=1 on signed 32-bit overflow
;========================================================
fixed_sub32:
    SUB R22, R18
    SBC R23, R19
    SBC R24, R20
    SBC R25, R21
    BRVC fixed_sub32_ok
    SEC
    RET

fixed_sub32_ok:
    CLC
    RET

;========================================================
; Signed 32-bit Q17.15 multiplication
; result = (lhs * rhs) >> 15
;
; A full unsigned 64-bit intermediate product is used.
; Q17.15 x Q17.15 gives 30 fractional bits, therefore the
; 64-bit product is shifted right by 15 to return to Q17.15.
;========================================================
fixed_mul32:
    PUSH R12
    PUSH R13

    ; sign = lhs sign XOR rhs sign
    MOV R13, R25
    EOR R13, R21

    ; absolute value of lhs
    SBRS R25, 7
    RJMP fixed_mul32_lhs_abs
    COM R22
    COM R23
    COM R24
    COM R25
    LDI R16, 1
    ADD R22, R16
    CLR R16
    ADC R23, R16
    ADC R24, R16
    ADC R25, R16

fixed_mul32_lhs_abs:
    ; absolute value of rhs
    SBRS R21, 7
    RJMP fixed_mul32_rhs_abs
    COM R18
    COM R19
    COM R20
    COM R21
    LDI R16, 1
    ADD R18, R16
    CLR R16
    ADC R19, R16
    ADC R20, R16
    ADC R21, R16

fixed_mul32_rhs_abs:
    RCALL unsigned_mul32_32_64  ; R7:R0 = abs(lhs) * abs(rhs)

    ; Correct the Q17.15 scale: product >>= 15
    LDI R16, 15
fixed_mul32_shift15:
    LSR R7
    ROR R6
    ROR R5
    ROR R4
    ROR R3
    ROR R2
    ROR R1
    ROR R0
    DEC R16
    BRNE fixed_mul32_shift15

    RCALL finish_signed32_from_u64
    BRCC fixed_mul32_success
    RJMP fixed_mul32_error

fixed_mul32_success:
    CLR R1
    POP R13
    POP R12
    CLC
    RET

fixed_mul32_error:
    CLR R1
    POP R13
    POP R12
    SEC
    RET

;========================================================
; Signed 32-bit Q17.15 division
; result = (lhs << 15) / rhs
;
; The 64-bit numerator preserves 15 fractional bits before the
; The 64-bit numerator preserves fractional precision before integer division.

;========================================================
fixed_div32:
    PUSH R12
    PUSH R13

    ; division by zero
    MOV R16, R18
    OR R16, R19
    OR R16, R20
    OR R16, R21
    BRNE fixed_div32_nonzero
    RJMP fixed_div32_error

fixed_div32_nonzero:
    ; sign = lhs sign XOR rhs sign
    MOV R13, R25
    EOR R13, R21

    ; absolute value of lhs
    SBRS R25, 7
    RJMP fixed_div32_lhs_abs
    COM R22
    COM R23
    COM R24
    COM R25
    LDI R16, 1
    ADD R22, R16
    CLR R16
    ADC R23, R16
    ADC R24, R16
    ADC R25, R16

fixed_div32_lhs_abs:
    ; absolute value of rhs
    SBRS R21, 7
    RJMP fixed_div32_rhs_abs
    COM R18
    COM R19
    COM R20
    COM R21
    LDI R16, 1
    ADD R18, R16
    CLR R16
    ADC R19, R16
    ADC R20, R16
    ADC R21, R16

fixed_div32_rhs_abs:
    ; Save divisor while the 64-bit dividend is constructed
    STS math_divisor,   R18
    STS math_divisor+1, R19
    STS math_divisor+2, R20
    STS math_divisor+3, R21

    ; Build 64-bit numerator = abs(lhs) << 15
    MOV R0, R22
    MOV R1, R23
    MOV R2, R24
    MOV R3, R25
    CLR R4
    CLR R5
    CLR R6
    CLR R7

    LDI R16, 15
fixed_div32_shift15:
    LSL R0
    ROL R1
    ROL R2
    ROL R3
    ROL R4
    ROL R5
    ROL R6
    ROL R7
    DEC R16
    BRNE fixed_div32_shift15

    ; Restore absolute divisor
    LDS R18, math_divisor
    LDS R19, math_divisor+1
    LDS R20, math_divisor+2
    LDS R21, math_divisor+3

    RCALL unsigned_div64_32     ; quotient remains in R7:R0

    RCALL finish_signed32_from_u64
    BRCC fixed_div32_success
    RJMP fixed_div32_error

fixed_div32_success:
    CLR R1
    POP R13
    POP R12
    CLC
    RET

fixed_div32_error:
    CLR R1
    POP R13
    POP R12
    SEC
    RET

;========================================================
; Unsigned 32-bit x 32-bit -> 64-bit multiplication
;
; Inputs:
;   A = R25:R24:R23:R22
;   B = R21:R20:R19:R18
; Output:
;   product = R7:R6:R5:R4:R3:R2:R1:R0
;
; Shift-and-add implementation:
; - R15:R8 holds a 64-bit shifted copy of A
; - B is shifted right once per iteration
;========================================================
unsigned_mul32_32_64:
    PUSH R8
    PUSH R9
    PUSH R10
    PUSH R11
    PUSH R12
    PUSH R13
    PUSH R14
    PUSH R15
    PUSH R16

    CLR R0
    CLR R1
    CLR R2
    CLR R3
    CLR R4
    CLR R5
    CLR R6
    CLR R7

    MOV R8,  R22
    MOV R9,  R23
    MOV R10, R24
    MOV R11, R25
    CLR R12
    CLR R13
    CLR R14
    CLR R15

    LDI R16, 32

unsigned_mul32_loop:
    ; If current multiplier bit is 1, product += shifted multiplicand
    SBRS R18, 0
    RJMP unsigned_mul32_no_add

    ADD R0, R8
    ADC R1, R9
    ADC R2, R10
    ADC R3, R11
    ADC R4, R12
    ADC R5, R13
    ADC R6, R14
    ADC R7, R15

unsigned_mul32_no_add:
    ; multiplicand <<= 1
    LSL R8
    ROL R9
    ROL R10
    ROL R11
    ROL R12
    ROL R13
    ROL R14
    ROL R15

    ; multiplier >>= 1
    LSR R21
    ROR R20
    ROR R19
    ROR R18

    DEC R16
    BRNE unsigned_mul32_loop

    POP R16
    POP R15
    POP R14
    POP R13
    POP R12
    POP R11
    POP R10
    POP R9
    POP R8
    RET

;========================================================
; Unsigned 64-bit division by constant 100
;
; Input/output:
;   R7:R0 = dividend / quotient
; The remainder is temporary and is not returned.
;========================================================
unsigned_div64_by100:
    PUSH R12
    PUSH R16
    PUSH R17

    CLR R12                     ; remainder 0..99
    LDI R16, 64
    LDI R17, 100

unsigned_div64_100_loop:
    LSL R0
    ROL R1
    ROL R2
    ROL R3
    ROL R4
    ROL R5
    ROL R6
    ROL R7
    ROL R12

    CP R12, R17
    BRLO unsigned_div64_100_no_sub

    SUB R12, R17
    INC R0                      ; shifted quotient bit0 was 0, set it to 1

unsigned_div64_100_no_sub:
    DEC R16
    BRNE unsigned_div64_100_loop

    POP R17
    POP R16
    POP R12
    RET

;========================================================
; Unsigned 64-bit / 32-bit division
;
; Inputs:
;   dividend = R7:R0
;   divisor  = R21:R20:R19:R18
; Output:
;   quotient = R7:R0
;
; R11:R8 is the temporary 32-bit remainder.
;========================================================
unsigned_div64_32:
    PUSH R8
    PUSH R9
    PUSH R10
    PUSH R11
    PUSH R16

    CLR R8
    CLR R9
    CLR R10
    CLR R11
    LDI R16, 64

unsigned_div64_32_loop:
    LSL R0
    ROL R1
    ROL R2
    ROL R3
    ROL R4
    ROL R5
    ROL R6
    ROL R7
    ROL R8
    ROL R9
    ROL R10
    ROL R11

    CP  R8,  R18
    CPC R9,  R19
    CPC R10, R20
    CPC R11, R21
    BRLO unsigned_div64_32_no_sub

    SUB R8,  R18
    SBC R9,  R19
    SBC R10, R20
    SBC R11, R21
    INC R0                      ; set current quotient bit

unsigned_div64_32_no_sub:
    DEC R16
    BRNE unsigned_div64_32_loop

    POP R16
    POP R11
    POP R10
    POP R9
    POP R8
    RET

;========================================================
; Convert unsigned 64-bit magnitude to signed 32-bit result
;
; Inputs:
;   magnitude = R7:R0
;   sign bit  = R13 bit7
; Output:
;   R25:R24:R23:R22 signed fixed-point value
;   C=1 if magnitude does not fit signed 32-bit
;========================================================
finish_signed32_from_u64:
    ; Reject magnitudes using bits above bit 31
    MOV R16, R4
    OR R16, R5
    OR R16, R6
    OR R16, R7
    TST R16
    BREQ finish32_check_sign
    RJMP finish32_error

finish32_check_sign:
    SBRS R13, 7
    RJMP finish32_positive

    ; Negative values may have magnitude up to 0x80000000
    LDI R16, 0x80
    CP R3, R16
    BRLO finish32_negative_ok
    BREQ finish32_negative_80000000
    RJMP finish32_error

finish32_negative_80000000:
    MOV R16, R0
    OR R16, R1
    OR R16, R2
    TST R16
    BREQ finish32_negative_ok
    RJMP finish32_error

finish32_negative_ok:
    MOV R22, R0
    MOV R23, R1
    MOV R24, R2
    MOV R25, R3

    ; Convert magnitude to signed two's-complement
    COM R22
    COM R23
    COM R24
    COM R25
    LDI R16, 1
    ADD R22, R16
    CLR R16
    ADC R23, R16
    ADC R24, R16
    ADC R25, R16
    CLC
    RET

finish32_positive:
    ; Positive result must have bit 31 clear
    SBRC R3, 7
    RJMP finish32_error

    MOV R22, R0
    MOV R23, R1
    MOV R24, R2
    MOV R25, R3
    CLC
    RET

finish32_error:
    SEC
    RET

;========================================================
; VALUE STACK: signed 32-bit fixed-point values
;========================================================
value_push:
    PUSH R16
    PUSH R17
    PUSH R18
    PUSH ZL
    PUSH ZH

    LDS R16, value_sp
    CPI R16, VALUE_STACK_MAX
    BRLO value_push_space32
    RJMP value_push_error32

value_push_space32:
    LDI ZL, LOW(value_stack)
    LDI ZH, HIGH(value_stack)

    MOV R17, R16
    LSL R17
    LSL R17                     ; four bytes per value
    ADD ZL, R17
    CLR R18
    ADC ZH, R18

    ST Z+, R22
    ST Z+, R23
    ST Z+, R24
    ST Z,  R25

    INC R16
    STS value_sp, R16

    POP ZH
    POP ZL
    POP R18
    POP R17
    POP R16
    CLC
    RET

value_push_error32:
    POP ZH
    POP ZL
    POP R18
    POP R17
    POP R16
    SEC
    RET

value_pop:
    PUSH R16
    PUSH R17
    PUSH R18
    PUSH ZL
    PUSH ZH

    LDS R16, value_sp
    TST R16
    BRNE value_pop_available32
    RJMP value_pop_error32

value_pop_available32:
    DEC R16
    STS value_sp, R16

    LDI ZL, LOW(value_stack)
    LDI ZH, HIGH(value_stack)

    MOV R17, R16
    LSL R17
    LSL R17
    ADD ZL, R17
    CLR R18
    ADC ZH, R18

    LD R22, Z+
    LD R23, Z+
    LD R24, Z+
    LD R25, Z

    POP ZH
    POP ZL
    POP R18
    POP R17
    POP R16
    CLC
    RET

value_pop_error32:
    POP ZH
    POP ZL
    POP R18
    POP R17
    POP R16
    SEC
    RET

;========================================================
; OPERATOR STACK
;========================================================
operator_push:
    PUSH R17
    PUSH R18
    PUSH ZL
    PUSH ZH

    MOV R18, R16
    LDS R17, operator_sp
    CPI R17, OP_STACK_MAX
    BRLO operator_push_space
    RJMP operator_push_error

operator_push_space:
    LDI ZL, LOW(operator_stack)
    LDI ZH, HIGH(operator_stack)
    ADD ZL, R17
    CLR R16
    ADC ZH, R16

    ST Z, R18
    INC R17
    STS operator_sp, R17

    POP ZH
    POP ZL
    POP R18
    POP R17
    CLC
    RET

operator_push_error:
    POP ZH
    POP ZL
    POP R18
    POP R17
    SEC
    RET

operator_pop:
    PUSH R17
    PUSH R18
    PUSH ZL
    PUSH ZH

    LDS R17, operator_sp
    TST R17
    BRNE operator_pop_available
    RJMP operator_pop_error

operator_pop_available:
    DEC R17
    STS operator_sp, R17

    LDI ZL, LOW(operator_stack)
    LDI ZH, HIGH(operator_stack)
    ADD ZL, R17
    CLR R18
    ADC ZH, R18

    LD R16, Z

    POP ZH
    POP ZL
    POP R18
    POP R17
    CLC
    RET

operator_pop_error:
    POP ZH
    POP ZL
    POP R18
    POP R17
    SEC
    RET

operator_peek:
    PUSH R17
    PUSH R18
    PUSH ZL
    PUSH ZH

    LDS R17, operator_sp
    TST R17
    BRNE operator_peek_available
    RJMP operator_peek_error

operator_peek_available:
    DEC R17

    LDI ZL, LOW(operator_stack)
    LDI ZH, HIGH(operator_stack)
    ADD ZL, R17
    CLR R18
    ADC ZH, R18

    LD R16, Z

    POP ZH
    POP ZL
    POP R18
    POP R17
    CLC
    RET

operator_peek_error:
    POP ZH
    POP ZL
    POP R18
    POP R17
    SEC
    RET

;========================================================
; Display signed 32-bit Q17.15 result
; Input: R25:R24:R23:R22
;
; Q17.15 uses 15 fractional binary bits:
;   real value = stored value / 32768
; The display is rounded to two decimal digits only here, so intermediate
; Rounding is applied only when formatting the displayed result.
; Integer results are shown without ".00".
;========================================================
display_fixed_result:
    PUSH R16
    PUSH R17
    PUSH R18
    PUSH R19
    PUSH R20
    PUSH R21

    ; Process sign and convert to unsigned magnitude
    SBRS R25, 7
    RJMP display_fixed_positive32

    LDI R16, CH_MINUS
    RCALL append_char_to_charbuffer

    COM R22
    COM R23
    COM R24
    COM R25
    LDI R16, 1
    ADD R22, R16
    CLR R16
    ADC R23, R16
    ADC R24, R16
    ADC R25, R16

display_fixed_positive32:
    ; Save the 15-bit fractional field
    MOV R19, R22                ; fraction low byte
    MOV R20, R23                ; fraction high 7 bits
    ANDI R20, 0x7F

    ; Integer part = magnitude >> 15
    LDI R16, 15
display_q15_integer_shift:
    LSR R25
    ROR R24
    ROR R23
    ROR R22
    DEC R16
    BRNE display_q15_integer_shift

    ; Compute rounded hundredths
    ; hundredths = round(fraction * 100 / 32768)
    ; R21:R20:R19 is used as a 24-bit temporary.
    MOV R17, R20                ; save fraction high byte
    MOV R16, R19                ; save fraction low byte

    LDI R18, 100

    ; low byte * 100
    MUL R16, R18
    MOV R19, R0
    MOV R20, R1
    CLR R21

    ; high byte * 100, shifted by 8 bits
    MUL R17, R18
    ADD R20, R0
    ADC R21, R1
    CLR R1

    ; Add half of 32768 (=16384 = 0x004000) for rounding
    LDI R16, 0x40
    ADD R20, R16
    CLR R16
    ADC R21, R16

    ; Divide 24-bit temporary by 32768 -> shift right 15
    LDI R16, 15
display_q15_fraction_shift:
    LSR R21
    ROR R20
    ROR R19
    DEC R16
    BRNE display_q15_fraction_shift

    ; R19 now contains rounded hundredths (0..100)
    CPI R19, 100
    BRNE display_q15_no_carry

    ; Carry rounded 1.00 into the integer part
    CLR R19
    LDI R16, 1
    ADD R22, R16
    CLR R16
    ADC R23, R16
    ADC R24, R16
    ADC R25, R16

display_q15_no_carry:
    ; Display integer part
    RCALL append_u32_decimal

    ; If rounded fractional part is zero, omit decimal point
    TST R19
    BREQ display_fixed_done32

    LDI R16, CH_DOT
    RCALL append_char_to_charbuffer

    ; Split hundredths into tens and ones
    MOV R18, R19
    CLR R20

display_fraction_tens_loop32:
    CPI R18, 10
    BRLO display_fraction_digits32
    SUBI R18, 10
    INC R20
    RJMP display_fraction_tens_loop32

display_fraction_digits32:
    MOV R16, R20
    RCALL append_digit_value

    MOV R16, R18
    RCALL append_digit_value

display_fixed_done32:
    POP R21
    POP R20
    POP R19
    POP R18
    POP R17
    POP R16
    CLC
    RET

;========================================================
; Unsigned 32-bit / 100
; Input/output: R25:R24:R23:R22 = dividend / quotient
; Output: R17 = remainder (0..99)
;========================================================
unsigned_div32_by100:
    LDI R16, 32
    CLR R17
    LDI R18, 100

unsigned_div32_100_loop:
    LSL R22
    ROL R23
    ROL R24
    ROL R25
    ROL R17

    CP R17, R18
    BRLO unsigned_div32_100_no_sub

    SUB R17, R18
    INC R22                     ; shifted quotient bit0 was 0

unsigned_div32_100_no_sub:
    DEC R16
    BRNE unsigned_div32_100_loop
    RET

;========================================================
; Unsigned 32-bit / 10
; Input/output: R25:R24:R23:R22 = dividend / quotient
; Output: R17 = remainder digit 0..9
;========================================================
unsigned_div32_by10:
    LDI R16, 32
    CLR R17
    LDI R18, 10

unsigned_div32_10_loop:
    LSL R22
    ROL R23
    ROL R24
    ROL R25
    ROL R17

    CP R17, R18
    BRLO unsigned_div32_10_no_sub

    SUB R17, R18
    INC R22

unsigned_div32_10_no_sub:
    DEC R16
    BRNE unsigned_div32_10_loop
    RET

;========================================================
; Append unsigned 32-bit integer as decimal characters
; Input: R25:R24:R23:R22 = unsigned integer
;
; Digits are generated by repeated division by 10 and temporarily stored
; backwards in decimal_digits, then appended in the correct order.
;========================================================
append_u32_decimal:
    PUSH R16
    PUSH R17
    PUSH R18
    PUSH R19
    PUSH ZL
    PUSH ZH

    ; Zero case
    MOV R16, R22
    OR R16, R23
    OR R16, R24
    OR R16, R25
    BRNE append_u32_nonzero

    CLR R16
    RCALL append_digit_value
    RJMP append_u32_done

append_u32_nonzero:
    LDI ZL, LOW(decimal_digits)
    LDI ZH, HIGH(decimal_digits)
    CLR R19                     ; number of generated digits

append_u32_extract_loop:
    RCALL unsigned_div32_by10
    ST Z+, R17                  ; store remainder digit
    INC R19

    MOV R16, R22
    OR R16, R23
    OR R16, R24
    OR R16, R25
    BRNE append_u32_extract_loop

append_u32_output_loop:
    LD R16, -Z
    RCALL append_digit_value
    DEC R19
    BRNE append_u32_output_loop

append_u32_done:
    POP ZH
    POP ZL
    POP R19
    POP R18
    POP R17
    POP R16
    RET

;========================================================
; Append one digit value 0..9
; Input: R16 = numeric digit
;========================================================
append_digit_value:
    PUSH R17
    LDI R17, CH_0
    ADD R16, R17
    RCALL append_char_to_charbuffer
    POP R17
    RET

;========================================================
; Clear charbuffer and reset cursor
;========================================================
clear_charbuffer:
    PUSH ZL
    PUSH ZH
    PUSH R16
    PUSH R18

    LDI ZL, LOW(charbuffer)
    LDI ZH, HIGH(charbuffer)

    LDI R18, 16
    LDI R16, CH_BLANK

clear_charbuffer_loop:
    ST Z+, R16
    DEC R18
    BRNE clear_charbuffer_loop

    CLR R16
    STS charbuffer_cursor, R16

    POP R18
    POP R16
    POP ZH
    POP ZL
    RET

;========================================================
; Append one character to charbuffer
; Input: R16 = character index
; Output: C=0 stored, C=1 buffer full
;
; A full character buffer is treated as an input error.

;========================================================
append_char_to_charbuffer:
    PUSH ZL
    PUSH ZH
    PUSH R17
    PUSH R18

    MOV R18, R16
    LDS R17, charbuffer_cursor
    CPI R17, 16
    BRLO append_char_space
    RJMP append_char_full

append_char_space:
    LDI ZL, LOW(charbuffer)
    LDI ZH, HIGH(charbuffer)

append_char_offset_loop:
    TST R17
    BREQ append_char_store
    ADIW ZL, 1
    DEC R17
    RJMP append_char_offset_loop

append_char_store:
    ST Z, R18

    LDS R17, charbuffer_cursor
    INC R17
    STS charbuffer_cursor, R17

    POP R18
    POP R17
    POP ZH
    POP ZL
    CLC
    RET

append_char_full:
    POP R18
    POP R17
    POP ZH
    POP ZL
    SEC
    RET

;========================================================
; Clear screenbuffer
;========================================================
screen_clear_buffer:
    LDI ZL, LOW(screenbuffer)
    LDI ZH, HIGH(screenbuffer)
    CLR temp
    LDI cnt, 70
clear_sb_loop:
    ST Z+, temp
    DEC cnt
    BRNE clear_sb_loop
    RET

;========================================================
; Render charbuffer -> screenbuffer
;========================================================
render_charbuffer_to_screenbuffer:
    RCALL screen_clear_buffer

    ; Y -> charbuffer
    LDI YL, LOW(charbuffer)
    LDI YH, HIGH(charbuffer)

    CLR R24                     ; char position 0..15

render_char_loop:
    LD  R25, Y+                 ; char index
    MOV R16, R25
    MOV R17, R24
    RCALL draw_char_at

    INC R24
    CPI R24, 16
    BRNE render_char_loop

    RET

;========================================================
; draw_char_at
; Inputs:
;   R16 = char index
;   R17 = char position (0..15)
;========================================================
draw_char_at:
    PUSH R18
    PUSH R19
    PUSH R20
    PUSH R21
    PUSH R22
    PUSH R23
    PUSH R24
    PUSH R25
    PUSH ZL
    PUSH ZH

    ; base column = charpos * 5
    MOV R23, R17
    LSL R23
    LSL R23                    ; charpos * 4
    ADD R23, R17               ; charpos * 5

    CLR R24                    ; row = 0..6

draw_char_row_loop:
    ; Z = CharTable + char_index*8 + row
    LDI ZL, LOW(CharTable<<1)
    LDI ZH, HIGH(CharTable<<1)

    MOV R18, R16
    LSL R18
    LSL R18
    LSL R18                    ; char_index*8

    ADD ZL, R18                ; add char_index*8
    CLR R19
    ADC ZH, R19                ; handle carry

    ADD ZL, R24                ; add row
    ADC ZH, R19

    LPM R20, Z                 ; R20 = 5-bit row pattern

    ; move 5 useful bits to top side
    LSL R20
    LSL R20
    LSL R20                    ; bit4 now in bit7

    MOV R25, R23               ; current screen column
    LDI R21, 5

draw_char_bit_loop:
    LSL R20                    ; current pixel -> Carry
    BRCC no_pixel_here

    ; set pixel(row=R24, col=R25)
    RCALL screen_set_pixel

no_pixel_here:
    INC R25
    DEC R21
    BRNE draw_char_bit_loop

    INC R24
    CPI R24, 7
    BRNE draw_char_row_loop

    POP ZH
    POP ZL
    POP R25
    POP R24
    POP R23
    POP R22
    POP R21
    POP R20
    POP R19
    POP R18
    RET

;========================================================
; screen_set_pixel
; Inputs:
;   R24 = row (0..6)
;   R25 = col (0..79)
;========================================================
screen_set_pixel:
    PUSH R16
    PUSH R17
    PUSH R18
    PUSH R19
    PUSH ZL
    PUSH ZH

    LDI ZL, LOW(screenbuffer)
    LDI ZH, HIGH(screenbuffer)

    ; add row * 10 to select the corresponding row bytes
    MOV R16, R24
screen_set_row_offset_loop:
    TST R16
    BREQ screen_set_row_done
    ADIW ZL, 10
    DEC R16
    RJMP screen_set_row_offset_loop

screen_set_row_done:
    ; divide column by 8 to identify the correct byte in the row
    MOV R16, R25
screen_set_col_byte_loop:
    CPI R16, 8
    BRLO screen_set_col_byte_done
    ADIW ZL, 1
    SUBI R16, 8
    RJMP screen_set_col_byte_loop

screen_set_col_byte_done:
    ; R16 = col % 8 gives the position of bit inside the byte
    ; R16 = 0 -> bit7, R16 = 7 -> bit0
    LDI R17, 0x80
screen_set_mask_loop:
    TST R16
    BREQ screen_set_mask_done
    LSR R17
    DEC R16
    RJMP screen_set_mask_loop

screen_set_mask_done:
    LD  R18, Z
    OR  R18, R17
    ST  Z, R18

    POP ZH
    POP ZL
    POP R19
    POP R18
    POP R17
    POP R16
    RET

;========================================================
; Refresh ONE screen row from screenbuffer
;
; screen_rowcnt mapping:
;   8 -> dummy row8
;   7 -> buffer row6
;   6 -> buffer row5
;   ...
;   1 -> buffer row0
;
; One row is refreshed per Timer0 interrupt.
; the next Timer0 interrupt.
;========================================================
screen_refresh_one_row:
    ; Disable outputs before shifting new column/row data
    SBI PORTB, 4
    NOP
    NOP

    ; Restore current multiplexing state
    LDS rowcnt, screen_rowcnt
    LDS rowpat, screen_rowpat

    ; rowcnt = 8 -> dummy row8
    CPI rowcnt, 8
    BRNE refresh_visible_row

    ; dummy row has all columns off
    CLR datareg
    LDI cnt, 10
refresh_send_dummy_bytes:
    RCALL shift_out_8bits
    DEC cnt
    BRNE refresh_send_dummy_bytes
    RJMP refresh_send_row_select

refresh_visible_row:
    ; Z points to the beginning of screenbuffer
    LDI ZL, LOW(screenbuffer)
    LDI ZH, HIGH(screenbuffer)

    ; rowcnt=7 -> row6, ... rowcnt=1 -> row0
    MOV temp, rowcnt
    DEC temp

refresh_row_offset_loop:
    TST temp
    BREQ refresh_row_offset_done
    ADIW ZL, 10
    DEC temp
    RJMP refresh_row_offset_loop

refresh_row_offset_done:
    ; Send bytes in reverse order so column 80 is shifted first
    ADIW ZL, 10
    LDI cnt, 10

refresh_send_10_buffer_bytes:
    LD datareg, -Z
    RCALL shift_out_8bits
    DEC cnt
    BRNE refresh_send_10_buffer_bytes

refresh_send_row_select:
    ; Send 8 row-select bits using the ROR row pattern
    LDI cnt, 8
    CLC

refresh_rowbit_loop:
    CBI PORTB, 3
    ROR rowpat
    BRCC refresh_rowbit_zero
    SBI PORTB, 3
refresh_rowbit_zero:
    CBI PORTB, 5
    SBI PORTB, 5
    DEC cnt
    BRNE refresh_rowbit_loop

    ; Latch shifted data then enable outputs
    CBI PORTB, 4
    SBI PORTB, 4                 ; rising edge -> latch
    NOP
    NOP
    CBI PORTB, 4                 ; OE active low -> row becomes visible

    ; rowpat was advanced by the 8 ROR operations: save it for next interrupt
    STS screen_rowpat, rowpat

    ; Move to next row slot
    DEC rowcnt
    BRNE refresh_store_rowcnt

    ; Full frame completed: restart from dummy row8
    LDI rowcnt, 8
    LDI rowpat, 0x01
    STS screen_rowpat, rowpat

refresh_store_rowcnt:
    STS screen_rowcnt, rowcnt
    RET

;========================================================
; Shift out 8 bits from datareg
;========================================================
shift_out_8bits:
    PUSH R18
    LDI R18, 8
    CLC
shift8_loop:
    CBI PORTB, 3
    ROR datareg
    BRCC shift8_zero
    SBI PORTB, 3
shift8_zero:
    CBI PORTB, 5
    SBI PORTB, 5
    DEC R18
    BRNE shift8_loop
    POP R18
    RET

;========================================================
; Character table
; 8 bytes per character
; only 5 rightmost bits are meaningful
;========================================================
CharTable:
    ; CH_BLANK
    .DB 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00

    ; CH_0
    .DB 0x0E,0x11,0x13,0x15,0x19,0x11,0x0E,0x00

    ; CH_1
    .DB 0x04,0x0C,0x04,0x04,0x04,0x04,0x0E,0x00

    ; CH_2
    .DB 0x0E,0x11,0x01,0x02,0x04,0x08,0x1F,0x00

    ; CH_3
    .DB 0x1E,0x01,0x01,0x06,0x01,0x01,0x1E,0x00

    ; CH_4
    .DB 0x02,0x06,0x0A,0x12,0x1F,0x02,0x02,0x00

    ; CH_5
    .DB 0x1F,0x10,0x1E,0x01,0x01,0x11,0x0E,0x00

    ; CH_6
    .DB 0x06,0x08,0x10,0x1E,0x11,0x11,0x0E,0x00

    ; CH_7
    .DB 0x1F,0x01,0x02,0x04,0x08,0x08,0x08,0x00

    ; CH_8
    .DB 0x0E,0x11,0x11,0x0E,0x11,0x11,0x0E,0x00

    ; CH_9
    .DB 0x0E,0x11,0x11,0x0F,0x01,0x02,0x0C,0x00

    ; CH_PLUS
    .DB 0x00,0x04,0x04,0x1F,0x04,0x04,0x00,0x00

    ; CH_MINUS
    .DB 0x00,0x00,0x00,0x1F,0x00,0x00,0x00,0x00

    ; CH_MUL ; x
    .DB 0x00,0x11,0x0A,0x04,0x0A,0x11,0x00,0x00

    ; CH_DIV ; dot, bar, dot
    .DB 0x04,0x00,0x00,0x1F,0x00,0x00,0x04,0x00

    ; CH_EQ
    .DB 0x00,0x00,0x1F,0x00,0x1F,0x00,0x00,0x00

    ; CH_E
    .DB 0x1F,0x10,0x1E,0x10,0x10,0x10,0x1F,0x00

    ; CH_R ; lowercase-style r
    .DB 0x00,0x00,0x16,0x19,0x10,0x10,0x10,0x00

    ; CH_DOT ; decimal point
    .DB 0x00,0x00,0x00,0x00,0x00,0x06,0x06,0x00

    ; CH_LPAREN ; (
    .DB 0x02,0x04,0x08,0x08,0x08,0x04,0x02,0x00

    ; CH_RPAREN ; )
    .DB 0x08,0x04,0x02,0x02,0x02,0x04,0x08,0x00
