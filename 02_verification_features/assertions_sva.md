# Assertions and SystemVerilog Assertions (SVA)

## Overview

SystemVerilog Assertions (SVA) are executable specifications of design behaviour. They detect
protocol violations during simulation, guide formal verification tools, and serve as living
documentation of design intent. Understanding immediate assertions, concurrent assertions,
sequences, properties, temporal operators, system functions (`$rose`, `$fell`, `$stable`, `$past`),
and assertion directives is essential for both RTL design and verification roles.

---

## Fundamentals

### Q1. What is the difference between immediate and concurrent assertions?

**Question:** Explain immediate and concurrent assertions. Give an example of each and state when
each is appropriate.

**Answer:**

**Immediate assertions** are evaluated in zero simulation time within procedural code, like an
`if` statement. They check the current state of their expression at the point of execution.

**Concurrent assertions** span simulation time. They are evaluated on clock edges and can check
temporal relationships between signals across multiple cycles.

```systemverilog
// -----------------------------------------------------------------------
// Immediate assertion: checks a condition right now, within a procedural block
// -----------------------------------------------------------------------
always_ff @(posedge clk) begin
    // Write-address alignment check: must hold immediately after the clock edge
    if (awvalid) begin
        assert (awaddr[1:0] == 2'b00)
            else $error("[DUT] Unaligned write address: %08h", awaddr);
    end

    // Deferred immediate assertion: evaluated at end of time-step, not immediately
    // Useful when signals are driven by non-blocking assignments in the same always block
    assert final (state != ILLEGAL_STATE)
        else $fatal(1, "State machine entered illegal state");
end


// -----------------------------------------------------------------------
// Concurrent assertion: checks a temporal property across clock cycles
// Enabled during the entire simulation (or a specific scope)
// -----------------------------------------------------------------------
// Property: after valid is asserted, ready must respond within 4 cycles
property valid_ready_handshake;
    @(posedge clk) disable iff (!rst_n)
    valid |-> ##[1:4] ready;
endproperty

assert property (valid_ready_handshake)
    else $error("[SVA] Handshake timeout: valid asserted but ready not seen within 4 cycles");
```

**When to use each:**

| Use case | Assertion type |
|----------|---------------|
| Input validation in a task | Immediate |
| Checking a value immediately after assignment | Immediate (or deferred immediate) |
| Protocol timing requirements | Concurrent |
| Signal stability over multiple cycles | Concurrent |
| Formal verification | Concurrent (only concurrent assertions are used by formal tools) |
| Checking during reset deassertion | Concurrent with `disable iff` |

---

### Q2. How do sequences work in SVA and what operators are available?

**Question:** Explain what a named sequence is. Show the key sequence operators and give an example
of building complex sequences from simpler ones.

**Answer:**

A sequence describes a pattern of signal values over time. Sequences are the building blocks of
properties. They can be named, parameterised, and composed.

```systemverilog
// Basic sequence: two signals, one cycle apart
sequence write_then_ack;
    @(posedge clk) write_en ##1 ack;
endsequence

// Parameterised sequence
sequence data_stable (sig, int n);
    // sig is stable for n consecutive cycles
    $stable(sig) [*n];  // Repetition: n consecutive cycles where sig is stable
endsequence

// Complex sequence building
sequence axi_write_addr;
    @(posedge clk)
    awvalid && awready  // Write address handshake (one cycle)
    ##1                 // Exactly 1 cycle later...
    wvalid              // Write data begins
    ##[0:$]             // ...held for 0 or more cycles
    wvalid && wready && wlast;  // Until last data beat is accepted
endsequence

// Sequence operators:
// ##n     : exactly n clock cycles later
// ##[m:n] : between m and n cycles later
// ##[0:$] : 0 or more cycles (0 to infinity)
// ##[1:$] : 1 or more cycles
//
// Repetition:
// sig [*n]     : sig is true for exactly n consecutive cycles
// sig [*m:n]   : sig is true for m to n consecutive cycles
// sig [+]      : sig [*1:$] -- one or more
// sig [->n]    : sig goes true n non-consecutive times
// sig [=n]     : sig is true exactly n times (not necessarily consecutive)
//
// Alternation and conjunction:
// seq1 or seq2  : either sequence matches
// seq1 and seq2 : both sequences match simultaneously
// seq1 intersect seq2 : both sequences match with same length
// seq1 within seq2    : seq1 is a sub-sequence of seq2
// first_match(seq)    : match on the first occurrence only

// Example: AXI AWREADY must be stable when AWVALID is low
sequence awready_stable_when_not_needed;
    @(posedge clk)
    !awvalid [*1:$] |-> $stable(awready);
endsequence
// (This is better expressed as a property -- see below)
```

