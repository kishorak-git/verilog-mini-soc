# Mini SoC Architecture

## Scope

This is a behavioral, simulation-based 32-bit Mini SoC. The design has an external shared bus and memory-mapped peripherals. It does not include a CPU or make physical hardware claims.

## Top-level architecture

```mermaid
flowchart TB
    EXT[External bus interface<br/>addr, we, wdata]
    DEC[Address decoder<br/>addr 15:12]

    EXT --> DEC
    DEC -->|0x0xxx| RAM[RAM<br/>1024 x 32-bit]
    DEC -->|0x1xxx| GPIO[GPIO<br/>output/input]
    DEC -->|0x2xxx| TIMER[Timer<br/>control/counter/period]
    DEC -->|0x3xxx| UART[UART bus wrapper<br/>data/status/divider]
    DEC -->|0x4xxx| SPI[SPI bus wrapper<br/>data/status/control/divider]
    DEC -->|0x5xxx| IRQ[Interrupt controller<br/>pending/enable/priority]

    RAM --> RDATA[Shared rdata mux]
    GPIO --> RDATA
    TIMER --> RDATA
    UART --> RDATA
    SPI --> RDATA

    UART --> TX[UART TX output]
    RX[UART RX input] --> UART
    SPI --> SERIAL[SCLK / CS / MOSI]
    MISO[SPI MISO input] --> SPI
    GPIO --> IRQ
    TIMER --> IRQ
    UART --> IRQ
    SPI --> IRQ
    IRQ --> CPUIRQ[irq / irq_id outputs]
```

The top-level module `mini_soc` instantiates one RAM module and one instance of each peripheral. Every read-data output is zero outside its selected region. The top-level multiplexes the selected peripheral response onto `rdata`.

## External shared bus

- `addr[15:12]` selects the addressed region.
- `addr[11:0]` is passed to the selected module as a register offset.
- `we` enables a synchronous write.
- `re` enables an explicit synchronous read.
- `wdata[31:0]` carries write data.
- The internal byte-enabled backend uses `be[3:0]` to select write-data byte lanes; reads ignore `be`.
- `rdata[31:0]` carries the selected read response.
- An unmapped address region returns zero.

The public `mini_soc` module retains its existing ports and ties all four byte
enables high, preserving full-word external bus behavior. `mini_soc_cpu` will
use the shared `mini_soc_bus` backend directly with byte strobes.

## Address decoder

The decoder uses address bits `[15:12]`:

| Region | Decode value |
|---|---|
| RAM | `4'h0` |
| GPIO | `4'h1` |
| Timer | `4'h2` |
| UART | `4'h3` |
| SPI | `4'h4` |
| Interrupt controller | `4'h5` |
| Invalid | `4'h6` through `4'hF` |

## RAM

RAM is a synchronous 1024-word memory. It accepts a write when `sel` and `we` are asserted on a rising clock edge. `offset[11:2]` addresses 32-bit words, producing a 4 KB address region. `be[0]` through `be[3]` independently enable the corresponding low-to-high data bytes; reads are combinational from the selected memory word.

## GPIO

GPIO has separate output and input registers:

| Offset | Register | Behavior |
|---|---|---|
| `0x0` | Output | Updated by bus write |
| `0x4` | Input | Captures `pin_in` each clock |

Output writes merge only strobed byte lanes. The input register is sampled on
rising clock edges. Reset clears output and input registers.

## Timer

| Offset | Register | Behavior |
|---|---|---|
| `0x0` | Control | Bit 0 enables counting |
| `0x4` | Counter | Current count |
| `0x8` | Period | Wrap period |

When enabled, the counter increments until it reaches `period - 1`, then wraps to zero. A zero period disables wrapping logic and allows normal increment behavior. Disabling the timer resets its counter to zero.

Period writes merge strobed bytes. Control bit 0 is updated only when byte
lane 0 is strobed; writes to other lanes leave it unchanged.

## UART

The UART bus wrapper contains transmit and receive datapaths, baud and parity configuration registers, and sticky status.

| Offset | Register | Behavior |
|---|---|---|
| `0x0` | DATA | Writes start TX; reads return RX data |
| `0x4` | STATUS | TX Busy, TX Done, RX Ready, framing error, parity error |
| `0x8` | Baud divider | Clocks per serial bit |
| `0xC` | CONFIG | Bits `[1:0]`: parity mode |

Status bit mapping:

- Bit 4: sticky parity error.
- Bit 3: sticky framing error.
- Bit 2: receive ready.
- Bit 1: transmit done.
- Bit 0: transmit busy.

CONFIG values `00`, `01`, and `10` select no parity, even parity, and odd parity; reserved value `11` behaves as no parity. TX and RX capture this setting at the start of each frame. Parity is transmitted after D7 and checked before the stop bit. A parity mismatch sets sticky status bit 4 while a valid-stop byte is still delivered; the sticky bit clears when STATUS is read.

DATA writes start transmission only when byte lane 0 is strobed. The baud
divider merges strobed lanes 0–1, and CONFIG updates only when lane 0 is
strobed. Full-word writes retain their existing behavior.

The external RX input passes through separate `rx_sync0` and `rx_sync1` sequential registers. UART FSM decisions use only `rx_sync1`. The receiver verifies a confirmed start condition, samples data near the center of each configured bit period, and validates the stop bit. Invalid stop bits discard the byte and set a sticky framing-error latch independently of parity errors.

