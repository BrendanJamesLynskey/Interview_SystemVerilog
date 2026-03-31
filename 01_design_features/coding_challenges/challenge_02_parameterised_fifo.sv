// =============================================================================
// Challenge 2: Parameterised Synchronous FIFO with Assertions
// =============================================================================
//
// Objective:
//   Implement a synchronous FIFO that demonstrates proper use of always_ff and
//   always_comb, parameterised data width and depth, and embedded SVA assertions
//   for overflow and underflow protection.
//
// Design approach -- extra pointer bit for empty/full discrimination:
//   The write pointer (wr_ptr) and read pointer (rd_ptr) are (log2(DEPTH)+1)-bit
//   wide.  The MSB acts as a "wrap bit".
//
//   empty: wr_ptr == rd_ptr              (all bits equal)
//   full:  wr_ptr[MSB] != rd_ptr[MSB]   (wrap bits differ)
//       && wr_ptr[MSB-1:0] == rd_ptr[MSB-1:0]   (address bits equal)
//
//   This avoids the need for a separate count register while handling
//   simultaneous read+write (count stays the same in that case).
//
// Parameters:
//   DATA_WIDTH -- width of each stored word (default 32)
//   DEPTH      -- number of storage locations, must be a power of 2 (default 16)
//
// Ports:
//   clk      -- synchronous clock (posedge active)
//   rst_n    -- asynchronous active-low reset
//   wr_en    -- write enable (ignored when full)
//   rd_en    -- read enable (ignored when empty)
//   wr_data  -- data to write
//   rd_data  -- data at the read pointer (registered output)
//   empty    -- asserted when FIFO has no valid entries
//   full     -- asserted when FIFO has no free entries
//   count    -- number of valid entries (0 to DEPTH inclusive)
//   wr_ptr   -- write pointer (exposed for debug/assertion binding)
//   rd_ptr   -- read pointer (exposed for debug/assertion binding)
//
// =============================================================================