---

### Q3. How are properties defined and what are the implication operators?

**Question:** Explain `|->` (overlapping) and `|=>` (non-overlapping) implication. Demonstrate
the difference with an example.

**Answer:**

**Overlapping implication `|->`:** The antecedent's last cycle *overlaps* with the consequent's
first cycle. If the antecedent holds at cycle N, the consequent is evaluated starting at cycle N.

**Non-overlapping implication `|=>`:** The consequent starts *one cycle after* the antecedent
ends. Equivalent to `|-> ##1`.

```systemverilog
// Overlapping |-> :
// "If valid is high on cycle N, then data must be non-zero on cycle N"
property valid_data_nonzero;
    @(posedge clk) disable iff (!rst_n)
    valid |-> (data != '0);   // Check data on the SAME cycle as valid
endproperty

// Non-overlapping |=> :
// "If valid is high on cycle N, then ack must be asserted on cycle N+1"
property valid_then_ack;
    @(posedge clk) disable iff (!rst_n)
    valid |=> ack;            // Check ack ONE cycle AFTER valid
    // Equivalent to: valid |-> ##1 ack;
endproperty

// Multi-cycle implication:
// "A rising edge on req must be followed by gnt within 1 to 4 cycles"
property req_grant_timing;
    @(posedge clk) disable iff (!rst_n)
    $rose(req) |-> ##[1:4] gnt;
endproperty

// Combined sequence and property:
// "During a burst (multiple valid cycles), data must not go to all-zeros in mid-burst"
sequence burst_in_progress;
    valid [*2:$] and !last;
endsequence

property no_zero_during_burst;
    @(posedge clk) disable iff (!rst_n)
    burst_in_progress |-> (data != '0);
endproperty

// Assertions from properties
assert property (valid_data_nonzero);
assert property (valid_then_ack);
assert property (req_grant_timing)
    else $error("[SVA] req-gnt timing violation: gnt not seen within 4 cycles of req");
assert property (no_zero_during_burst);
```

---

### Q4. What are `$rose`, `$fell`, `$stable`, and `$past`? Show practical examples.

**Question:** Explain the four primary SVA system functions. Give a real-world assertion using each.

**Answer:**

These functions evaluate edge and stability conditions across clock boundaries.

```systemverilog
// $rose(expr)   : true if expr transitioned 0->1 (or X/Z->1) at this clock edge
// $fell(expr)   : true if expr transitioned 1->0 (or X/Z->0) at this clock edge
// $stable(expr) : true if expr held the same value from previous to current clock edge
// $past(expr)   : value of expr at the previous clock edge
// $past(expr, n): value of expr n clock edges ago

// -----------------------------------------------------------------------
// $rose: detect rising edges
// -----------------------------------------------------------------------
// "When CS (chip select) rises, the address bus must be stable"
property cs_rising_stable_addr;
    @(posedge clk) disable iff (!rst_n)
    $rose(cs_n == 1'b0) |-> $stable(addr);  // cs_n: active-low
endproperty
assert property (cs_rising_stable_addr);

// -----------------------------------------------------------------------
// $fell: detect falling edges
// -----------------------------------------------------------------------
// "When valid falls (deasserted), there must have been a ready handshake
//  on the previous cycle"
property valid_falls_after_handshake;
    @(posedge clk) disable iff (!rst_n)
    $fell(valid) |-> $past(ready, 1);  // ready was high on the previous cycle
endproperty
assert property (valid_falls_after_handshake)
    else $error("[SVA] valid deasserted without completing handshake");

// -----------------------------------------------------------------------
// $stable: check signal does not change
// -----------------------------------------------------------------------
// "Write data must be stable throughout a write transaction
//  (from when valid is first asserted until ready)"
property wdata_stable_during_valid;
    @(posedge clk) disable iff (!rst_n)
    (valid && !ready) |=> $stable(wdata);
endproperty
assert property (wdata_stable_during_valid)
    else $error("[SVA] Write data changed while valid and !ready");

// -----------------------------------------------------------------------
// $past: access history
// -----------------------------------------------------------------------
// "The output 2 cycles after a write must equal the written data"
// (assumes 2-cycle pipeline latency)
property write_readback;
    @(posedge clk) disable iff (!rst_n)
    wr_en |-> ##2 (rd_data == $past(wr_data, 2));
endproperty
assert property (write_readback)
    else $error("[SVA] Readback mismatch: got %08h, expected %08h",
                rd_data, $past(wr_data, 2));

// -----------------------------------------------------------------------
// Combined example: AXI-Lite write protocol
// -----------------------------------------------------------------------
// "Once AWVALID is asserted, AWADDR must remain stable until AWREADY"
property awaddr_stable_until_ready;
    @(posedge clk) disable iff (!rst_n)
    (awvalid && !awready) |=> ($stable(awaddr) && awvalid);
endproperty
assert property (awaddr_stable_until_ready)
    else $error("[AXI] AWADDR changed or AWVALID dropped before AWREADY");
```

