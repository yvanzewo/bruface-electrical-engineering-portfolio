# Electrical engineering projects at Bruface

Yvan Dongmo Zewo · MSc student in Electrical Engineering · Brussels Faculty of Engineering (ULB & VUB)

These 15 projects span my first year of the master’s programme. For RF work, start with the 28 GHz bench measurements, the indoor ray tracer or the SDR receiver. For hardware, the FPGA and AVR projects include implementation files.

[LinkedIn project portfolio](https://www.linkedin.com/in/yvan-dongmo-zewo/details/projects/)


### Wireless communications and RF

- [28 GHz 5G Transceiver Power Measurements](#28ghz-power)
- [Indoor 5G Coverage Mapping with MATLAB Ray Tracing](#indoor-5g)
- [OFDM and Single-Carrier Receivers on Software-Defined Radio](#ofdm-sdr)

### Hardware and embedded systems

- [AES-128 Encryption Core on FPGA](#aes-fpga)
- [Fixed-Point Calculator in AVR Assembly on ATmega328P](#avr-calculator)
- [Two-Stage CMOS Operational Amplifier Design](#cmos-op-amp)
- [CMOS Voltage-to-Pulse-Width Conversion in LTspice](#voltage-to-pwm)
- [Processor Architecture Labs in RiSC-16 Assembly and C](#risc16-simd)

### Networks, control and instrumentation

- [IP Routing, VLANs and Network Troubleshooting](#routing-vlans)
- [Cascaded Feedback Control for a Centrifugal Ring Positioner](#ring-positioner)
- [Frequency Response Measurement with Multisine Excitation](#frequency-response)

### Signal processing and data-driven modeling

- [Digital Image Restoration with Wiener Filtering](#motion-deblurring)
- [Image Sampling and Reconstruction in MATLAB](#image-sampling)
- [System Identification and FIR Model Order Selection](#fir-model-order)
- [Neural Network Classification from Scratch in Python](#iris-classifier)

<a id="28ghz-power"></a>

## 28 GHz 5G Transceiver Power Measurements

Measured the DC power drawn by a 28 GHz radio as antenna branches were enabled in transmit and receive modes. The frequency converter drew about 5.78 W across settings. The beamformer drew 3.30 W at baseline, with power increasing almost linearly with active antenna count.

**Techniques** · RF measurements · 5G · mmWave

[measurements.xlsx](01-28ghz-power-measurements.xlsx) · [report.pdf](01-28ghz-power-report.pdf)

![28 GHz 5G Transceiver Power Measurements — project result](01-28ghz-power.jpg)

<a id="indoor-5g"></a>

## Indoor 5G Coverage Mapping with MATLAB Ray Tracing

Built a MATLAB ray tracer for a 20 m × 25 m indoor floor plan. Checked the reflection and transmission geometry against hand calculations before estimating received power and data rate. The simulation predicted full coverage at −80 dBm and a path-loss exponent of 2.18.

Extract the MATLAB sources into one directory. Start with ray_tracing_full.m and use the single-reflection and single-transmission scripts to inspect the geometry checks.

**Techniques** · MATLAB · Ray tracing · Radio propagation

[report.pdf](02-indoor-5g-report.pdf) · [Download source files](02-indoor-5g-sources.zip)

![Indoor 5G Coverage Mapping with MATLAB Ray Tracing — project result](02-indoor-5g.jpg)

<a id="ofdm-sdr"></a>

## OFDM and Single-Carrier Receivers on Software-Defined Radio

Our team compared single-carrier QAM and OFDM under noise and multipath. We implemented Gardner timing recovery and correlation-based synchronization and decoded an over-the-air signal with an ADALM-Pluto SDR.

**Techniques** · MATLAB · OFDM · Software-defined radio

[report.pdf](03-ofdm-sdr-report.pdf) · [Download source files](03-ofdm-sdr-sources.zip)

![OFDM and Single-Carrier Receivers on Software-Defined Radio — project result](03-ofdm-sdr.jpg)

<a id="aes-fpga"></a>

## AES-128 Encryption Core on FPGA

In a two-person project, we tested each AES transformation separately and integrated the round logic under finite-state control. The Basys 3 implementation completed one encryption in 40 clock cycles.

The source archive separates VHDL design units, simulation testbenches and board constraints. Use Vivado with the Basys 3 target and select an AES testbench to inspect the round logic.

**Techniques** · VHDL · Vivado · FPGA

[report.pdf](04-aes-fpga-report.pdf) · [Download source files](04-aes-fpga-sources.zip)

![AES-128 Encryption Core on FPGA — project result](04-aes-fpga.jpg)

<a id="avr-calculator"></a>

## Fixed-Point Calculator in AVR Assembly on ATmega328P

Implemented a keypad expression evaluator with signed Q17.15 arithmetic, operator precedence and parentheses. Two timers handle display multiplexing and audible error feedback. The expression (25.5 − 8/9) × 3 + 2 returns 75.83.

The assembly targets the ATmega328P and uses its device definitions. The report documents the keypad, display and timer assignments.

**Techniques** · AVR assembly · Fixed-point arithmetic · Embedded systems

[firmware.asm](05-avr-calculator-firmware.asm) · [report.pdf](05-avr-calculator-report.pdf)

![Fixed-Point Calculator in AVR Assembly on ATmega328P — project result](05-avr-calculator.jpg)

<a id="cmos-op-amp"></a>

## Two-Stage CMOS Operational Amplifier Design

Our team sized a two-stage amplifier for a 4 pF load. LTspice predicted 46.45 dB DC gain, 18.78 MHz gain-bandwidth and 93.7° phase margin. We compared the transistor-level response with hand calculations and a MATLAB small-signal model.

The schematic uses the lab transistor model. The report includes the simulation results and small-signal calculations.

**Techniques** · LTspice · Analog IC design · MATLAB

[report.pdf](06-cmos-op-amp-report.pdf) · [schematic.asc](06-cmos-op-amp-schematic.asc)

![Two-Stage CMOS Operational Amplifier Design — project result](06-cmos-op-amp.jpg)

<a id="voltage-to-pwm"></a>

## CMOS Voltage-to-Pulse-Width Conversion in LTspice

Built a sawtooth generator and a CMOS converter that encodes an analog voltage in pulse duration. The plotted clock and PWM traces come from a transient simulation at one reference-voltage setting.

The schematics reference the CMOS model library used in the lab. Running the original transistor-level simulation requires the corresponding device models.

**Techniques** · LTspice · CMOS · Pulse-width modulation

[converter.asc](07-voltage-to-pwm-converter.asc) · [sawtooth.asc](07-voltage-to-pwm-sawtooth.asc)

![CMOS Voltage-to-Pulse-Width Conversion in LTspice — project result](07-voltage-to-pwm.jpg)

<a id="risc16-simd"></a>

## Processor Architecture Labs in RiSC-16 Assembly and C

Compared RiSC-16 instruction sequences for shifts and unsigned multiplication. In the SIMD exercise, an x86 loop loads 16 pixel values per iteration for a packed comparison. The C file contains the original lab implementation, including its signed-byte comparison.

**Techniques** · Computer architecture · Assembly · SIMD

[threshold.c](08-risc16-simd-threshold.c) · [multiply-isc1.txt](08-risc16-simd-multiply-isc1.txt) · [multiply-isc2.txt](08-risc16-simd-multiply-isc2.txt)

![Processor Architecture Labs in RiSC-16 Assembly and C — project result](08-risc16-simd.jpg)

<a id="routing-vlans"></a>

## IP Routing, VLANs and Network Troubleshooting

Our team configured RIPv2, removed a link and observed recovery over an alternate route. We also tested VLAN isolation and inspected 802.1Q tags with Wireshark to follow packets through inter-VLAN routing.

**Techniques** · RIPv2 · 802.1Q · Wireshark

[dynamic-routing.pdf](09-routing-vlans-dynamic-routing.pdf)

![IP Routing, VLANs and Network Troubleshooting — project result](09-routing-vlans.jpg)

<a id="ring-positioner"></a>

## Cascaded Feedback Control for a Centrifugal Ring Positioner

Our team identified the motor from measurements and modeled the ring from physical principles. We tuned an inner proportional speed loop and an outer PI position loop while accounting for actuator saturation. The outer-loop design gave a settling time of about 1.66 s.

**Techniques** · Feedback control · System identification · Simulink

[report.pdf](10-ring-positioner-report.pdf)

![Cascaded Feedback Control for a Centrifugal Ring Positioner — project result](10-ring-positioner.jpg)

<a id="frequency-response"></a>

## Frequency Response Measurement with Multisine Excitation

Measured a linear system using multisine and noise excitation. Compared constant, random and Schroeder phase patterns to examine crest factor and measurement quality. The figure shows a measurement at an 8 kHz sampling frequency.

**Techniques** · Instrumentation · Multisine excitation · Frequency response

[report.pdf](11-frequency-response-report.pdf) · [multisine.m](11-frequency-response-multisine.m)

![Frequency Response Measurement with Multisine Excitation — project result](11-frequency-response.jpg)

<a id="motion-deblurring"></a>

## Digital Image Restoration with Wiener Filtering

Our team compared inverse and Wiener filtering on motion-blurred images with added Gaussian noise. We varied the regularization parameter and measured the reconstruction with PSNR, SSIM and mean squared error.

**Techniques** · Image processing · Deconvolution · MATLAB

[wiener_pipeline.m](wiener_pipeline.m) · [report.pdf](12-motion-deblurring-report.pdf)

![Digital Image Restoration with Wiener Filtering — project result](12-motion-deblurring.jpg)

<a id="image-sampling"></a>

## Image Sampling and Reconstruction in MATLAB

Downsampled a brick-pattern image with and without a low-pass filter. The side-by-side outputs show how prefiltering suppresses aliasing. A separate interpolation exercise examines which details survive resampling.

Extract the MATLAB scripts and the brick image into the same folder before running the decimation exercise.

**Techniques** · MATLAB · Digital signal processing · Anti-aliasing

[Download source files](13-image-sampling-sources.zip)

![Image Sampling and Reconstruction in MATLAB — project result](13-image-sampling.jpg)

<a id="fir-model-order"></a>

## System Identification and FIR Model Order Selection

Our team fitted FIR models with 1 to 100 coefficients. Training error favored the largest model, while AIC and validation selected roughly 20–22 coefficients in the original noise setting.

**Techniques** · MATLAB · Least squares · Model selection

[report.pdf](14-fir-model-order-report.pdf) · [model-order.m](14-fir-model-order-model-order.m)

![System Identification and FIR Model Order Selection — project result](14-fir-model-order.jpg)

<a id="iris-classifier"></a>

## Neural Network Classification from Scratch in Python

Our team implemented a 4–8–3 classifier with manual backpropagation and batch gradient descent. After standardizing the four features from training statistics, the model correctly classified all 30 held-out Iris samples.

Run the Python file with NumPy, Matplotlib and scikit-learn installed. The script loads the Iris dataset through scikit-learn.

**Techniques** · Python · NumPy · Neural networks

[classifier.py](15-iris-classifier-classifier.py) · [report.pdf](15-iris-classifier-report.pdf)

![Neural Network Classification from Scratch in Python — project result](15-iris-classifier.jpg)
