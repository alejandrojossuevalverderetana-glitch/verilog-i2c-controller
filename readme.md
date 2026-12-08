# Verilog I²C Controller

A serial communication system implemented in Verilog HDL, featuring an I²C transaction generator (master) and an addressable receiver (slave).

The design supports two-byte read and write transactions, including START and STOP conditions, address matching, and ACK/NACK handshaking.

## Architecture

The system is composed of two main modules and a simulation environment:

| Module | Description |
|---|---|
| `generador.v` | I²C master: generates transactions, controls SCL and SDA, and captures received data |
| `receptor.v` | I²C slave: detects bus conditions, checks the address, receives data, and transmits stored data |
| `probador.v` | Applies reset and transaction stimuli |
| `testbench.v` | Connects the modules, generates the system clock, and records simulation waveforms |

The generator and receiver communicate through the modeled bus signals:

- `scl`: serial clock.
- `sda_out`: data driven by the generator.
- `sda_oe`: selects which side controls SDA.
- `sda_in`: data driven by the receiver.

The testbench feeds the receiver's stored `wr_data` back into its `rd_data` input, allowing a subsequent read transaction to return the previously written value.

## Supported functionality

- 7-bit device addressing.
- Master-controlled read and write transactions.
- Two-byte data transfers (16 bits).
- MSB-first serial transmission.
- START and STOP condition generation and detection.
- Address acknowledgment.
- ACK after received bytes.
- NACK to terminate a read transaction.
- Address mismatch handling.
- Reset during an active transaction.

### Transaction timing

The generator divides the input clock into four cycles per serial bit. SCL is derived from the clock counter, while SDA is prepared during the low phase of SCL and sampled during the high phase.

The receiver detects SCL edges and START/STOP conditions to coordinate data reception and transmission.

## Finite state machines

Both modules use three main one-hot encoded states, with an additional phase variable controlling the individual steps of each transaction.

### Generator

- `INICIO`: idle state; waits for a transaction request.
- `LEER`: receives two bytes from the slave.
- `ESCRIBIR`: transmits the address and two data bytes.

### Receiver

- `ESPERA`: waits for START and receives the address.
- `LEER`: transmits the stored 16-bit data word.
- `ESCRIBIR`: receives and stores two data bytes.

The phase logic handles address transmission, data transfer, ACK/NACK responses, and transaction termination.

## Verification

The testbench exercises the master and slave together using a 10 ns system clock.

The test sequence covers:

| Test | Description |
|---|---|
| R0 | Initial reset |
| E1 / L1 | Write and read `0xA55A` at address 82 |
| E2 / L2 | Write and read `0x3CC3` at address 82 |
| E3 / L3 | Access an unrelated address (83) |
| R1 / R2 | Reset during a write transaction and recovery to idle |
| E4 / L4 | Write and read `0x5AA5` after recovery |

The RTL simulation generates `resultados.vcd`. The synthesized-netlist simulation generates `resultados_sint.vcd`.

Both waveform sets can be inspected with GTKWave.

## Synthesis

The project includes a Yosys synthesis script (`i2c.ys`) that synthesizes the generator and receiver independently using the provided CMOS cell library (`cmos_cells.lib`).

The documented synthesis results are:

| Module | DFF | NOT | NAND | NOR | Area |
|---|---:|---:|---:|---:|---:|
| Generator | 38 | 78 | 237 | 155 | 2486 |
| Receiver | 47 | 81 | 207 | 185 | 2657 |

The generated netlists are `generador_synth.v` and `receptor_synth.v`.

The project also includes a second simulation flow that runs the testbench against the synthesized netlists, allowing the RTL and gate-level behavior to be compared.

These figures correspond to mapping against the project's educational CMOS cell library; they are not physical-design or silicon measurements.

## Limitations

The current implementation focuses on a controlled two-module communication setup. Its documented limitations include:

- Transactions are limited to exactly two data bytes.
- The generator does not expose a busy or transaction-complete signal.
- Address, operation type, and write data must remain stable during a transaction.
- SDA is modeled with active drive control rather than a physical open-drain interface with pull-up resistors.
- The receiver uses the shared system clock and does not include synchronizers for an independently clocked external bus.

These constraints define the scope of the current implementation and provide directions for future improvements.

## Running the project

### Requirements

- Icarus Verilog
- Yosys
- GTKWave
- GNU Make

Run the complete flow from the repository root:

```bash
make tarea
```

This target performs:

1. Synthesis of the generator and receiver with Yosys.
2. RTL compilation and simulation.
3. Compilation and simulation of the synthesized netlists.
4. Generation of RTL and synthesized VCD waveform files.
5. Opening both waveform files in GTKWave.

To remove generated simulation and synthesis files:

```bash
make clean
```

## Repository structure

```text
.
├── generador.v
├── receptor.v
├── probador.v
├── testbench.v
├── i2c.ys
├── cmos_cells.lib
├── cmos_cells.v
├── makefile
├── waveforms.gtkw
├── docs/
│   └── i2c-controller-report.pdf
└── README.md
```

## Tools and references

- Verilog HDL
- Icarus Verilog
- GTKWave
- Yosys
- CMOS standard-cell library
- NXP UM10204 I²C-bus specification, Revision 7.0

## Documentation

The design report includes the system architecture, FSM diagrams, transaction phases, timing conventions, verification plan, RTL waveforms, synthesis results, and implementation limitations.

See [`docs/i2c-controller-report.pdf`](docs/i2c-controller-report.pdf).

---

Academic project developed as part of **IE-0523 – Digital Circuits**, University of Costa Rica, 2026.