---

### Q5. What is the `disable iff` clause and why is it important?

**Question:** Explain `disable iff` in concurrent assertions. What happens if you omit it?

**Answer:**

`disable iff (condition)` suspends evaluation of the concurrent assertion whenever `condition` is
true. During suspension, active attempts (partial matches started before the disable) are vacuously
abandoned -- they do not fail.

```systemverilog
// WITHOUT disable iff: assertion fires during reset (spurious errors)
property bad_no_disable;
    @(posedge clk)
    valid |=> ready;  // Also checked during reset -- triggers false failures
endproperty
assert property (bad_no_disable);  // Bad: fires when rst_n=0 drives signals to 0

// WITH disable iff: correct
property good_with_disable;
    @(posedge clk) disable iff (!rst_n)
    valid |=> ready;
endproperty
assert property (good_with_disable);  // Silent during reset

// Key rules:
// 1. disable iff uses the same clock edge for evaluation
// 2. It disables the ENTIRE assertion thread, including started-but-not-completed matches
// 3. Common choice: disable iff (!rst_n) for active-low reset
// 4. Can use complex expressions: disable iff (!rst_n || test_mode || scan_en)

// Example: assertion that checks behaviour across a reset boundary
property data_preserved_across_reset;
    @(posedge clk)
    // No disable iff: we WANT to check behaviour specifically at reset
    (rst_n && $fell(rst_n)) |=> (reg_out == RESET_VALUE);
endproperty
assert property (data_preserved_across_reset)
    else $error("[SVA] Register did not reset to default value");
```

**What happens without `disable iff`:**
- The assertion evaluates on every clock edge, including during reset.
- Signals driven to known values during reset (all zeros, all ones, or X) may cause the assertion
  to trigger failure for what is actually correct reset behaviour.
- Waveform views show a cascade of assertion failures during the reset pulse -- noise that hides
  real bugs.

---

## Intermediate

### Q6. How do you write an assertion for an AXI handshake where valid cannot be dropped before ready?

**Question:** Write a complete SVA for the AXI rule: "Once VALID is asserted, the master must
hold VALID until READY is asserted." Apply it to both the AW and W channels.

**Answer:**

