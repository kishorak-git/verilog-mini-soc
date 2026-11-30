.text
.globl _start
_start:
    lui  x1, 0x1
    addi x2, x0, 0x5a
    sw   x2, 0(x1)
    addi x3, x0, 0x33
    sb   x3, 1(x1)
    lw   x4, 0(x1)

    lui  x5, 0x2
    addi x6, x0, 0x123
    sw   x6, 8(x5)
    lw   x7, 8(x5)
    addi x8, x0, 1
    sw   x8, 0(x5)
    addi x9, x0, 0
    sw   x9, 0(x5)
    lw   x10, 0(x5)

    sw   x4, 0(x0)
    sw   x7, 4(x0)
done:
    jal x0, done
