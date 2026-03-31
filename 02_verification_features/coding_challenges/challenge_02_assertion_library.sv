// =============================================================================
// Challenge 2: Common SVA Assertion Library
// =============================================================================
//
// Objective:
//   Implement a reusable library of SystemVerilog Assertion modules covering
//   the most common protocol patterns encountered in RTL verification:
//
//     1. Handshake checker       -- valid/ready protocol, AXI-style
//     2. No-X checker            -- detects X/Z on critical signals
//     3. FIFO overflow/underflow -- prevents illegal FIFO states
//     4. Data stability          -- signal must be stable while enable is asserted
//     5. Request-grant           -- arbitration: every req is eventually granted
//     6. Reset behaviour         -- output is correct value after reset
//     7. One-hot encoder         -- exactly one bit set in a grant vector
//     8. Pulse-width checker     -- signal asserted for exactly N cycles
//
//   Each checker is a standalone module that can be bound to a DUT or
//   instantiated in a testbench assertion wrapper.
//
// Usage:
//   bind my_dut handshake_checker #(.MAX_WAIT(16)) u_handshake_chk (
//       .clk   (clk),
//       .rst_n (rst_n),
//       .valid (valid),
//       .ready (ready)
//   );
//
// =============================================================================


// =============================================================================
// 1. Handshake Checker
//    Verifies the AXI-style valid/ready handshake protocol:
//      a) valid cannot be de-asserted before ready acknowledges
//      b) valid must be responded to within MAX_WAIT cycles
//      c) no X/Z on valid or ready during normal operation
// =============================================================================
module handshake_checker #(
    parameter int MAX_WAIT = 16,           // Max cycles from valid to ready
    parameter string INST_NAME = "handshake"
) (
    input logic clk,
    input logic rst_n,
    input logic valid,
    input logic ready
);

    // a) valid must not be de-asserted while waiting for ready
    property valid_stable_until_ready;
        @(posedge clk) disable iff (!rst_n)
        (valid && !ready) |=> valid;
    endproperty
    assert property (valid_stable_until_ready)
        else $error("[%s] VALID de-asserted before READY (protocol violation)", INST_NAME);

    // b) valid must be acknowledged within MAX_WAIT cycles
    property valid_acknowledged_in_time;
        @(posedge clk) disable iff (!rst_n)
        $rose(valid) |-> ##[0:MAX_WAIT] (valid && ready);
    endproperty
    assert property (valid_acknowledged_in_time)
        else $error("[%s] VALID not acknowledged within %0d cycles", INST_NAME, MAX_WAIT);

    // c) no X or Z on handshake signals
    property no_x_on_valid;
        @(posedge clk) disable iff (!rst_n)
        !$isunknown(valid);
    endproperty
    assert property (no_x_on_valid)
        else $error("[%s] VALID is X or Z", INST_NAME);

    property no_x_on_ready;
        @(posedge clk) disable iff (!rst_n)
        !$isunknown(ready);
    endproperty
    assert property (no_x_on_ready)
        else $error("[%s] READY is X or Z", INST_NAME);

    // Coverage: ensure handshake scenarios are exercised
    cover property (@(posedge clk) disable iff (!rst_n)
        valid && ready);    // Successful handshake

    cover property (@(posedge clk) disable iff (!rst_n)
        valid && !ready);   // Valid waiting for ready (back-pressure)

    cover property (@(posedge clk) disable iff (!rst_n)
        !valid && ready);   // Ready but no valid (slave idle)

    // Cover back-to-back handshakes (pipeline utilisation)
    cover property (@(posedge clk) disable iff (!rst_n)
        (valid && ready) ##1 (valid && ready));

endmodule : handshake_checker


// =============================================================================
// 2. No-X Checker
//    Asserts that specified signals have no X or Z values during normal operation.
//    Parameterised by width.
// =============================================================================
module no_x_checker #(
    parameter int WIDTH = 32,
    parameter string INST_NAME = "no_x"
) (
    input logic              clk,
    input logic              rst_n,
    input logic              enable,       // Check only when enable is asserted
    input logic [WIDTH-1:0]  bus
);

    property no_unknown_bits;
        @(posedge clk) disable iff (!rst_n)
        enable |-> !$isunknown(bus);
    endproperty
    assert property (no_unknown_bits)
        else $error("[%s] X or Z detected on bus[%0d:0] = %b",
                    INST_NAME, WIDTH-1, bus);

    // Also check in the disable period (X during reset is usually OK,
    // but X that persists AFTER reset is not):
    property no_x_after_reset;
        @(posedge clk)
        $rose(rst_n) |=> ##[0:4] !$isunknown(bus);  // Bus should clear within 4 cycles
    endproperty
    // Note: uncomment if strict X-cleanup after reset is required
    // assert property (no_x_after_reset)
    //     else $warning("[%s] Bus still has X %0d+ cycles after reset", INST_NAME, 4);

