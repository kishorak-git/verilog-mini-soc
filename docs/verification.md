# Verification and Test Coverage

## Verification scope

The project uses Icarus Verilog 12.0 and VVP to compile and execute standalone
peripheral, RV32I, and SoC testbenches. The regression is simulation-based RTL
verification; it is not formal verification or physical FPGA validation.

## Stage 1–3 legacy regression baseline

The existing peripheral regression runs eight suites with 405 checks and zero
errors. The expanded CPU regression invokes this unchanged test runner to
preserve the Stage 1–3 coverage.

| Suite | Checks | Errors | Main areas exercised |
|---|---:|---:|---|
| GPIO | 3 | 0 | Output register, input register, deselected output |
| RAM | 4 | 0 | Multiple word addresses and deselected output |
| Timer | 3 | 0 | Period register, counting, disabled behavior |
| Interrupt Controller | 40 | 0 | GPIO reset/edge behavior, sticky pending, masks, W1C, event-clear priority, fixed priority, register reads and CAUSE |
| Byte Enable | 42 | 0 | RAM lanes/halfwords/words, GPIO/Timer/UART/SPI/IRQ lane behavior, UART/SPI read-clear, legacy full-word compatibility |
| UART | 38 | 0 | Baud divider, loopback, external RX bytes, even/odd/no parity, parity/framing errors and their interrupt events, sticky status clearing, configuration capture |
| SPI | 140 | 0 | SPI Modes 0–3, divider interval, completion, status clearing, TX/RX, repeated transfers |
| Full Mini SoC | 135 | 0 | Bus phases, reset, peripheral integration, decoder, UART/SPI loopback, all four IRQ sources |
| **Total** | **405** | **0** | **Eight test suites** |

## RV32I assembly and automated regression

The five standalone programs and their matching images are under
`software\programs\`: arithmetic/logic, branches/loop, RAM access, GPIO/Timer,
and interrupt handling. The local assembler is `scripts\assemble_rv32i.py`;
it uses only the Python standard library and emits one eight-digit hexadecimal
instruction per line. Its supported assembly syntax is the subset used by
these programs, not a general GNU assembler replacement.

The default verification command checks every `.s`/`.hex` pair without
rewriting any image. `--regenerate` verifies every existing image against its
source before rewriting canonical output; `--update` is the explicit opt-in
when intentionally changing a program image.

The integrated CPU regression runs six module-level RV32I tests, the core
test, the CPU/SoC integration test, the five-program end-to-end test, and all
eight Stage 1–3 suites. Assembly image consistency verification runs before
simulation. The runner validates each suite's success marker, expected check
count, error count, and exit status; it also enforces the overall suite/check
totals. It stops with a nonzero exit code on build, test, or reported-error
failures and writes logs and a summary under `simulation\rv32i_regression\`.

Latest Windows run: **17 suites, 710 checks, 0 errors**. The assembler
verified five matching images containing 145 instruction words. Nine CPU/SoC
suites account for 305 checks; the eight Stage 1–3 suites account for 405.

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

These are project-authored tests of the implemented RV32I subset. They are not
official RISC-V architectural-compliance results, and no compliance claim is
made.

### Windows PowerShell commands

Run from the repository root:

```powershell
python.exe .\scripts\assemble_rv32i.py --check
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\run_cpu_regression.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\compile_soc.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\synth.ps1
```

The comprehensive regression uses Icarus Verilog in Verilog-2005 mode for the
RV32I and CPU/SoC suites. For example, compile and run the standalone core test
directly with Icarus:

```powershell
iverilog.exe -g2005 -Wall -s rv32i_core_tb -o .\simulation\rv32i_core_tb.vvp `
  .\rtl\rv32i_regfile.v .\rtl\rv32i_alu.v .\rtl\rv32i_imm_gen.v `
  .\rtl\rv32i_decoder.v .\rtl\rv32i_csr.v .\rtl\rv32i_imem.v `
  .\rtl\rv32i_core.v .\testbench\rv32i_core_tb.v
vvp.exe .\simulation\rv32i_core_tb.vvp
```