```systemverilog
module axi_protocol_checker (
    input logic clk,
    input logic rst_n,
    // AW channel
    input logic        awvalid,
    input logic        awready,
    input logic [31:0] awaddr,
    input logic [7:0]  awlen,
    // W channel
    input logic        wvalid,
    input logic        wready,
    input logic [63:0] wdata,
    input logic        wlast,
    // B channel
    input logic        bvalid,
    input logic        bready,
    input logic [1:0]  bresp
);

    // -----------------------------------------------------------------------
    // AW Channel assertions
    // -----------------------------------------------------------------------

    // Rule 1a: AWVALID, once asserted, must stay asserted until AWREADY
    property awvalid_stable;
        @(posedge clk) disable iff (!rst_n)
        (awvalid && !awready) |=> awvalid;
    endproperty
    assert property (awvalid_stable)
        else $error("[AXI-AW] AWVALID de-asserted before AWREADY");

    // Rule 1b: AWADDR must be stable while AWVALID is high and AWREADY is low
    property awaddr_stable;
        @(posedge clk) disable iff (!rst_n)
        (awvalid && !awready) |=> ($stable(awaddr) && $stable(awlen));
    endproperty
    assert property (awaddr_stable)
        else $error("[AXI-AW] AWADDR/AWLEN changed during pending handshake");

    // Rule 1c: AWVALID must not be asserted during reset
    property awvalid_low_in_reset;
        @(posedge clk)
        !rst_n |-> !awvalid;
    endproperty
    assert property (awvalid_low_in_reset)
        else $error("[AXI-AW] AWVALID asserted during reset");

    // -----------------------------------------------------------------------
    // W Channel assertions
    // -----------------------------------------------------------------------

    // Rule 2a: WVALID, once asserted, must stay until WREADY
    property wvalid_stable;
        @(posedge clk) disable iff (!rst_n)
        (wvalid && !wready) |=> wvalid;
    endproperty
    assert property (wvalid_stable)
        else $error("[AXI-W] WVALID de-asserted before WREADY");

    // Rule 2b: WDATA and WLAST must be stable when WVALID is high and WREADY is low
    property wdata_stable;
        @(posedge clk) disable iff (!rst_n)
        (wvalid && !wready) |=> ($stable(wdata) && $stable(wlast));
    endproperty
    assert property (wdata_stable)
        else $error("[AXI-W] WDATA/WLAST changed during pending W-channel handshake");

    // -----------------------------------------------------------------------
    // B Channel assertions
    // -----------------------------------------------------------------------

    // Rule 3: BRESP must be valid (only 00=OK, 01=EXOK, 10=SLVERR, 11=DECERR)
    property bresp_valid;
        @(posedge clk) disable iff (!rst_n)
        bvalid |-> (bresp inside {2'b00, 2'b01, 2'b10, 2'b11});
    endproperty
    // (All 2-bit values are defined for BRESP, so this is always true -- but
    //  the assertion is useful as documentation and for X-detection)

    // Rule 4: No X/Z on handshake signals during normal operation
    property no_x_awvalid;
        @(posedge clk) disable iff (!rst_n)
        !$isunknown(awvalid);
    endproperty
    assert property (no_x_awvalid)
        else $error("[AXI-AW] AWVALID is X or Z");

    // -----------------------------------------------------------------------
    // Cover properties for verification completeness
    // -----------------------------------------------------------------------
    cover property (@(posedge clk) disable iff (!rst_n) awvalid && awready);
    cover property (@(posedge clk) disable iff (!rst_n) wvalid && wready && wlast);
    cover property (@(posedge clk) disable iff (!rst_n) bvalid && bready);

    // Cover: back-to-back AW transactions (AWREADY high for two consecutive cycles
    //         with new AWVALID starting immediately)
    cover property (@(posedge clk) disable iff (!rst_n)
        (awvalid && awready) ##1 (awvalid && awready));

endmodule : axi_protocol_checker
```

---

### Q7. What is the difference between `assert property`, `assume property`, and `cover property`?

**Question:** Explain the three directives for concurrent assertions and their roles in simulation
versus formal verification.

**Answer:**

```systemverilog
// -----------------------------------------------------------------
// assert property: check that the property is NEVER violated
// In simulation: violation causes a runtime error/warning
// In formal:     treated as a specification to be proved
// -----------------------------------------------------------------
property no_overflow;
    @(posedge clk) disable iff (!rst_n)
    !(wr_en && full);
endproperty
assert property (no_overflow)
    else $error("[FIFO] Overflow: write when full");

// -----------------------------------------------------------------
// assume property: constrain the environment (inputs) to only take
//                 values that satisfy the property
// In simulation: same as assert (fires if violated) -- some tools ignore it
// In formal:     tells the solver that this property is ALWAYS true for inputs
//                This restricts the formal proof space to legal stimulus
// -----------------------------------------------------------------
// "For formal verification: the stimulus generator will never write when full"
assume property (@(posedge clk) disable iff (!rst_n)
    !(wr_en && full));

// Typical use: in an abstract testbench module for formal
//   assume properties constrain the DUT inputs so formal
//   does not explore impossible stimulus combinations

// -----------------------------------------------------------------
// cover property: check that the property CAN be satisfied
//                (reachability check)
// In simulation: logs when the property holds -- contributes to coverage
// In formal:     proves that there exists an input sequence that makes
//                the property hold (reachability)
// -----------------------------------------------------------------
cover property (@(posedge clk) disable iff (!rst_n)
    full && rd_en);   // FIFO is full and a read is happening simultaneously

cover property (@(posedge clk) disable iff (!rst_n)
    $rose(full));     // FIFO just became full

// -----------------------------------------------------------------
// Practical summary
// -----------------------------------------------------------------
// assert: "This must always be true" -- catches bugs
// assume: "This is always true" -- constrains formal proof space
// cover:  "This must be reachable" -- confirms scenarios are possible
```