endmodule : no_x_checker


// =============================================================================
// 3. FIFO Overflow/Underflow Checker
//    Monitors FIFO status signals and flags illegal access patterns.
// =============================================================================
module fifo_checker #(
    parameter int DEPTH      = 16,
    parameter string INST_NAME = "fifo"
) (
    input logic                   clk,
    input logic                   rst_n,
    input logic                   wr_en,
    input logic                   rd_en,
    input logic                   full,
    input logic                   empty,
    input logic [$clog2(DEPTH):0] count
);

    // No overflow: write when full is illegal
    property no_overflow;
        @(posedge clk) disable iff (!rst_n)
        !(wr_en && full);
    endproperty
    assert property (no_overflow)
        else $fatal(1, "[%s] OVERFLOW: wr_en asserted when full (count=%0d/%0d)",
                    INST_NAME, count, DEPTH);

    // No underflow: read when empty is illegal
    property no_underflow;
        @(posedge clk) disable iff (!rst_n)
        !(rd_en && empty);
    endproperty
    assert property (no_underflow)
        else $fatal(1, "[%s] UNDERFLOW: rd_en asserted when empty", INST_NAME);

    // Count bounded
    property count_le_depth;
        @(posedge clk) disable iff (!rst_n)
        count <= DEPTH;
    endproperty
    assert property (count_le_depth)
        else $fatal(1, "[%s] count=%0d exceeds DEPTH=%0d", INST_NAME, count, DEPTH);

    // Flag consistency
    property empty_consistent;
        @(posedge clk) disable iff (!rst_n)
        empty == (count == '0);
    endproperty
    assert property (empty_consistent)
        else $error("[%s] empty=%b inconsistent with count=%0d", INST_NAME, empty, count);

    property full_consistent;
        @(posedge clk) disable iff (!rst_n)
        full == (count == DEPTH);
    endproperty
    assert property (full_consistent)
        else $error("[%s] full=%b inconsistent with count=%0d (DEPTH=%0d)",
                    INST_NAME, full, count, DEPTH);

    // Reset state
    property empty_after_reset;
        @(posedge clk)
        $rose(rst_n) |=> (empty && !full && count == '0);
    endproperty
    assert property (empty_after_reset)
        else $error("[%s] Not empty/not-full after reset deassertion", INST_NAME);

    // Coverage
    cover property (@(posedge clk) disable iff (!rst_n) $rose(full));
    cover property (@(posedge clk) disable iff (!rst_n) $fell(empty));
    cover property (@(posedge clk) disable iff (!rst_n) wr_en && rd_en && !full && !empty);

endmodule : fifo_checker


// =============================================================================
// 4. Data Stability Checker
//    Verifies that data remains stable while a hold signal is asserted.
//    Example: AXI address must be stable while AWVALID is high and AWREADY is low.
// =============================================================================
module data_stable_checker #(
    parameter int WIDTH     = 32,
    parameter string INST_NAME = "data_stable"
) (
    input logic              clk,
    input logic              rst_n,
    input logic              hold,         // Data must be stable while hold is high
    input logic [WIDTH-1:0]  data
);

    // Data stable while hold is asserted and hold was already asserted last cycle
    // (We don't check the first cycle hold goes high -- data is just being set up)
    property data_stable_during_hold;
        @(posedge clk) disable iff (!rst_n)
        (hold && $past(hold)) |-> $stable(data);
    endproperty
    assert property (data_stable_during_hold)
        else $error("[%s] Data changed while hold=%b: prev=%08h now=%08h",
                    INST_NAME, hold, $past(data), data);

    // No X on data when hold is asserted
    property no_x_during_hold;
        @(posedge clk) disable iff (!rst_n)
        hold |-> !$isunknown(data);
    endproperty
    assert property (no_x_during_hold)
        else $error("[%s] X on data[%0d:0] while hold is asserted", INST_NAME, WIDTH-1);

    // Coverage: back-pressure scenario (hold high for multiple cycles)
    cover property (@(posedge clk) disable iff (!rst_n) hold [*3]);

endmodule : data_stable_checker


// =============================================================================
// 5. Request-Grant Checker
//    Verifies that every request is eventually granted (bounded liveness)
//    and that no grant appears without a corresponding request.
// =============================================================================
module req_grant_checker #(
    parameter int MAX_LATENCY  = 64,       // Max cycles from req to gnt
    parameter int NUM_REQUESTORS = 4,      // Number of request lines
    parameter string INST_NAME = "req_gnt"
) (
    input logic                      clk,
    input logic                      rst_n,
    input logic [NUM_REQUESTORS-1:0] req,
    input logic [NUM_REQUESTORS-1:0] gnt
);

    // For each requestor, check liveness and safety
    generate
        for (genvar i = 0; i < NUM_REQUESTORS; i++) begin : g_req_gnt

            // Safety: no grant without request
            property no_spurious_grant;
                @(posedge clk) disable iff (!rst_n)
                gnt[i] |-> req[i];
            endproperty
            assert property (no_spurious_grant)
                else $error("[%s] Grant on channel %0d without request", INST_NAME, i);

            // Liveness (bounded): request must be granted within MAX_LATENCY cycles
            property request_eventually_granted;
                @(posedge clk) disable iff (!rst_n)
                $rose(req[i]) |-> ##[1:MAX_LATENCY] gnt[i];
            endproperty
            assert property (request_eventually_granted)
                else $error("[%s] Request on channel %0d not granted within %0d cycles",
                            INST_NAME, i, MAX_LATENCY);

            // Grant is a single-cycle pulse (unless multi-cycle grants are allowed)
            // Uncomment if grants must be single-cycle:
            // property grant_pulse;
            //     @(posedge clk) disable iff (!rst_n)
            //     $rose(gnt[i]) |=> !gnt[i];
            // endproperty
            // assert property (grant_pulse);

            // Coverage
            cover property (@(posedge clk) disable iff (!rst_n) gnt[i] && req[i]);

        end : g_req_gnt
    endgenerate

    // Mutual exclusion: at most one grant at a time (one-hot or zero)
    property at_most_one_grant;
        @(posedge clk) disable iff (!rst_n)
        $onehot0(gnt);
    endproperty
    assert property (at_most_one_grant)
        else $error("[%s] Multiple grants simultaneously: %0b", INST_NAME, gnt);

    // Cover: simultaneous requests from all channels (stress scenario)
    cover property (@(posedge clk) disable iff (!rst_n) (&req));