The standalone compile command checks the preserved legacy `mini_soc` top.
The synthesis flow checks both `mini_soc` and `mini_soc_cpu` hierarchies and
writes statistics/JSON under `simulation\synthesis\`.

Latest build checks: standalone legacy SoC compile passed; the Yosys 0.71
flow completed successfully for both SoC tops. It generated
`mini_soc_stats.txt` and `mini_soc_cpu_stats.txt`, along with the corresponding
flattened JSON netlists.

## Selected coverage details

### GPIO
- Write and read the output register.
- Sample and read the input register.
- Verify deselected output behavior.

### RAM
- Read/write multiple locations, including first and last words in the mapped region.
- Verify deselected output behavior.
- Verify all four byte lanes, halfword writes, and full-word writes.

### Byte-enabled SoC backend
- Verify GPIO output and Timer period lane merging.
- Verify Timer control, UART DATA/baud/CONFIG, SPI DATA/CONTROL/DIVIDER, and IRQ ENABLE/GLOBAL/CLEAR lane qualification.
- Verify UART DATA/STATUS and SPI STATUS read-clear behavior remains unchanged.
- Verify legacy `mini_soc` full-word RAM and GPIO accesses through the compatibility wrapper.

### Timer
- Program the period.
- Verify counter operation while enabled.
- Verify disabled behavior.

### Interrupt controller
- Verify reset defaults, all four event sources, and event retention while disabled.
- Verify per-source and global masking, fixed priority, and CAUSE reporting.
- Verify W1C behavior, new-event-wins precedence, back-to-back events, and IRQ deassertion.
- Verify CLEAR/invalid/deselected reads and enable changes while events remain pending.
- Verify constant-valued synchronizer reset and GPIO transitions immediately after reset.
- Integrated checks exercise GPIO rising/falling transitions, timer terminal count, UART events, and SPI completion.

### UART
- Program the baud divider.
- Exercise loopback receive and ASCII data.
- Verify receive-ready set and clear behavior, including consecutive status reads.
- Exercise external receive values `00`, `FF`, `55`, `AA`, and `41`, plus a deterministic random byte.
- Verify framing-error detection and clearing.
- Verify framing- and parity-error pulses assert the UART interrupt event.
- Verify a short input glitch does not create a receive event.
- Verify a start request while busy preserves the current byte.
- Verify even and odd parity on loopback and external frames, including a rejected parity bit with successful byte delivery.
- Verify parity-error independence, status clearing, post-error recovery, reserved mode behavior, and configuration capture between frames.

### SPI
- Program the divider and complete transfers.
- Verify transfer-done status and clearing behavior.
- Verify master-received and slave-received data values.

### Full Mini SoC
- Exercise RAM, GPIO, timer, UART, and SPI through the integrated top-level.
- Verify an invalid address returns zero.

## Reproducing the legacy regression

### Windows

Install Icarus Verilog with both `iverilog.exe` and `vvp.exe` available on PATH,
then run:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\run_all_tests.ps1
```

The Stage 1–3 consolidated report is written to `simulation\results.txt`. For
the complete CPU and legacy regression, use
`scripts\run_cpu_regression.ps1`; its summary is
`simulation\rv32i_regression\summary.txt`.

The standalone top-level compile and synthesis flow can also be run with:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\compile_soc.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\synth.ps1
```

The Yosys hierarchy checks include the shared backend and interrupt controller
for the legacy top, plus the RV32I core, instruction memory, adapter, shared
backend, and peripherals for the CPU top.

### Linux

With Icarus Verilog, Python 3, and Yosys installed:

```bash
bash scripts/run_cpu_regression.sh
yosys -s scripts/synth.ys
```

The complete Linux regression verifies the software images, runs all RV32I
unit/core/SoC tests, and invokes the legacy Stage 1–3 runner. It writes the
summary and CPU suite logs under `simulation/rv32i_regression/`. The legacy-only
runner remains available:

```bash
bash scripts/run_all.sh
```

## Continuous integration

The repository contains two GitHub Actions workflows. Both enforce 17 suites,
710 checks, and zero errors, and synthesize the `mini_soc` and `mini_soc_cpu`
hierarchies with Yosys:

- [Windows Icarus Verilog regression](../.github/workflows/verilog-regression.yml)
- [Linux simulation and synthesis](../.github/workflows/ci.yml)

Windows downloads the pinned Windows OSS CAD Suite archive and verifies its
SHA-256 before use. Linux installs Icarus Verilog and Yosys from Ubuntu
packages. Both workflows print/verify the Yosys version and upload simulation
and synthesis artifacts separately.

The recorded successful runs supplied for the legacy verification milestone:

- [Windows workflow run](https://github.com/kishorak-git/verilog-mini-soc/actions/runs/44997589419)
- [Linux workflow run](https://github.com/kishorak-git/verilog-mini-soc/actions/runs/44997589437)

A passing CI run demonstrates that the workflow completed successfully for that commit. The badges in the README display the latest status on the default branch.

## Evidence and limitations

- The 405-check legacy result is from the local Windows PowerShell regression run; the legacy runner writes its report to `simulation/results.txt`.
- The 710-check combined result is from `scripts/run_cpu_regression.ps1`; its current suite logs and summary are under `simulation/rv32i_regression/`.
- The core implements a single-cycle RV32I subset and machine-mode CSR/trap behavior only; it has no user/supervisor privilege-mode state. See [the architecture document](architecture.md) for the exact decoded instruction and CSR lists.
- Icarus reports a non-fatal `$readmemh` warning when a short program image initializes fewer than the 1024 instruction-memory words; the unused words were initialized to NOP before loading.
- CI workflow status links above are historical run records and are not evidence for the current RV32I or CPU/SoC changes.
- These tests do not establish formal correctness, complete protocol compliance, FPGA timing closure, or successful operation on physical hardware.
