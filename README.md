# UART Transmitter and Receiver (Verilog)

A UART transmitter and receiver built in Verilog HDL, with a loopback testbench that connects
the transmitter's output to the receiver's input and checks that every byte comes back
unchanged. This is a work in progress: a FIFO between the two is planned next.

## The frame

The line idles at 1. A frame is one start bit (0), eight data bits (lowest bit first), and
one stop bit (1), each lasting `BIT_TICKS` clock ticks (8 data bits, no parity, 1 stop bit).

## Features

### Transmitter (`uart_tx.v`)
- FSM with `IDLE`, `START`, `DATA`, and `STOP` states
- A bit timer that counts ticks per bit, and a bit counter that picks which data bit to send
- Copies `tx_data` into a register when sending starts, so changing the input mid-frame
  cannot corrupt the byte being sent
- Ignores `tx_start` while a frame is in progress, and reports `tx_busy`

### Receiver (`uart_rx.v`)
- Two-flip-flop synchronizer on the `rx` input, because the wire comes from another device
  with its own clock
- Waits half a bit-time after the start bit's edge to land in the middle of the bit, then
  samples once per bit-time, and double-checks that the start bit is still low (so a short
  glitch is ignored)
- Rebuilds the byte bit by bit, and pulses `rx_valid` for one tick only if the stop bit is 1
  (a frame with a bad stop bit is rejected)

## Files

- `uart_tx.v` - the transmitter
- `uart_tx_tb.v` - a self-checking testbench for the transmitter (it acts as a receiver and
  checks start bit, data bits, and stop bit)
- `uart_rx.v` - the receiver
- `uart_loopback_tb.v` - connects the transmitter to the receiver and checks full bytes, the
  one-tick valid pulse, glitch rejection, and bad-stop-bit rejection

## Simulation

Requires [Icarus Verilog](https://github.com/steveicarus/iverilog).

```bash
# transmitter on its own
iverilog -o sim_tx uart_tx.v uart_tx_tb.v
vvp sim_tx

# transmitter into receiver
iverilog -o sim_loop uart_tx.v uart_rx.v uart_loopback_tb.v
vvp sim_loop
```

Each prints a PASS or FAIL line per check and `ALL TESTS PASSED` at the end.

## What was verified

- Bytes `0x55`, `0x41`, `0x00`, `0xFF`, and `0xA6` are sent and received back correctly
- The idle line is 1, and `tx_data` changing mid-frame does not change the frame
- A `tx_start` pulse during a frame is ignored
- `rx_valid` is a one-tick pulse
- A one-tick glitch on an idle line does not start a frame
- A frame with a bad stop bit is rejected, and a good frame after it still works

## Known limitations

- Fixed 8 data bits, no parity, and one stop bit
- The bit rate is a clock-tick count (`BIT_TICKS`), set to a small value for simulation
- The receiver does not detect a framing error beyond rejecting the byte, and has no break
  detection
- No FIFO yet: a byte must be taken when `rx_valid` pulses

## Note

This was an individual project. I used AI tools (Claude) to help me with errors, Verilog
syntax, debugging, assembling the modules, and writing the testbenches. The design decisions
(the FSM states, the bit timer and counter, why `DATA` needs two conditions to leave, and the
half-bit wait in the receiver) were worked out by me step by step.
