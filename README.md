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

## Why the code is written this way

Each block in the code has a comment banner with `WHAT` (what the block does) and `WHY` (the
reason it is written that way, usually a bug it avoids). The main ones, so they are easy to
remember when you open the code again:

### Transmitter (`uart_tx.v`)

- **`BIT_TICKS` is a parameter, not an input.** It is a fixed setting. A real UART at 115200
  bits/s on a 100 MHz clock would use about 868. It is 4 here so simulations are short.
- **`data_reg` is a private copy of `tx_data`.** The input could change while the frame is going
  out, so the bits are sent from the copy taken when `tx_start` arrived.
- **The bit timer restarts on `||`, not `&&`.** It must restart when the state changes OR a
  bit-time has finished. With `&&` it would never restart between the 8 data bits, because
  `DATA` stays in the same state for all of them.
- **`bit_counter` is cleared explicitly outside `DATA`.** Otherwise it would only return to 0
  because a 3-bit counter happens to wrap from 7 to 0.
- **`DATA` leaves only when `bit_counter == 7` AND the timer has lapped.** The counter already
  reads 7 for the whole last bit, so `bit_counter == 7` alone would cut bit 7 short.
- **The line idles at 1, the start bit is 0, the stop bit is 1.** The drop from 1 to 0 is how
  the receiver knows a frame is starting, and the stop bit puts the line back to idle so the
  next start bit is a visible drop again.

### Receiver (`uart_rx.v`)

- **Two flip-flops on `rx`.** The sender has its own clock, so `rx` can change at any moment,
  even exactly when we sample it (metastability). The first flop may catch a bad value and gets
  a full tick to settle before the second passes it on. The cost is a 2-tick delay, which is
  harmless because every sample is delayed equally.
- **Wait half a bit-time only once, in `START`.** That moves us from the edge of the start bit
  to its middle. From one middle to the next is always one full bit-time, so every later sample
  lands in the middle of a bit.
- **`START` re-checks that the line is still 0.** If it went back to 1, it was a glitch, so the
  receiver goes back to `IDLE`.
- **The timer has three restart reasons**: the state is changing, half a bit-time is done in
  `START`, or a full bit-time is done in `DATA` or `STOP`. The `-1` is because it counts from 0.
  The parentheses around `(state == DATA || state == STOP)` stop the `||` binding to the wrong
  part.
- **`rx_data` has no `else`.** Not assigning on other ticks makes it hold, which is how the
  finished byte stays available after the frame.
- **`rx_valid` defaults to 0 every tick.** That is what makes it a one-tick pulse. It only
  fires if the stop bit reads 1, so a bad frame is not announced as good data.

## Note

This was an individual project. I used AI tools (Claude) to help me with errors, Verilog
syntax, debugging, assembling the modules, and writing the testbenches. The design decisions
(the FSM states, the bit timer and counter, why `DATA` needs two conditions to leave, and the
half-bit wait in the receiver) were worked out by me step by step.
