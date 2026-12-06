`timescale 1ns/1ps

// Loopback testbench: the transmitter's tx wire feeds the receiver's rx wire.
// It also drives rx by hand to test a glitch and a bad stop bit.

module uart_loopback_tb;

    parameter BIT_TICKS = 4;

    reg        clk, rst, tx_start, use_manual, rx_manual;
    reg  [7:0] tx_data;
    wire       tx, tx_busy;
    wire [7:0] rx_data;
    wire       rx_valid;

    // the receiver listens to the transmitter, or to a hand-driven wire
    wire rx_line = use_manual ? rx_manual : tx;

    uart_tx #(.BIT_TICKS(BIT_TICKS)) U_TX (
        .clk(clk), .rst(rst), .tx_start(tx_start), .tx_data(tx_data), .tx(tx), .tx_busy(tx_busy)
    );

    uart_rx #(.BIT_TICKS(BIT_TICKS)) U_RX (
        .clk(clk), .rst(rst), .rx(rx_line), .rx_data(rx_data), .rx_valid(rx_valid)
    );

    initial begin clk = 0; forever #1 clk = ~clk; end

    integer fails, valid_count, long_pulses;
    reg [7:0] last_data;
    reg       valid_prev;

    always @(posedge clk) begin
        valid_prev <= rx_valid;
        if (rx_valid) begin
            valid_count = valid_count + 1;
            last_data   = rx_data;
        end
        if (rx_valid && valid_prev) long_pulses = long_pulses + 1;
    end

    // send one byte through the transmitter and check what the receiver got
    task send_and_check(input [7:0] value);
        integer before;
        begin
            before = valid_count;
            @(negedge clk); tx_data = value; tx_start = 1;
            @(negedge clk); tx_start = 0;
            repeat (BIT_TICKS * 14) @(negedge clk);       // a whole frame plus margin
            if (valid_count !== before + 1 || last_data !== value) begin
                $display("FAIL: sent %h, valid pulses +%0d, got %h", value, valid_count - before, last_data);
                fails = fails + 1;
            end
            else
                $display("PASS: sent %h, received %h", value, last_data);
        end
    endtask

    // drive a frame onto rx by hand (to test things the transmitter never does)
    task manual_frame(input [7:0] value, input stop_bit);
        integer b;
        begin
            use_manual = 1;
            rx_manual = 1; repeat (BIT_TICKS) @(negedge clk);
            rx_manual = 0; repeat (BIT_TICKS) @(negedge clk);          // start bit
            for (b = 0; b < 8; b = b + 1) begin
                rx_manual = value[b]; repeat (BIT_TICKS) @(negedge clk);
            end
            rx_manual = stop_bit; repeat (BIT_TICKS) @(negedge clk);   // stop bit
            rx_manual = 1; repeat (BIT_TICKS * 4) @(negedge clk);
            use_manual = 0;
        end
    endtask

    integer before;

    initial begin
        fails = 0; valid_count = 0; long_pulses = 0; valid_prev = 0; last_data = 0;
        rst = 1; tx_start = 0; tx_data = 0; use_manual = 0; rx_manual = 1;
        #3; rst = 0;
        repeat (4) @(negedge clk);

        // 1. loopback: bytes through both modules
        send_and_check(8'h55);
        send_and_check(8'h41);
        send_and_check(8'h00);
        send_and_check(8'hFF);
        send_and_check(8'hA6);

        // 2. the valid pulse is exactly one tick long
        if (long_pulses !== 0) begin $display("FAIL: rx_valid lasted more than one tick"); fails = fails + 1; end
        else $display("PASS: rx_valid was a one-tick pulse every time");

        // 3. a one-tick glitch on an idle line must not start a frame
        before = valid_count;
        use_manual = 1; rx_manual = 1; repeat (4) @(negedge clk);
        rx_manual = 0; @(negedge clk); rx_manual = 1;               // 1-tick dip
        repeat (BIT_TICKS * 14) @(negedge clk);
        use_manual = 0;
        if (valid_count !== before) begin $display("FAIL: a glitch produced a byte"); fails = fails + 1; end
        else $display("PASS: a 1-tick glitch was ignored");

        // 4. a frame whose stop bit is 0 is a bad frame: no valid pulse
        before = valid_count;
        manual_frame(8'h5A, 1'b0);
        if (valid_count !== before) begin $display("FAIL: a bad stop bit was accepted"); fails = fails + 1; end
        else $display("PASS: a frame with a bad stop bit was rejected");

        // 5. the receiver still works after the bad frame
        manual_frame(8'h3C, 1'b1);
        if (last_data !== 8'h3C) begin $display("FAIL: after a bad frame got %h, expected 3C", last_data); fails = fails + 1; end
        else $display("PASS: a good frame after the bad one was received (3C)");

        if (fails == 0) $display("ALL TESTS PASSED");
        else            $display("%0d TEST(S) FAILED", fails);
        $finish;
    end

endmodule
