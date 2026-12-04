#!/bin/bash

set -u

echo "=========================================="
echo " TASK 1 - ARM CROSS COMPILATION & QEMU"
echo "=========================================="

# STEP 1: Create source code
echo
echo "[STEP 1] Creating hello.c"

cat > hello.c <<'C'
#include <stdio.h>

int main(void)
{
    printf("Hello from ARMv7 under QEMU!\n");
    return 0;
}
C

# STEP 2: Native compilation
echo
echo "[STEP 2] Native compilation (x86_64)"

gcc hello.c -o hello_native
file hello_native
echo "Native execution:"
./hello_native

# STEP 3: ARM cross-compilation
echo
echo "[STEP 3] ARM cross-compilation"

arm-linux-gnueabihf-gcc hello.c -o hello_arm
file hello_arm

# STEP 4: Direct ARM execution attempt
echo
echo "[STEP 4] Trying to execute ARM binary directly"

if ./hello_arm; then
    echo "ARM binary executed directly."
    echo "Your system may have ARM binfmt/QEMU integration enabled."
else
    echo "Expected: direct execution failed."
    echo "Reason: x86_64 Linux cannot natively execute ARM instructions."
fi

# STEP 5: QEMU dynamic execution
echo
echo "[STEP 5] Executing dynamic ARM binary with QEMU"

qemu-arm -L /usr/arm-linux-gnueabihf ./hello_arm

# STEP 6: Static ARM compilation
echo
echo "[STEP 6] Building static ARM binary"

arm-linux-gnueabihf-gcc -static hello.c -o hello_arm_static
file hello_arm_static

# STEP 7: QEMU static execution
echo
echo "[STEP 7] Executing static ARM binary with QEMU"

qemu-arm ./hello_arm_static

echo
echo "=========================================="
echo " TASK 1 COMPLETED"
echo "=========================================="