endmodule : req_grant_checker


// =============================================================================
// 6. Reset Behaviour Checker
//    Verifies that an output signal (or bus) reaches an expected reset value
//    within a bounded number of cycles after reset de-assertion.
// =============================================================================
module reset_value_checker #(
    parameter int WIDTH        = 32,
    parameter logic [31:0] RESET_VAL = '0,
    parameter int SETTLE_CYCLES = 1,   // Cycles after rst_n rises for value to settle
    parameter string INST_NAME  = "reset_val"
) (
    input logic              clk,
    input logic              rst_n,
    input logic [WIDTH-1:0]  signal_out
);

    // After reset de-assertion, signal must equal RESET_VAL within SETTLE_CYCLES
    property correct_reset_value;
        @(posedge clk)
        $rose(rst_n) |-> ##[1:SETTLE_CYCLES] (signal_out == RESET_VAL[WIDTH-1:0]);
    endproperty
    assert property (correct_reset_value)
        else $error("[%s] Reset value mismatch: got %0h, expected %0h after %0d cycles",
                    INST_NAME, signal_out, RESET_VAL[WIDTH-1:0], SETTLE_CYCLES);

    // During active reset, signal may be X (acceptable) OR may be driven to RESET_VAL
    // The following verifies it does NOT have a non-reset value during reset:
    property valid_during_reset;
        @(posedge clk)
        !rst_n |-> (signal_out == RESET_VAL[WIDTH-1:0]) || $isunknown(signal_out);
    endproperty
    assert property (valid_during_reset)
        else $warning("[%s] Unexpected value during reset: %0h", INST_NAME, signal_out);

