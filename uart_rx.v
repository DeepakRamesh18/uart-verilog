module uart_rx(
    input        clk,
    input        rst,

    input        rx,            // the single wire from the sender: idle high, start bit 0, 8 data bits, stop bit 1

    output reg [7:0] rx_data,   // the byte rebuilt from the bits that arrived
    output reg       rx_valid   // one-tick pulse: rx_data now holds a complete, good byte
);

    // =========================================================
    // PARAMETERS AND STATES
    //
    // BIT_TICKS: how many clock ticks one bit lasts. It must match the
    //   transmitter's setting (the receiver has no clock from the sender,
    //   it only knows this agreed speed).
    // HALF_TICKS: half a bit-time, used once per frame to land in the
    //   MIDDLE of the start bit.
    // =========================================================

    parameter BIT_TICKS  = 4;
    parameter HALF_TICKS = BIT_TICKS / 2;

    parameter IDLE  = 2'd0,
              START = 2'd1,
              DATA  = 2'd2,
              STOP  = 2'd3;


    // =========================================================
    // REGISTERS
    // =========================================================

    reg [1:0]  state, next_state;
    reg [15:0] bit_timer;     // counts clock ticks within the current wait
    reg [2:0]  bit_counter;   // which data bit we are on (0 = rightmost)
    reg        rx_meta, rx_sync;


    // =========================================================
    // SYNCHRONIZER (two flip-flops)
    //
    // WHAT: rx passes through two registers in a row before anything uses it.
    // WHY: rx comes from another device with its own clock, so it can change
    //      at ANY moment relative to ours, including exactly when our
    //      flip-flop samples it. That can leave a flip-flop in an in-between
    //      state (metastability). The first register may catch that
    //      in-between value, and gets a whole clock tick to settle before
    //      the second register passes it on. Everything below uses rx_sync.
    // COST: the receiver sees every change 2 ticks late. That is harmless,
    //      because every sample is delayed equally and the timer starts
    //      counting only when the delayed start bit is seen.
    // =========================================================

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            rx_meta <= 1;
            rx_sync <= 1;     // idle level
        end
        else begin
            rx_meta <= rx;
            rx_sync <= rx_meta;
        end
    end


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
    // BIT TIMER
    //
    // WHAT: counts ticks and restarts at 0.
    // THREE REASONS TO RESTART (any one is enough):
    //   1. the state is changing, so each new state counts from 0
    //   2. in START, half a bit-time is done (the first, shorter wait)
    //   3. in DATA or STOP, a full bit-time is done
    // WHY -1: counting from 0, HALF_TICKS ticks means the timer reaches
    //      HALF_TICKS - 1.
    // WHY PARENTHESES AROUND (state == DATA || state == STOP): without them
    //      the || would bind to the wrong thing.
    // =========================================================

    always @(posedge clk or posedge rst) begin
        if (rst)
            bit_timer <= 0;
        else if (state != next_state)
            bit_timer <= 0;
        else if (state == START && bit_timer == HALF_TICKS - 1)
            bit_timer <= 0;
        else if ((state == DATA || state == STOP) && bit_timer == BIT_TICKS - 1)
            bit_timer <= 0;
        else
            bit_timer <= bit_timer + 1;
    end


    // =========================================================
    // BIT COUNTER AND DATA CAPTURE
    //
    // WHAT: in DATA, each time a full bit-time passes we are in the MIDDLE
    //      of the next bit, so we read the wire and put that bit into the
    //      position the counter points to, then move the pointer on.
    // WHY HALF A BIT ONLY AT THE START: the start-bit wait takes us from the
    //      EDGE of the start bit to its middle. From one middle to the next
    //      is always one full bit-time.
    // HOLD: rx_data has no assignment on other ticks, so it HOLDS its value.
    //      That is how the finished byte stays available after the frame.
    // =========================================================

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            bit_counter <= 0;
            rx_data     <= 0;
        end
        else if (state != DATA)
            bit_counter <= 0;
        else if (bit_timer == BIT_TICKS - 1) begin
            bit_counter          <= bit_counter + 1;
            rx_data[bit_counter] <= rx_sync;
        end
    end


    // =========================================================
    // NEXT STATE LOGIC
    //
    // IDLE  waits for the line to drop.
    // START waits half a bit-time, then double-checks the line is STILL 0.
    //       If it is, it is a real start bit. If it went back to 1, it was
    //       just a glitch, so go back to waiting.
    // DATA  collects 8 bits, one per bit-time. It needs BOTH conditions to
    //       leave (last bit AND its time is up), as in the transmitter.
    // STOP  waits one more bit-time, to the middle of the stop bit.
    // =========================================================

    always @(*) begin

        next_state = state;

        case (state)

            IDLE: begin
                if (rx_sync == 0)
                    next_state = START;
            end

            START: begin
                if (bit_timer == HALF_TICKS - 1) begin
                    if (rx_sync == 0)
                        next_state = DATA;
                    else
                        next_state = IDLE;
                end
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
    // RX VALID (clocked, one-tick pulse)
    //
    // WHAT: pulses for one tick when a good byte is ready, the same idea as
    //      sample_valid in the energy meter.
    // WHEN: at the end of STOP (the middle of the stop bit), and only if
    //      the stop bit reads 1. A stop bit of 0 means a bad frame, so the
    //      byte is not announced as good data.
    // WHY THE DEFAULT 0 AT THE TOP: that is what keeps it to one tick.
    // =========================================================

    always @(posedge clk or posedge rst) begin
        if (rst)
            rx_valid <= 0;
        else begin
            rx_valid <= 0;
            if (state == STOP && bit_timer == BIT_TICKS - 1 && rx_sync == 1)
                rx_valid <= 1;
        end
    end

endmodule