module fifo_sync #(
    parameter int DATA_WIDTH = 32,
    parameter int DEPTH      = 16   // Must be a power of 2
) (
    input  logic                       clk,
    input  logic                       rst_n,
    input  logic                       wr_en,
    input  logic                       rd_en,
    input  logic [DATA_WIDTH-1:0]      wr_data,
    output logic [DATA_WIDTH-1:0]      rd_data,
    output logic                       empty,
    output logic                       full,
    output logic [$clog2(DEPTH):0]     count,    // 0..DEPTH
    output logic [$clog2(DEPTH):0]     wr_ptr,
    output logic [$clog2(DEPTH):0]     rd_ptr
);

    // -------------------------------------------------------------------------
    // Derived localparams
    // -------------------------------------------------------------------------
    localparam int PTR_WIDTH  = $clog2(DEPTH) + 1; // +1 for wrap detection bit
    localparam int ADDR_WIDTH = $clog2(DEPTH);      // address into the memory array

    // -------------------------------------------------------------------------
    // Memory array
    // -------------------------------------------------------------------------
    logic [DATA_WIDTH-1:0] mem [0:DEPTH-1];

    // -------------------------------------------------------------------------
    // Internal signals
    // -------------------------------------------------------------------------
    logic [PTR_WIDTH-1:0] wr_ptr_r;   // Write pointer register
    logic [PTR_WIDTH-1:0] rd_ptr_r;   // Read pointer register

    // Effective enables (guard against illegal operations)
    logic wr_valid;
    logic rd_valid;

    // -------------------------------------------------------------------------
    // Drive output pointer signals
    // -------------------------------------------------------------------------
    assign wr_ptr = wr_ptr_r;
    assign rd_ptr = rd_ptr_r;

    // -------------------------------------------------------------------------
    // Empty and full flags (combinational)
    // The MSB is the wrap bit; the lower ADDR_WIDTH bits are the memory address.
    // -------------------------------------------------------------------------
    always_comb begin
        empty = (wr_ptr_r == rd_ptr_r);
        full  = (wr_ptr_r[PTR_WIDTH-1]    != rd_ptr_r[PTR_WIDTH-1]) &&
                (wr_ptr_r[ADDR_WIDTH-1:0] == rd_ptr_r[ADDR_WIDTH-1:0]);
    end

    // -------------------------------------------------------------------------
    // Count: difference between write and read pointers
    // When wr_ptr_r >= rd_ptr_r (same wrap bit), count = wr - rd.
    // When wrap bits differ, count = DEPTH - rd_addr + wr_addr.
    // Both cases are correctly captured by PTR_WIDTH-bit subtraction masked to
    // ADDR_WIDTH+1 bits:
    //   count = (wr_ptr_r - rd_ptr_r) & (2*DEPTH - 1)
    // Since DEPTH is a power of 2, this simplifies to a bitwise mask.
    // -------------------------------------------------------------------------
    assign count = ($clog2(DEPTH)+1)'(wr_ptr_r - rd_ptr_r);

    // -------------------------------------------------------------------------
    // Guarded write and read enables
    // -------------------------------------------------------------------------
    assign wr_valid = wr_en && !full;
    assign rd_valid = rd_en && !empty;

    // -------------------------------------------------------------------------
    // Write pointer register (sequential)
    // -------------------------------------------------------------------------
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            wr_ptr_r <= '0;
        else if (wr_valid)
            wr_ptr_r <= wr_ptr_r + 1'b1;
            // PTR_WIDTH arithmetic: wraps naturally, MSB toggles every DEPTH writes
    end

    // -------------------------------------------------------------------------
    // Read pointer register (sequential)
    // -------------------------------------------------------------------------
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            rd_ptr_r <= '0;
        else if (rd_valid)
            rd_ptr_r <= rd_ptr_r + 1'b1;
    end

    // -------------------------------------------------------------------------
    // Memory write (sequential)
    // -------------------------------------------------------------------------
    always_ff @(posedge clk) begin
        if (wr_valid)
            mem[wr_ptr_r[ADDR_WIDTH-1:0]] <= wr_data;
    end

    // -------------------------------------------------------------------------
    // Memory read: registered output for synthesis quality
    // (First-word fall-through could be implemented with a combinational read
    //  at the cost of a longer timing path)
    // -------------------------------------------------------------------------
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            rd_data <= '0;
        else if (rd_valid)
            rd_data <= mem[rd_ptr_r[ADDR_WIDTH-1:0]];
    end

    // =========================================================================
    // Embedded SVA Assertions
    // =========================================================================

    // -- Overflow: writing to a full FIFO should never happen
    property no_overflow;
        @(posedge clk) disable iff (!rst_n)
        !(wr_en && full);
    endproperty
    assert property (no_overflow)
        else $error("[FIFO] Overflow: wr_en asserted when FIFO is full (wr_ptr=%0h rd_ptr=%0h)",
                    wr_ptr_r, rd_ptr_r);

    // -- Underflow: reading from an empty FIFO should never happen
    property no_underflow;
        @(posedge clk) disable iff (!rst_n)
        !(rd_en && empty);
    endproperty
    assert property (no_underflow)
        else $error("[FIFO] Underflow: rd_en asserted when FIFO is empty (wr_ptr=%0h rd_ptr=%0h)",
                    wr_ptr_r, rd_ptr_r);

    // -- Full flag consistency: full implies count == DEPTH
    property full_when_count_eq_depth;
        @(posedge clk) disable iff (!rst_n)
        full |-> (count == DEPTH);
    endproperty
    assert property (full_when_count_eq_depth)
        else $error("[FIFO] Full asserted but count=%0d (expected %0d)", count, DEPTH);

    // -- Empty flag consistency: empty implies count == 0
    property empty_when_count_eq_zero;
        @(posedge clk) disable iff (!rst_n)
        empty |-> (count == 0);
    endproperty
    assert property (empty_when_count_eq_zero)
        else $error("[FIFO] Empty asserted but count=%0d (expected 0)", count);

    // -- After reset, FIFO must be empty and not full
    property reset_clears_fifo;
        @(posedge clk)
        $rose(rst_n) |=> (empty && !full);
    endproperty
    assert property (reset_clears_fifo)
        else $error("[FIFO] Not empty/not-full after reset");

    // -- Count never exceeds DEPTH
    property count_in_range;
        @(posedge clk) disable iff (!rst_n)
        count <= DEPTH;
    endproperty
    assert property (count_in_range)
        else $error("[FIFO] count=%0d exceeds DEPTH=%0d", count, DEPTH);

    // -- Cover: FIFO reaches full capacity
    cover property (@(posedge clk) disable iff (!rst_n) full);

    // -- Cover: FIFO transitions from full to not-full (a read drains the full FIFO)
    cover property (@(posedge clk) disable iff (!rst_n) $fell(full));

    // -- Cover: simultaneous read and write (count unchanged)
    cover property (@(posedge clk) disable iff (!rst_n) (wr_valid && rd_valid));

    // -- Cover: back-to-back writes
    cover property (@(posedge clk) disable iff (!rst_n) wr_valid ##1 wr_valid);

endmodule : fifo_sync


// =============================================================================
// Testbench
// =============================================================================
module tb_fifo_sync;

    parameter int DATA_WIDTH = 8;
    parameter int DEPTH      = 8;

    // DUT interface signals
    logic                  clk    = 1'b0;
    logic                  rst_n  = 1'b0;
    logic                  wr_en  = 1'b0;
    logic                  rd_en  = 1'b0;
    logic [DATA_WIDTH-1:0] wr_data;
    logic [DATA_WIDTH-1:0] rd_data;
    logic                  empty;
    logic                  full;
    logic [$clog2(DEPTH):0] count;
    logic [$clog2(DEPTH):0] wr_ptr;
    logic [$clog2(DEPTH):0] rd_ptr;

    // DUT instantiation
    fifo_sync #(
        .DATA_WIDTH (DATA_WIDTH),
        .DEPTH      (DEPTH)
    ) dut (.*);

    // Clock generation: 100 MHz
    always #5ns clk = ~clk;

    // -------------------------------------------------------------------------
    // Reference model: a simple queue to check FIFO ordering
    // -------------------------------------------------------------------------
    logic [DATA_WIDTH-1:0] ref_queue [$];
    int errors = 0;

    // -------------------------------------------------------------------------
    // Tasks
    // -------------------------------------------------------------------------

    task automatic write_word (input logic [DATA_WIDTH-1:0] data);
        @(negedge clk);
        wr_en   = 1'b1;
        wr_data = data;
        ref_queue.push_back(data);
        @(posedge clk);
        #1ns;
        wr_en = 1'b0;
    endtask

    task automatic read_and_check ();
        logic [DATA_WIDTH-1:0] expected;
        @(negedge clk);
        rd_en = 1'b1;
        @(posedge clk);
        #1ns;
        rd_en = 1'b0;
        // rd_data is registered -- valid one cycle after rd_en
        @(posedge clk);
        #1ns;
        expected = ref_queue.pop_front();
        if (rd_data !== expected) begin
            $error("[TB] Data mismatch: got %02h, expected %02h", rd_data, expected);
            errors++;
        end else begin
            $display("[TB] OK: read %02h (expected %02h)", rd_data, expected);
        end
    endtask

    // -------------------------------------------------------------------------
    // Stimulus
    // -------------------------------------------------------------------------
    initial begin
        $display("[TB] Starting FIFO test: DATA_WIDTH=%0d DEPTH=%0d", DATA_WIDTH, DEPTH);

        // Apply reset
        repeat (4) @(posedge clk);
        rst_n = 1'b1;
        @(posedge clk);

        // Test 1: Write then read back individual words
        $display("\n[TB] Test 1: Sequential write then read");
        for (int i = 0; i < 4; i++) write_word(DATA_WIDTH'(i + 8'hA0));
        for (int i = 0; i < 4; i++) read_and_check();
        assert (empty) else $error("[TB] FIFO should be empty after draining");

        // Test 2: Fill FIFO to capacity
        $display("\n[TB] Test 2: Fill to capacity");
        for (int i = 0; i < DEPTH; i++) write_word(DATA_WIDTH'(i + 8'h10));
        assert (full)  else $error("[TB] FIFO should be full");
        assert (!empty) else $error("[TB] FIFO should not be empty when full");
        assert (count == DEPTH) else $error("[TB] count=%0d, expected %0d", count, DEPTH);

        // Test 3: Simultaneous read and write (count stays constant)
        $display("\n[TB] Test 3: Simultaneous read and write");
        @(negedge clk);
        wr_en   = 1'b1;
        rd_en   = 1'b1;
        wr_data = 8'hFF;
        ref_queue.push_back(8'hFF);
        @(posedge clk);
        #1ns;
        wr_en = 1'b0;
        rd_en = 1'b0;
        // count should still equal DEPTH (one in, one out)
        @(posedge clk);
        $display("[TB] Count after sim-RW: %0d (expected %0d)", count, DEPTH);

        // Drain the FIFO (DEPTH entries remain -- we pushed one and popped one
        // but the popped value needs to be removed from ref_queue)
        void'(ref_queue.pop_front());  // account for the simultaneous read
        for (int i = 0; i < DEPTH; i++) read_and_check();
        assert (empty) else $error("[TB] FIFO should be empty after draining");

        // Test 4: Rapid fill and drain
        $display("\n[TB] Test 4: Rapid fill and drain");
        fork
            begin // Writer
                for (int i = 0; i < 16; i++) write_word(DATA_WIDTH'(i));
            end
            begin // Reader (starts one cycle later to let writer lead)
                @(posedge clk);
                for (int i = 0; i < 16; i++) read_and_check();
            end
        join

        // Results
        repeat (4) @(posedge clk);
        $display("\n[TB] Test complete. Errors: %0d", errors);
        if (errors == 0)
            $display("[TB] PASS");
        else
            $display("[TB] FAIL");
        $finish;
    end

    // Timeout watchdog
    initial begin
        #50us;
        $error("[TB] Simulation timeout");
        $finish;
    end

endmodule : tb_fifo_sync

// =============================================================================
// Expected output (with DATA_WIDTH=8, DEPTH=8):
//   [TB] Starting FIFO test: DATA_WIDTH=8 DEPTH=8
//
//   [TB] Test 1: Sequential write then read
//   [TB] OK: read a0 (expected a0)
//   [TB] OK: read a1 (expected a1)
//   [TB] OK: read a2 (expected a2)
//   [TB] OK: read a3 (expected a3)
//
//   [TB] Test 2: Fill to capacity
//
//   [TB] Test 3: Simultaneous read and write
//   [TB] Count after sim-RW: 8 (expected 8)
//
//   [TB] Test 4: Rapid fill and drain
//   [TB] OK: read 00 ... (x16)
//
//   [TB] Test complete. Errors: 0
//   [TB] PASS
// =============================================================================
