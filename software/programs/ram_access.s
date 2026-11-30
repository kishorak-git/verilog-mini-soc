.text
.globl _start
_start:
    addi x1, x0, 0x100
    addi x2, x0, 0x123
    sw   x2, 0(x1)
    addi x3, x0, -1
    sb   x3, 1(x1)
    lbu  x4, 1(x1)
    lb   x5, 1(x1)
    addi x6, x0, 0x55
    sh   x6, 2(x1)
    lhu  x7, 2(x1)
    lh   x8, 2(x1)
    lw   x9, 0(x1)
    sw   x4, 4(x1)
    sw   x5, 8(x1)
    sw   x9, 12(x1)
done:
    jal x0, done
