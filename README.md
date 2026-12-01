# RV32I CPU-Driven Verilog Mini SoC

[![Windows CPU and SoC Regression](https://github.com/kishorak-git/verilog-mini-soc/actions/workflows/verilog-regression.yml/badge.svg?branch=main)](https://github.com/kishorak-git/verilog-mini-soc/actions/workflows/verilog-regression.yml)
[![Linux Simulation and Synthesis](https://github.com/kishorak-git/verilog-mini-soc/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/kishorak-git/verilog-mini-soc/actions/workflows/ci.yml)
![Simulation](https://img.shields.io/badge/simulation-Icarus%20Verilog-blue)
![Language](https://img.shields.io/badge/language-Verilog-orange)
![Regression](https://img.shields.io/badge/regression-710%20checks-brightgreen)

## Project overview

This repository contains a simulation-verified, single-cycle RV32I CPU-driven
Mini SoC implemented in Verilog. It includes a separate instruction memory, a
CPU-to-SoC data-bus adapter, and a shared byte-enabled peripheral bus. The
legacy external-bus `mini_soc` top remains available alongside `mini_soc_cpu`.

The project is verified with Icarus Verilog and Yosys generic synthesis. These
results are not FPGA board validation, timing closure, or hardware performance
claims.

## Architecture

`mini_soc_cpu` connects the RV32I core, independent instruction memory,
CPU-to-SoC adapter, and shared `mini_soc_bus`. The adapter rejects addresses
outside the 16-bit SoC address space and generates byte strobes for subword
loads and stores. The existing `mini_soc` external interface remains
full-word compatible.

| Address range | Peripheral |
|---|---|
| `0x0000–0x0FFF` | RAM |
| `0x1000–0x1FFF` | GPIO |
| `0x2000–0x2FFF` | Timer |
| `0x3000–0x3FFF` | UART |
| `0x4000–0x4FFF` | SPI |
| `0x5000–0x5FFF` | Interrupt Controller |

Instruction memory is separate from the data bus: it is 4 KiB (1024 32-bit
words), initializes unused words to NOP, and can be loaded with one 32-bit
hexadecimal instruction per line.

### CPU and instruction scope

The CPU implements the RV32I base integer instruction set used by this design:

- LUI, AUIPC, JAL, JALR.
- BEQ, BNE, BLT, BGE, BLTU, BGEU.
- LB, LH, LW, LBU, LHU; SB, SH, SW.
- ADDI, SLTI, SLTIU, XORI, ORI, ANDI, SLLI, SRLI, SRAI.
- ADD, SUB, SLL, SLT, SLTU, XOR, SRL, SRA, OR, AND.
- FENCE is decoded as a no-op; ECALL, EBREAK, and MRET are handled.

Machine-mode support includes a selected CSR set (`mstatus`, `misa`, `mie`,
`mtvec`, `mscratch`, `mepc`, `mcause`, `mtval`, `mip`), the six register and
immediate CSR read/write/set/clear instructions, synchronous traps, and machine
external interrupts. The interrupt controller supplies GPIO, Timer, UART, and
SPI event sources with fixed priority.

This is not a claim of support for every optional RISC-V extension or the full
privileged architecture. RV32M, RV32A, Zifencei, compressed instructions,
floating-point, user mode, debug mode, and machine software/timer interrupts
are not implemented. See [docs/architecture.md](docs/architecture.md) for the
implemented subset and trap details.

## Software demonstrations and assembler

Five source/image pairs are provided under `software/programs/`:

1. Arithmetic and logic.
2. Branches and loops.
3. RAM reads and writes.
4. GPIO and Timer access.
5. Interrupt handling.

The dependency-free local assembler, `scripts/assemble_rv32i.py`, assembles
this program subset and emits exactly eight hexadecimal digits per instruction
line. It can verify image/source consistency without changing files:

```powershell
python.exe .\scripts\assemble_rv32i.py --check
```

```bash
python3 scripts/assemble_rv32i.py --check
```

Use `--regenerate` to verify existing images before rewriting them canonically.
Use `--update` only when intentionally changing a program image.

## Verification

The latest recorded complete regression result is **17 suites, 710 reported
checks, 0 errors**. It includes the eight-suite Stage 1–3 legacy regression
baseline (**405 checks, 0 errors**), six RV32I module tests, the core test,
CPU/SoC integration, and execution of all five programs on the CPU SoC.

These are simulation results. They do not establish formal correctness,
physical FPGA functionality, timing closure, or compatibility with a specific
board.

### Windows PowerShell

Install Icarus Verilog (both `iverilog.exe` and `vvp.exe`) and Python 3, then
run from the repository root:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\compile_soc.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\run_cpu_regression.ps1
```

The full regression checks assembly images, runs the CPU unit and integration
suites, executes all five software demonstrations, and invokes the existing
Stage 1–3 regression. The legacy-only suite is also available:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\run_all_tests.ps1
```

### Linux

Install Icarus Verilog, Python 3, and Yosys. From the repository root:

```bash
python3 scripts/assemble_rv32i.py --check
bash scripts/run_cpu_regression.sh
yosys -s scripts/synth.ys
```

The legacy-only regression remains available as `bash scripts/run_all.sh`.
The synthesis script performs Yosys hierarchy checks and generic synthesis for
both `mini_soc` and `mini_soc_cpu`; it writes reports under
`simulation/synthesis/`.

## Continuous integration

GitHub Actions runs the complete regression on Windows and Linux. Both
workflows require **17 suites, 710 checks, and 0 errors** before succeeding.

- **Windows:** runs the CPU, SoC, software-program, and eight-suite legacy
  regression, then installs a checksum-pinned Windows OSS CAD Suite, verifies
  the Yosys version, and synthesizes both `mini_soc` and `mini_soc_cpu`.
  Simulation logs and reports are uploaded as one artifact; Yosys statistics
  and JSON netlists are uploaded separately.
- **Linux:** runs the same CPU and legacy regression, then synthesizes both
  SoC hierarchies with Yosys. Simulation logs and reports and Yosys statistics
  and JSON netlists are uploaded as separate artifacts.

The CI workflows provide repeatable simulation and generic synthesis checks.
They are not substitutes for target-device synthesis, timing constraints, or
physical board validation.

## Documentation and historical release

- [Architecture specification](docs/architecture.md)
- [Verification details and commands](docs/verification.md)
- [Historical v1.0.0 release record](docs/releases/v1.0.0.md)

The `v1.0.0` document and tag describe the earlier peripheral-only milestone;
they are retained as historical records and do not describe the later CPU
implementation.

## License

No license file is currently provided. Permission to use, modify, or
redistribute the project should be obtained from the relevant rights holders.

## Waveforms

![UART TX frame](docs/waveforms/uart_tx_frame.png)

UART TX frame for byte 0x41 ('A'): start bit, eight data bits LSB first, and
stop bit.

![SPI transfer](docs/waveforms/spi_transfer.png)

SPI master transfer (mode 0, divider 2): chip select asserts, SCLK pulses, and
data shifts on MOSI and MISO.

![SoC bus access](docs/waveforms/soc_bus_access.png)

Memory-mapped bus activity showing address, read/write controls, write data,
and read data. VCD files are generated under `simulation/waves/` and can be
viewed with GTKWave.
