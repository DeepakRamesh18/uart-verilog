`timescale 1ns/1ps

// Self-checking testbench for uart_tx.
// It acts like a receiver: it waits for the start bit, samples each bit in the
// middle of its bit-time, rebuilds the byte, and checks it against what was sent.

module uart_tx_tb;

    parameter BIT_TICKS = 4;

    reg        clk, rst, tx_start;
    reg  [7:0] tx_data;
    wire       tx, tx_busy;

    uart_tx #(.BIT_TICKS(BIT_TICKS)) DUT (
        .clk(clk), .rst(rst), .tx_start(tx_start), .tx_data(tx_data),
        .tx(tx), .tx_busy(tx_busy)
    );

    initial begin clk = 0; forever #1 clk = ~clk; end

    integer fails, frames_started;
    reg busy_prev;

    // count frames by counting rising edges of tx_busy: one per frame.
    // (Counting falling edges on tx would be wrong, since the data bits of a
    // byte can themselves go from 1 to 0.)
    always @(posedge clk) begin
        busy_prev <= tx_busy;
        if (!busy_prev && tx_busy) frames_started = frames_started + 1;
    end

    // the "receiver": wait for the start bit, sample the middle of each bit
    reg [7:0] got;
    reg       start_ok, stop_ok;
    integer   k;

    task receive;
        begin
            wait (tx == 0);                              // the start bit begins
            @(negedge clk); @(negedge clk);              // move into the middle of the start bit
            start_ok = (tx == 0);
            for (k = 0; k < 8; k = k + 1) begin
                repeat (BIT_TICKS) @(negedge clk);       // one bit-time later: middle of data bit k
                got[k] = tx;
            end
            repeat (BIT_TICKS) @(negedge clk);           // middle of the stop bit
            stop_ok = (tx == 1);
        end
    endtask

    // send one byte and check it
    task send_and_check(input [7:0] value);
        begin
            @(negedge clk); tx_data = value; tx_start = 1;
            @(negedge clk); tx_start = 0;
            receive;
            if (got !== value || !start_ok || !stop_ok) begin
                $display("FAIL: sent %h, got %h (start_ok=%b stop_ok=%b)", value, got, start_ok, stop_ok);
                fails = fails + 1;
            end
            else
                $display("PASS: sent %h, got %h", value, got);
            repeat (BIT_TICKS * 2) @(negedge clk);       // let it return to idle
        end
    endtask

    initial begin
        fails = 0; frames_started = 0; busy_prev = 0;
        rst = 1; tx_start = 0; tx_data = 0;
        #3; rst = 0;
        repeat (3) @(negedge clk);

        if (tx !== 1 || tx_busy !== 0) begin $display("FAIL: idle line should be tx=1, tx_busy=0"); fails = fails + 1; end
        else $display("PASS: idle line is 1, not busy");

        send_and_check(8'h55);
        send_and_check(8'h41);
        send_and_check(8'h00);
        send_and_check(8'hFF);

        // tx_data changes in the middle of a frame: the frame must still carry the original byte
        @(negedge clk); tx_data = 8'hA6; tx_start = 1;
        @(negedge clk); tx_start = 0; tx_data = 8'h00;   // changed right after start
        receive;
        if (got !== 8'hA6) begin $display("FAIL: data changed mid-frame, got %h expected A6", got); fails = fails + 1; end
        else $display("PASS: tx_data changed mid-frame, still sent A6");
        repeat (BIT_TICKS * 2) @(negedge clk);

        // tx_start pulsed while busy must be ignored (no second frame)
        frames_started = 0;
        @(negedge clk); tx_data = 8'h3C; tx_start = 1;
        @(negedge clk); tx_start = 0;
        repeat (BIT_TICKS * 3) @(negedge clk);
        tx_data = 8'hFF; tx_start = 1;                    // pulse while the frame is in progress
        @(negedge clk); tx_start = 0;
        repeat (BIT_TICKS * 14) @(negedge clk);
        if (frames_started !== 1) begin $display("FAIL: expected 1 frame, saw %0d", frames_started); fails = fails + 1; end
        else $display("PASS: tx_start while busy was ignored (1 frame)");

        if (fails == 0) $display("ALL TESTS PASSED");
        else            $display("%0d TEST(S) FAILED", fails);
        $finish;
    end

endmodule