**Interview insight:** In a formal flow, `assume` properties are critically important. If you
model an AXI master's behaviour formally, you assume the AXI protocol rules hold for the master's
signals, then prove (`assert`) that the DUT's responses are correct. Over-constraining with
`assume` narrows the proof to a subset of inputs and can create a vacuous proof.

---

### Q8. How do you write assertions for common FIFO protocol rules?

**Question:** List five important FIFO properties and write SVA for each.

**Answer:**

```systemverilog
module fifo_sva #(parameter int DEPTH = 16) (
    input logic                      clk,
    input logic                      rst_n,
    input logic                      wr_en,
    input logic                      rd_en,
    input logic [$clog2(DEPTH):0]    count,
    input logic                      empty,
    input logic                      full,
    input logic [$clog2(DEPTH):0]    wr_ptr,
    input logic [$clog2(DEPTH):0]    rd_ptr
);

    // 1. No write when full (overflow prevention)
    property no_overflow;
        @(posedge clk) disable iff (!rst_n)
        !(wr_en && full);
    endproperty
    assert property (no_overflow)
        else $fatal(1, "[FIFO] Overflow: wr_en=%b full=%b", wr_en, full);

    // 2. No read when empty (underflow prevention)
    property no_underflow;
        @(posedge clk) disable iff (!rst_n)
        !(rd_en && empty);
    endproperty
    assert property (no_underflow)
        else $fatal(1, "[FIFO] Underflow: rd_en=%b empty=%b", rd_en, empty);

    // 3. Count consistency: write without read => count increases by exactly 1
    property count_inc_on_write;
        @(posedge clk) disable iff (!rst_n)
        (wr_en && !rd_en && !full) |=>
            (count == ($past(count) + 1'b1));
    endproperty
    assert property (count_inc_on_write)
        else $error("[FIFO] count did not increment after write: was %0d now %0d",
                    $past(count), count);

    // 4. Count consistency: read without write => count decreases by exactly 1
    property count_dec_on_read;
        @(posedge clk) disable iff (!rst_n)
        (rd_en && !wr_en && !empty) |=>
            (count == ($past(count) - 1'b1));
    endproperty
    assert property (count_dec_on_read)
        else $error("[FIFO] count did not decrement after read: was %0d now %0d",
                    $past(count), count);

    // 5. Simultaneous read and write: count unchanged
    property count_stable_on_sim_rw;
        @(posedge clk) disable iff (!rst_n)
        (wr_en && rd_en && !full && !empty) |=>
            (count == $past(count));
    endproperty
    assert property (count_stable_on_sim_rw)
        else $error("[FIFO] count changed during simultaneous read/write");

    // 6. Empty flag consistency: empty <-> count == 0
    property empty_iff_count_zero;
        @(posedge clk) disable iff (!rst_n)
        empty == (count == '0);
    endproperty
    assert property (empty_iff_count_zero)
        else $error("[FIFO] empty=%b but count=%0d", empty, count);

    // 7. Full flag consistency: full <-> count == DEPTH
    property full_iff_count_depth;
        @(posedge clk) disable iff (!rst_n)
        full == (count == DEPTH);
    endproperty
    assert property (full_iff_count_depth)
        else $error("[FIFO] full=%b but count=%0d (DEPTH=%0d)", full, count, DEPTH);

    // 8. Count never exceeds DEPTH
    property count_bounded;
        @(posedge clk) disable iff (!rst_n)
        count <= DEPTH;
    endproperty
    assert property (count_bounded)
        else $fatal(1, "[FIFO] count overflow: count=%0d > DEPTH=%0d", count, DEPTH);

    // 9. After reset: empty, not full, count=0
    property reset_state;
        @(posedge clk)
        $rose(rst_n) |=> (empty && !full && count == '0);
    endproperty
    assert property (reset_state)
        else $error("[FIFO] Did not reach empty state after reset");

    // Cover: useful scenarios
    cover property (@(posedge clk) disable iff (!rst_n) $rose(full));   // Became full
    cover property (@(posedge clk) disable iff (!rst_n) $fell(empty));  // Became non-empty
    cover property (@(posedge clk) disable iff (!rst_n) (wr_en && rd_en && !full && !empty));

endmodule : fifo_sva
```