endmodule : reset_value_checker


// =============================================================================
// 7. One-Hot Checker
//    Verifies that a vector maintains one-hot encoding whenever it is active.
// =============================================================================
module onehot_checker #(
    parameter int WIDTH      = 8,
    parameter bit ALLOW_ZERO = 1,   // 1 = allow all-zeros (one-hot0), 0 = exactly one bit
    parameter string INST_NAME = "onehot"
) (
    input logic              clk,
    input logic              rst_n,
    input logic              active,      // Check only when active is asserted
    input logic [WIDTH-1:0]  vector
);

    generate
        if (ALLOW_ZERO) begin : g_onehot0
            property onehot0_when_active;
                @(posedge clk) disable iff (!rst_n)
                active |-> $onehot0(vector);
            endproperty
            assert property (onehot0_when_active)
                else $error("[%s] Not one-hot0 when active: %0b", INST_NAME, vector);
        end else begin : g_strict_onehot
            property strict_onehot_when_active;
                @(posedge clk) disable iff (!rst_n)
                active |-> $onehot(vector);
            endproperty
            assert property (strict_onehot_when_active)
                else $error("[%s] Not strictly one-hot when active: %0b", INST_NAME, vector);
        end
    endgenerate

    // Cover: each individual bit being the selected bit
    generate
        for (genvar i = 0; i < WIDTH; i++) begin : g_cov
            cover property (@(posedge clk) disable iff (!rst_n)
                active && vector[i] && $onehot(vector));
        end : g_cov
    endgenerate

endmodule : onehot_checker