```mermaid
flowchart LR
    RX[External RX] --> S0[rx_sync0]
    S0 --> S1[rx_sync1]
    S1 --> FSM[UART RX FSM]
    FSM --> DATA[Accepted data]
    FSM --> READY[RX Ready latch]
    FSM --> FRAME[Framing Error latch]
    FSM --> PARITY[Parity Error latch]
    RE[Explicit re strobe] --> STATUS[Status read clear]
    STATUS --> READY
    STATUS --> FRAME
    STATUS --> PARITY
```

Internally, `rx_ready`, `tx_done`, and the framing-error event remain completion pulses. Bus-facing latches make these statuses sticky:

- RX Ready remains set until DATA or STATUS is read, or a new receive event sets it again.
- TX Done remains set until STATUS is read or a new transmission is started.
- Framing Error remains set until STATUS is read or a new framing-error event occurs.
- Completion events have priority over simultaneous status-clear or new-start actions.

The UART interrupt event is the one-cycle OR of TX completion, RX-ready,
framing-error, and parity-error pulses. It is not derived from sticky status.

## SPI

The SPI bus wrapper contains an SPI master and software-visible control, data, divider, busy, and done status.

| Offset | Register | Behavior |
|---|---|---|
| `0x0` | DATA | Writes transmit data; reads return received data |
| `0x4` | STATUS | Transfer Done and Busy |
| `0x8` | CONTROL | Bit 0 START strobe; bit 1 CPOL; bit 2 CPHA |
| `0xC` | DIVIDER | SPI clock divider |

Status bit mapping:

- Bit 1: transfer done.
- Bit 0: busy.

Internally, SPI `done` remains a one-clock pulse. The bus wrapper latches it so it remains set until STATUS is read or a new transfer starts. A completion pulse occurring at the same time as a new start or status clear is handled by event-versus-clear priority.

The CONTROL register reads back CPOL and CPHA in bits `[2:1]`; START reads as
zero. The SPI interrupt source is driven by the one-cycle transfer-completion
pulse, not the sticky STATUS bit.

DATA writes update the transmit byte only when lane 0 is strobed. CONTROL
updates CPOL/CPHA and samples START only when lane 0 is strobed; START initiates
a transfer only when that lane is strobed and bit 0 is one. DIVIDER merges
strobed lanes 0–1.

## Interrupt controller

The controller is memory mapped in region `0x5xxx`:

| Offset | Register | Behavior |
|---|---|---|
| `0x0` | PENDING | Four sticky event bits: GPIO, Timer, UART, SPI |
| `0x4` | ENABLE | Per-source interrupt enables |
| `0x8` | CLEAR | Write-one-to-clear pending bits |
| `0xC` | GLOBAL | Bit 0 globally enables the CPU interrupt output |
| `0x10` | CAUSE | Bit 2 valid; bits `[1:0]` contain the selected source ID |

Pending bit/source IDs are GPIO `0`, Timer `1`, UART `2`, and SPI `3`.
Pending events are captured even when disabled; ENABLE and GLOBAL only mask
the CPU-facing `irq` output. Fixed priority is GPIO > Timer > UART > SPI.
An event wins over a simultaneous W1C clear.

ENABLE and GLOBAL are updated only when lane 0 is strobed. CLEAR applies its
W1C mask only when lane 0 is strobed; event-over-clear precedence is unchanged.

GPIO input changes are synchronized through two controller registers and
either rising or falling transitions create an event; no debounce is applied.
Asynchronous reset sets both synchronizer stages and the previous-value
register to constant zero rather than sampling live GPIO pins. After reset is
released, a synchronized high level therefore produces a rising-edge event
relative to that zero baseline; later falling transitions also produce events.
The timer event follows its existing enabled, nonzero-period terminal-count
condition. UART events are one-cycle TX-completion, RX-ready, framing-error,
or parity-error pulses. SPI events are one-cycle transfer-completion pulses.
The controller exposes `irq` and the selected two-bit `irq_id` at the SoC
interface; no CPU is included.

## Data flow

1. A testbench or bus master presents `addr`, `we`, `re`, `wdata`, and (on the byte-enabled backend) `be`.
2. `mini_soc` decodes `addr[15:12]` and enables exactly one peripheral.
3. The selected peripheral decodes `addr[11:0]`.
4. A write updates the target register or initiates a peripheral operation.
5. A read asserted with `sel && re` selects the appropriate register or status and returns it on `rdata`.
6. Invalid regions return zero.

UART and SPI loopback/integration behavior is evaluated by RTL testbenches and a behavioral slave model.

## Reset behavior

- GPIO: clears output and input registers.
- Timer: disables counting and clears counter and period.
- UART: sets default baud value, clears transmit state and sticky status.
- SPI: clears transmit state, divider, and status; sets CS inactive.
- Interrupt controller: clears pending, enable, and global enable; resets the GPIO synchronizer stages and edge-history register to constant zero.
- RAM: does not initialize memory contents; it is not reset explicitly.
- Top-level: propagates reset to resettable peripheral modules.

## Peripheral isolation

Each peripheral receives the full address and write-enable but only enables its internal write logic when its top-level region select is active. Its read-data output is zero when deselected.