---

### Q9. What are the `$isunknown`, `$onehot`, and `$onehot0` system functions?

**Question:** Explain these assertion system functions and provide examples of their use in RTL
verification.

**Answer:**

```systemverilog
// $isunknown(expr): returns 1 if any bit of expr is X or Z
//                  Used to catch X-propagation bugs
property no_x_on_data;
    @(posedge clk) disable iff (!rst_n)
    valid |-> !$isunknown(data);
endproperty
assert property (no_x_on_data)
    else $error("[SVA] X/Z on data when valid is asserted: data=%b", data);

// Use for multiple signals:
always @(posedge clk) begin
    if (rst_n) begin
        assert (!$isunknown({valid, ready, data}))
            else $error("X detected on critical signals");
    end
end

// $onehot(expr): returns 1 if exactly one bit is 1 (and no bits are X or Z)
//               Used to verify one-hot encoding
logic [3:0] grant;   // One-hot arbiter grant vector

property grant_onehot;
    @(posedge clk) disable iff (!rst_n)
    (|grant) |-> $onehot(grant);  // If any grant active, exactly one must be
endproperty
assert property (grant_onehot)
    else $error("[ARB] Grant vector is not one-hot: %04b", grant);

// $onehot0(expr): returns 1 if at most one bit is 1 (allows all-zeros)
property grant_onehot0_or_idle;
    @(posedge clk) disable iff (!rst_n)
    $onehot0(grant);  // Either no grant or exactly one grant
endproperty
assert property (grant_onehot0_or_idle)
    else $error("[ARB] Multiple grants simultaneously: %04b", grant);

// Countones(expr): number of 1 bits -- useful for checking popcount
logic [7:0] enables;
property max_two_enables;
    @(posedge clk) disable iff (!rst_n)
    $countones(enables) <= 3'd2;
endproperty
assert property (max_two_enables)
    else $error("[DUT] More than 2 enables simultaneously: %08b", enables);
```

---

## Advanced

### Q10. How do you use the `expect` statement for testbench synchronisation?

**Question:** Explain the `expect` statement and how it differs from SVA assertions in modules.

**Answer:**

`expect` is a procedural statement used in testbenches (program blocks, tasks, initial blocks)
that *blocks* the calling thread until the specified property holds. It is the testbench-side
analogue of a module-level concurrent assertion.

```systemverilog
module tb ();

    logic clk = 0;
    logic rst_n = 0;
    logic valid, ready;
    logic [7:0] data;

    always #5ns clk = ~clk;

    initial begin
        // After reset, wait for the first handshake
        @(posedge rst_n);

        // expect: block until the property holds on the clock
        // Returns when valid and ready are both asserted on a clock edge
        // Timeout: ##[1:100] means it must happen within 100 cycles
        expect (@(posedge clk) disable iff (!rst_n)
            valid && ready ##[1:100] valid && ready)
        else $error("[TB] Second handshake not seen within 100 cycles");

        // More useful: wait for a specific data pattern
        expect (@(posedge clk) disable iff (!rst_n) ##[0:50]
            (valid && data == 8'hAA))
        else $error("[TB] Expected data 0xAA not received within 50 cycles");

        $display("[TB] Expected sequence observed -- continuing");
    end

endmodule
```

**Key differences from module-level assertions:**

| Feature | Module assertion | `expect` in testbench |
|---------|-----------------|----------------------|
| Scope | Module instantiation | Task/initial block |
| Execution | Runs continuously, checked every clock | Blocks the calling thread once |
| Failure | $error/$fatal logged | Goes to `else` branch |
| Use | RTL and protocol checking | Testbench synchronisation, waiting for events |

---

### Q11. How do you write a liveness property?

**Question:** Explain liveness properties and their limitations in simulation. Write a liveness
assertion for a request-grant protocol.

**Answer:**

A **liveness property** specifies that something *eventually* happens -- in contrast to a safety
property, which specifies that something bad *never* happens. Liveness is naturally expressed with
unbounded ranges in SVA.

