.text
.globl _start
_start:
    addi x1, x0, 5
    addi x2, x0, 0
loop:
    add  x2, x2, x1
    addi x1, x1, -1
    bne  x1, x0, loop
    sw   x2, 0(x0)
    addi x3, x0, 1
    jal  x4, skip
    addi x3, x0, 99
skip:
    addi x5, x0, 77
    lui  x6, 0x80000
    lui  x7, 0x80000
    addi x7, x7, -1
    blt  x7, x6, blt_taken
    addi x8, x0, 1
blt_taken:
    bge  x7, x6, bge_taken
    addi x9, x0, 99
bge_taken:
    addi x9, x0, 2
done:
    jal x0, done
