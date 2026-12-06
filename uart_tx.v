module uart_tx(
    input        clk,
    input        rst,

    input        tx_start,      // one-tick pulse: "send tx_data now"
    input  [7:0] tx_data,       // the byte to send

    output reg   tx,            // the wire: idle high, start bit 0, 8 data bits, stop bit 1
    output reg   tx_busy        // 1 while a frame is going out
);

    // =========================================================
    // PARAMETERS AND STATES
    //
    // BIT_TICKS: how many clock ticks one bit lasts. A real UART at 115200
    //   bits/s on a 100 MHz clock would use about 868. We use a small number
    //   so simulations are short. It is a fixed setting, not an input.
    // =========================================================

    parameter BIT_TICKS = 4;

    parameter IDLE  = 2'd0,
              START = 2'd1,
              DATA  = 2'd2,
              STOP  = 2'd3;


    // =========================================================
    // REGISTERS
    // =========================================================

    reg [1:0]  state, next_state;
    reg [15:0] bit_timer;     // counts clock ticks within the current bit
    reg [2:0]  bit_counter;   // which of the 8 data bits is being sent (0 to 7)
    reg [7:0]  data_reg;      // a private copy of tx_data, taken when sending starts


    // =========================================================
    // STATE REGISTER
    // =========================================================

    always @(posedge clk or posedge rst) begin
        if (rst)
            state <= IDLE;
        else
            state <= next_state;
    end


    // =========================================================
    // DATA CAPTURE
    //
    // WHAT: copies tx_data into data_reg on the tick sending begins.
    // WHY: tx_data is an input and could change while the frame is going
    //      out. Sending bits from this private copy means the frame always
    //      carries the byte that was present when tx_start arrived.
    // =========================================================

    always @(posedge clk or posedge rst) begin
        if (rst)
            data_reg <= 0;
        else if (state == IDLE && tx_start)
            data_reg <= tx_data;
    end


    // =========================================================
    // BIT TIMER
    //
    // WHAT: counts ticks within the current bit, and restarts at 0.
    // WHY "||": it must restart when EITHER the state is changing (so each
    //      new state gets a full first bit-time) OR one bit-time has just
    //      finished (a lap). With "&&" it would never restart between the
    //      8 data bits, because DATA stays in the same state for all of them.
    // =========================================================

    always @(posedge clk or posedge rst) begin
        if (rst)
            bit_timer <= 0;
        else if (state != next_state || bit_timer == BIT_TICKS - 1)
            bit_timer <= 0;
        else
            bit_timer <= bit_timer + 1;
    end


    // =========================================================
    // BIT COUNTER
    //
    // WHAT: says which data bit we are on, 0 (rightmost) to 7 (leftmost).
    // THREE CASES:
    //   not in DATA            -> clear to 0, ready for the next frame
    //   in DATA, a lap ended   -> go to the next bit
    //   in DATA, any other tick-> no assignment, so it holds
    // WHY THE EXPLICIT CLEAR: without it the counter would only return to 0
    //      because a 3-bit counter happens to wrap from 7 to 0. Clearing it
    //      outside DATA does not depend on that coincidence.
    // =========================================================

    always @(posedge clk or posedge rst) begin
        if (rst)
            bit_counter <= 0;
        else if (state != DATA)
            bit_counter <= 0;
        else if (bit_timer == BIT_TICKS - 1)
            bit_counter <= bit_counter + 1;
    end


    // =========================================================
    // NEXT STATE LOGIC
    //
    // IDLE  waits for tx_start (so a tx_start while busy is simply ignored).
    // START and STOP each last exactly one bit-time.
    // DATA  lasts 8 bit-times. It needs BOTH conditions to leave:
    //       bit_counter == 7 (we are on the last bit) AND the bit timer has
    //       lapped (that bit has had its full time). With only
    //       bit_counter == 7 it would leave at the START of bit 7 and cut it
    //       short, since the counter already reads 7 for the whole last bit.
    // =========================================================

    always @(*) begin

        next_state = state;

        case (state)

            IDLE: begin
                if (tx_start == 1)
                    next_state = START;
            end

            START: begin
                if (bit_timer == BIT_TICKS - 1)
                    next_state = DATA;
            end

            DATA: begin
                if (bit_timer == BIT_TICKS - 1 && bit_counter == 7)
                    next_state = STOP;
            end

            STOP: begin
                if (bit_timer == BIT_TICKS - 1)
                    next_state = IDLE;
            end

            default: next_state = IDLE;

        endcase

    end


    // =========================================================
    // OUTPUT LOGIC
    //
    // tx idles at 1. The start bit is 0, the opposite of idle, so the
    // receiver can see the drop and know a frame is beginning. The stop bit
    // is 1 and puts the line back to idle, so the next start bit is a
    // visible drop again. In DATA, tx is the bit the counter points at.
    // =========================================================

    always @(*) begin

        tx      = 1;
        tx_busy = 1;

        case (state)
            IDLE:  begin tx = 1;                    tx_busy = 0; end
            START: begin tx = 0;                                 end
            DATA:  begin tx = data_reg[bit_counter];             end
            STOP:  begin tx = 1;                                 end
        endcase

    end

endmodule