```systemverilog
// Safety: "grant never asserted when not requested"
property no_spurious_grant;
    @(posedge clk) disable iff (!rst_n)
    gnt |-> req;
endproperty
assert property (no_spurious_grant);

// Liveness: "every request must eventually be granted"
// ##[1:$] = 1 to infinity cycles later
property request_eventually_granted;
    @(posedge clk) disable iff (!rst_n)
    $rose(req) |-> ##[1:$] gnt;
endproperty
assert property (request_eventually_granted);
// LIMITATION: in simulation, "eventually" means before simulation ends.
// If simulation ends with a pending request, no failure is flagged.
// Only formal verification can truly prove liveness.

// Bounded liveness (practical for simulation):
// "Every request must be granted within 16 cycles"
property request_granted_in_16;
    @(posedge clk) disable iff (!rst_n)
    $rose(req) |-> ##[1:16] gnt;
endproperty
assert property (request_granted_in_16)
    else $error("[ARB] Request not granted within 16 cycles");

// Stronger bounded liveness with additional checks:
// "Grant held for exactly 1 cycle after request"
property grant_pulse;
    @(posedge clk) disable iff (!rst_n)
    $rose(gnt) |=> !gnt;   // Grant is a single-cycle pulse
endproperty
assert property (grant_pulse)
    else $error("[ARB] Grant held for more than one cycle");
```

**Liveness in formal verification:**
- Formal tools support `##[0:$]` (unbounded) ranges.
- They prove that for ALL possible input sequences, the property eventually holds.
- Requires the formal tool to check fairness conditions (the clock always ticks, etc.).
- Bounded model checking (BMC) can check up to a finite depth.

---

### Q12. How do you write parameterised sequences and properties for reuse?

**Question:** Show how to create a library of reusable SVA sequences with parameters. Give an
example of a reusable handshake library.

**Answer:**

```systemverilog
// Reusable SVA package
package sva_lib;

    // Parameterised sequence: data stable for n cycles
    sequence data_stable_n (logic [31:0] sig, int unsigned n);
        sig [*n:n];  // sig equals itself for exactly n cycles (stable)
    endsequence

    // Reusable property: valid-ready handshake with bounded timeout
    // max_wait: maximum cycles between valid assertion and ready assertion
    property valid_ready_bounded (
        logic valid, ready,
        int unsigned max_wait
    );
        @(posedge clk) disable iff (!rst_n)
        valid |-> ##[0:max_wait] ready;
    endproperty

    // Reusable property: signal stays high for exactly n cycles then falls
    property pulse_width (logic sig, int unsigned n);
        @(posedge clk) disable iff (!rst_n)
        $rose(sig) |-> sig [*n] ##1 !sig;
    endproperty

    // Reusable property: no X or Z on a bus while enable is asserted
    property no_x_while_enabled (logic enable, logic [31:0] bus);
        @(posedge clk) disable iff (!rst_n)
        enable |-> !$isunknown(bus);
    endproperty

    // Reusable property: two-signal handshake (AXI-style)
    // "Once req asserted, ack must follow within max_wait cycles,
    //  and req must stay asserted until ack"
    property axi_handshake (logic req, ack, int unsigned max_wait);
        @(posedge clk) disable iff (!rst_n)
        $rose(req) |-> (req [*1:max_wait] ##0 (req && ack));
    endproperty

endpackage : sva_lib

// Using the library in a DUT assertion module
module dut_assertions
    import sva_lib::*;
(
    input logic clk,
    input logic rst_n,
    input logic awvalid,
    input logic awready,
    input logic [31:0] awaddr
);

    // Instantiate reusable handshake property
    assert property (valid_ready_bounded(awvalid, awready, 16))
        else $error("[DUT] AW handshake timeout");

    // Instantiate no-X property
    assert property (no_x_while_enabled(awvalid, awaddr))
        else $error("[DUT] AWADDR is X while AWVALID");

    // Instantiate the AXI handshake property
    assert property (axi_handshake(awvalid, awready, 8))
        else $error("[DUT] AWVALID dropped before AWREADY (within 8 cycles)");

endmodule
```

---

### Q13. What are the `$assertoff`, `$asserton`, `$assertkill` system tasks?

**Question:** Explain the assertion control tasks. When would you use each in a testbench?

**Answer:**

