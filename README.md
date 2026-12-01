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

The project is verified by simulation with Icarus Verilog and generic Yosys
synthesis. It has not been validated on an FPGA or other physical hardware.
Generic Yosys cell counts are not FPGA resource-utilization figures, and no
timing or hardware-performance claims are made.

## Features

- Legacy external-bus `mini_soc` and CPU-driven `mini_soc_cpu` top levels.
- A single-cycle RV32I instruction subset, separate instruction memory, and
  CPU-to-SoC adapter with upper-address and alignment fault detection.
- Shared byte-enabled bus and 4 KiB RAM, plus memory-mapped GPIO, Timer, UART,
  SPI, and interrupt controller.
- UART no-parity, even-parity, and odd-parity operation with framing/parity
  error status and interrupt events.
- SPI master support for Modes 0–3.
- Sticky GPIO, Timer, UART, and SPI interrupt events; per-source/global
  enables and fixed GPIO > Timer > UART > SPI priority.
- Five assembly demos and a local assembler; complete Windows and Linux
  regression workflows and generic Yosys synthesis.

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

The single-cycle core implements this RV32I integer instruction subset:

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

This is not a claim of full RISC-V ISA or privileged-architecture compliance.
The implemented subset is exercised by this project's own regression suite;
no official architectural-compliance result is claimed.
FENCE.I, RV32M, RV32A, compressed instructions, floating-point, and other
unsupported SYSTEM/CSR encodings are not implemented. The core has machine-mode
CSR/trap behavior only; it has no user/supervisor privilege-mode state or
transitions. Only machine external interrupts are implemented. See
[docs/architecture.md](docs/architecture.md) for the exact decoder, CSR, and
trap behavior.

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

The latest complete local run reported **17 suites, 710 checks, 0 errors**:
nine CPU/SoC suites (**305 checks**) and the eight-suite Stage 1–3 regression
(**405 checks**).

| Suite | Checks | Errors |
|---|---:|---:|
| Register file | 12 | 0 |
| ALU | 17 | 0 |
| Immediate generator | 15 | 0 |
| Instruction decoder | 58 | 0 |
| Machine CSRs | 60 | 0 |
| Instruction memory | 9 | 0 |
| RV32I core | 58 | 0 |
| CPU/SoC integration | 33 | 0 |
| Five software programs on CPU/SoC | 43 | 0 |
| GPIO | 3 | 0 |
| RAM | 4 | 0 |
| Timer | 3 | 0 |
| Interrupt Controller | 40 | 0 |
| Byte Enable | 42 | 0 |
| UART | 38 | 0 |
| SPI | 140 | 0 |
| Full Mini SoC | 135 | 0 |
| **Total** | **710** | **0** |

These are simulation results. They do not establish formal correctness,
RISC-V architectural compliance, physical FPGA functionality, timing closure,
or compatibility with a specific board. Generic Yosys cell counts must not be
interpreted as FPGA LUT/flip-flop or other device resource figures.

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

![RV32I CPU running a program](docs/waveforms/cpu_program_run.png)

RV32I core running the arithmetic demo program: the PC steps by 4 each clock, and each instruction's destination register and write-back value match the expected results (for example ADDI x1, x0, 12 writes 0xC, and ADD x3, x1, x2 writes 7).
