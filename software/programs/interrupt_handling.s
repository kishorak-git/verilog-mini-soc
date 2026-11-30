.text
.globl _start
_start:
    lui  x10, 0x5
    addi x11, x0, 1
    sw   x11, 4(x10)
    sw   x11, 12(x10)
    lui  x12, 0x1
    srli x12, x12, 1
    csrrw x0, mie, x12
    addi x13, x0, 8
    csrrw x0, mstatus, x13
    .rept 13
    nop
    .endr
    addi x14, x0, 0x44
    sw   x14, 64(x0)
main_done:
    jal x0, main_done

    .rept 39
    nop
    .endr
    .org 0x100
trap_handler:
    csrrs x20, mcause, x0
    lw    x21, 16(x10)
    sw    x11, 8(x10)
    addi  x23, x0, 1
    sw    x23, 0(x0)
    mret