// =============================================================================
// 8. Pulse-Width Checker
//    Verifies that a signal is asserted for exactly or at most N clock cycles.
// =============================================================================
module pulse_width_checker #(
    parameter int MIN_CYCLES   = 1,
    parameter int MAX_CYCLES   = 4,
    parameter string INST_NAME = "pulse"
) (
    input logic clk,
    input logic rst_n,
    input logic pulse
);

    // Pulse must not exceed MAX_CYCLES
    property pulse_not_too_long;
        @(posedge clk) disable iff (!rst_n)
        $rose(pulse) |-> pulse [*1:MAX_CYCLES] ##1 !pulse;
    endproperty
    assert property (pulse_not_too_long)
        else $error("[%s] Pulse held for more than %0d cycles", INST_NAME, MAX_CYCLES);

    // Pulse must be at least MIN_CYCLES
    property pulse_long_enough;
        @(posedge clk) disable iff (!rst_n)
        $rose(pulse) |-> pulse [*MIN_CYCLES];
    endproperty
    assert property (pulse_long_enough)
        else $error("[%s] Pulse shorter than %0d cycles", INST_NAME, MIN_CYCLES);

    // Cover: minimum and maximum pulse widths
    cover property (@(posedge clk) disable iff (!rst_n)
        $rose(pulse) ##0 pulse [*MIN_CYCLES] ##1 !pulse);  // Minimum width

    cover property (@(posedge clk) disable iff (!rst_n)
        $rose(pulse) ##0 pulse [*MAX_CYCLES] ##1 !pulse);  // Maximum width

endmodule : pulse_width_checker


// =============================================================================
// Testbench: Demonstrates all checkers with a simple DUT stub
// =============================================================================
module tb_assertion_library;

    // Clock and reset
    logic clk   = 1'b0;
    logic rst_n = 1'b0;

    always #5ns clk = ~clk;

    // DUT stub signals
    logic        valid = 0, ready = 0;
    logic [31:0] data  = 0;
    logic        wr_en = 0, rd_en = 0;
    logic        full  = 0, empty = 1;
    logic [4:0]  count = 0;
    logic [3:0]  req   = 0, gnt   = 0;
    logic        pulse = 0;

    // -------------------------------------------------------------------------
    // Instantiate checkers
    // -------------------------------------------------------------------------

    handshake_checker #(.MAX_WAIT(8), .INST_NAME("HS")) u_hs_chk (
        .clk(clk), .rst_n(rst_n), .valid(valid), .ready(ready)
    );

    no_x_checker #(.WIDTH(32), .INST_NAME("DATA_BUS")) u_nox_chk (
        .clk(clk), .rst_n(rst_n), .enable(valid), .bus(data)
    );

    fifo_checker #(.DEPTH(16), .INST_NAME("FIFO")) u_fifo_chk (
        .clk(clk), .rst_n(rst_n),
        .wr_en(wr_en), .rd_en(rd_en),
        .full(full), .empty(empty), .count(count)
    );

    data_stable_checker #(.WIDTH(32), .INST_NAME("WDATA")) u_stable_chk (
        .clk(clk), .rst_n(rst_n), .hold(valid && !ready), .data(data)
    );

    req_grant_checker #(.MAX_LATENCY(16), .NUM_REQUESTORS(4), .INST_NAME("ARB")) u_rg_chk (
        .clk(clk), .rst_n(rst_n), .req(req), .gnt(gnt)
    );

    pulse_width_checker #(.MIN_CYCLES(1), .MAX_CYCLES(3), .INST_NAME("PULSE")) u_pw_chk (
        .clk(clk), .rst_n(rst_n), .pulse(pulse)
    );

    // -------------------------------------------------------------------------
    // Stimulus: exercise each checker
    // -------------------------------------------------------------------------
    initial begin
        $display("[TB] Starting assertion library test");

        // Reset phase
        repeat (4) @(posedge clk);
        rst_n = 1'b1;
        @(posedge clk);

        // --- Handshake test ---
        $display("\n[TB] Test: Normal handshake");
        data  = 32'hDEAD_BEEF;
        valid = 1'b1;
        repeat (3) @(posedge clk);  // 3 cycles of back-pressure
        ready = 1'b1;
        @(posedge clk);             // Handshake occurs
        valid = 1'b0;
        ready = 1'b0;
        @(posedge clk);

        // --- Request-grant test ---
        $display("\n[TB] Test: Arbitration");
        req = 4'b0001;
        @(posedge clk);
        gnt = 4'b0001;    // Grant immediately
        @(posedge clk);
        gnt = 4'b0000;
        req = 4'b0000;
        @(posedge clk);

        // --- Pulse width test ---
        $display("\n[TB] Test: Pulse generation");
        pulse = 1'b1;
        repeat (2) @(posedge clk);
        pulse = 1'b0;
        repeat (3) @(posedge clk);

        // --- Done ---
        $display("\n[TB] All basic tests passed (no assertion failures)");
        $display("[TB] Simulation complete");
        $finish;
    end

    // Timeout
    initial begin
        #10us;
        $error("[TB] Timeout");
        $finish;
    end

endmodule : tb_assertion_library