```systemverilog
// $assertoff(level, [module_path]): disable assertions
//   level 0: disable assertions and all threads
//   level 1: disable only new assertion threads (existing threads complete)
//   No path: disables in ALL modules
//   With path: disables only in the specified module and its hierarchy

// $asserton(level, [module_path]): re-enable assertions
// $assertkill(level, [module_path]): kill all active assertion threads

module tb ();
    initial begin
        // Phase 1: apply reset -- suppress all assertion activity
        $assertoff(0);          // Disable all assertions globally
        apply_reset();
        @(posedge rst_n);
        @(posedge clk);
        $asserton(0);           // Re-enable all assertions

        // Phase 2: normal operation -- assertions are active
        run_normal_test();

        // Phase 3: force an illegal state for error injection testing
        // Suppress specific module's assertions while we inject errors
        $assertoff(0, "tb.dut.fifo_block");   // Only this subhierarchy
        inject_error();
        @(posedge clk);
        $asserton(0, "tb.dut.fifo_block");
        verify_error_handling();

        // Phase 4: cleanup -- kill any pending assertion threads
        $assertkill(0);         // Clean termination
    end
endmodule
```

**Level parameter (first argument):**
- `0`: All assertions -- both in currently executing threads and newly starting ones.
- `1`: Future threads only -- currently executing threads run to completion.
- `2`+: Tool-specific levels (not standardised).

**Common use patterns:**
- Disable during reset: prevents false assertion failures from X-propagation.
- Disable during error injection: allows testing error-handling paths without assertion noise.
- Disable in specific modules: when a submodule's assertions are not relevant to the current test.

---

### Q14. How does SVA interact with clock domains and how do you handle multi-clock assertions?

**Question:** An assertion spans two different clock domains. How do you specify this?

**Answer:**

Concurrent assertions evaluate with respect to a single clock (the one specified in the assertion
or clocking block). For multi-clock assertions, you must choose one clock as the "sampling clock"
and synchronise signals from the other domain before asserting.

```systemverilog
// Approach 1: Use the receiving clock domain's clock
// Data from domain A is synchronised into domain B before the assertion
property data_arrives_in_domain_b;
    @(posedge clk_b) disable iff (!rst_b)
    // synced_data_from_a is a 2-FF synchronised version of data_a
    (req_b_synced) |-> ##[2:4] (data_b_valid && data_b == synced_data_from_a);
endproperty
assert property (data_arrives_in_domain_b);

// Approach 2: Multi-clock sequences (SystemVerilog 2012)
// Each step in a sequence can specify its own clock
sequence multi_clock_seq;
    @(posedge clk_a) req_a
    ##1
    @(posedge clk_b) ack_b;  // Each part uses its own clock
endsequence
// Note: multi-clock sequences have restricted operators (no ##[m:n] between different clocks)

// Approach 3: Assert on slower of the two clocks
// Use $stable() to ensure signal from fast domain has settled
property cdc_safe;
    @(posedge clk_slow) disable iff (!rst)
    // On every slow-clock edge, the fast-domain signal must be stable
    // (i.e., not in a metastability window -- guaranteed by 2-FF synchroniser)
    $stable(fast_signal_synced);
endproperty
assert property (cdc_safe);
```

**Best practice for multi-clock designs:**
1. Place assertions in the clock domain of the *consuming* module.
2. Reference synchronised (multi-FF) versions of cross-domain signals.
3. Use CDC tools (e.g., Mentor Questa CDC, Cadence JasperGold CDC) for formal CDC verification
   rather than SVA alone -- SVA has limited ability to reason about metastability.

---

## Quick Reference: Common Mistakes

| Mistake | Consequence | Fix |
|---------|-------------|-----|
| Missing `disable iff (!rst_n)` | False assertion failures during reset | Add `disable iff (!rst_n)` to all concurrent assertions |
| Using `|->` when `|=>` is needed | Off-by-one: checks wrong cycle | Draw a waveform; `|=>` = one cycle later |
| Confusing `$rose` with `$past` | Checking wrong edge or wrong cycle | `$rose(s)` = s just went to 1; `$past(s,1)` = s was true last cycle |
| `##[0:$]` in simulation | Liveness only checked at simulation end | Use bounded range `##[0:N]` for simulation |
| `assert property` without `else` | Failure logged with no context | Always add `else $error(...)` with signal values |
| Immediate assertion in wrong time slot | Race between assignment and check | Use deferred immediate assertion (`assert final`) |
| Assuming `assume` works in simulation | Most simulators treat `assume` like `assert` | `assume` is for formal; document intent clearly |
| `$isunknown` without `disable iff` | X during reset causes false failures | Guard with `disable iff (!rst_n)` |
