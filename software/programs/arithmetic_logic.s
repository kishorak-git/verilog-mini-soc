.text
.globl _start
_start:
    addi x1, x0, 12
    addi x2, x0, -5
    add  x3, x1, x2
    sub  x4, x1, x2
    andi x5, x1, 7
    ori  x6, x2, 16
    xor  x7, x1, x2
    slli x8, x1, 3
    srli x9, x8, 2
    srai x10, x2, 1
    slt  x11, x2, x1
    sltu x12, x2, x1
    lui  x13, 0x80000
    slti x14, x13, 0
    sltiu x15, x13, -1
    auipc x17, 0
    sw x3, 0(x0)
    sw x4, 4(x0)
    sw x11, 8(x0)
    sw x12, 12(x0)
    sw x8, 16(x0)
done:
    jal x0, done
