#include <stdlib.h>
#include <stdio.h>
#include <time.h>

#define WIDTH 512
#define HEIGHT 512
#define SIZE (WIDTH * HEIGHT)

int main() {
    unsigned char *image = (unsigned char*)malloc(SIZE * sizeof(unsigned char));
    unsigned char threshold = 128;

    // Create a 16-byte buffer where every byte is the threshold value
    unsigned char thresh_array[16];
    for(int i=0; i<16; i++) thresh_array[i] = threshold;

    // Load image (Same as C version)
    FILE *fIn = fopen("Angela_512x512.raw", "rb");
    fread(image, 1, SIZE, fIn);
    fclose(fIn);

    clock_t start = clock();

    // SIMD processing 16 pixels at a time
    for (int iter = 0; iter < 100; iter++) {
        __asm__ (
            "movq %[img], %%rax \n"           // Load image pointer into RAX [cite: 140]
            "movq %[size], %%rcx \n"         // Load total size into RCX [cite: 141]
            "movdqu (%[t_arr]), %%xmm1 \n"  // Load 16 copies of threshold into XMM1

            "loop_simd: \n"
            "movdqu (%%rax), %%xmm0 \n"     // Load 16 pixels into XMM0
            "pcmpgtb %%xmm1, %%xmm0 \n"     // Compare: if (pixel > threshold) XMM0 = 0xFF else 0x00
            "movdqu %%xmm0, (%%rax) \n"     // Store 16 results back to memory [cite: 143]

            "add $16, %%rax \n"             // Move pointer to next 16 pixels [cite: 144]
            "sub $16, %%rcx \n"             // Decrement counter by 16 [cite: 145]
            "jnz loop_simd \n"              // Repeat until RCX is 0 [cite: 110]

            : // No outputs (we modify memory directly via pointer) [cite: 192]
            : [img] "r" (image), [size] "r" ((long long)SIZE), [t_arr] "r" (thresh_array)
            : "rax", "rcx", "xmm0", "xmm1", "memory"
        );
    }

    clock_t end = clock();
    printf("SIMD Computing time: %f s\n", (float)(end - start) / CLOCKS_PER_SEC);

    // Write result
    FILE *fOut = fopen("Angela_out_SIMD.raw", "wb");
    fwrite(image, 1, SIZE, fOut);
    fclose(fOut);

    free(image);
    return 0;
}
