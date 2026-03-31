# always_ff, always_comb, and always_latch in SystemVerilog

## Overview

SystemVerilog replaces the general-purpose Verilog `always` block with three specialised variants
that communicate design intent to simulators, synthesisers, and lint tools. Understanding their
precise semantics -- including automatic sensitivity lists, synthesis implications, and the
`unique`/`priority` modifiers -- is essential for every RTL interview.

---

## Fundamentals

### Q1. What is the difference between `always_ff`, `always_comb`, and `always_latch`?

**Question:** Explain the three specialised always blocks and when to use each.

**Answer:**

| Block          | Intent           | Sensitivity List   | Reset Needed | Synthesises to      |
|----------------|------------------|--------------------|--------------|---------------------|
| `always_ff`    | Sequential logic | Clock edge + reset | Yes          | Flip-flops          |
| `always_comb`  | Combinational    | Automatic          | No           | Combinational gates  |
| `always_latch` | Latch            | Automatic          | Optional     | Level-sensitive latch|

```systemverilog
// SEQUENTIAL: always_ff requires at least one edge trigger
// Simulator ERRORS if no edge in sensitivity list
always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n)
        q <= '0;          // synchronous or async reset
    else
        q <= d;
end

// COMBINATIONAL: always_comb has automatic sensitivity list
// Simulator re-evaluates whenever ANY input to the block changes
// Synthesiser/linter ERRORS if outputs are not fully assigned
always_comb begin
    y = a & b;            // if a or b changes, block re-executes
    z = a | c;
end

// LATCH: always_latch is like always_comb but latch inference is intentional
// Simulator re-evaluates on any input change; latch holds when enable=0
always_latch begin
    if (latch_en)
        q = d;            // no else: q holds its value when latch_en=0
end
```

**Critical difference from Verilog `always`:**
- `always_ff` enforces that you have an edge-triggered sensitivity list (compile error otherwise).
- `always_comb` automatically builds the sensitivity list from all signals read inside the block.
  With plain `always @(*)`, missing a signal is a simulation/synthesis mismatch bug; `always_comb`
  eliminates this class of error.
- `always_latch` explicitly signals latch intent to tools, preventing spurious "unintentional latch"
  lint warnings.

---

### Q2. What does "automatic sensitivity list" mean for `always_comb`?

**Question:** Explain how `always_comb` builds its sensitivity list automatically. What signals
are included and how does this prevent simulation/synthesis mismatches?

**Answer:**

`always_comb` analyses the block statically and adds every signal that is READ (but not driven)
within the block to the sensitivity list. This analysis recurses into function calls.

```systemverilog
// This always_comb is equivalent to:
// always @(sel, a, b, c) begin ... end
always_comb begin
    case (sel)          // sel is read -> in sensitivity list
        2'b00: y = a;  // a is read -> in list
        2'b01: y = b;  // b is read -> in list
        2'b10: y = c;  // c is read -> in list
        default: y = '0;
    endcase
end

// Function calls: signals read inside the function are also included
function automatic logic [7:0] compute(logic [7:0] x, logic [7:0] y);
    return x + y;
endfunction

logic [7:0] p, q, result;
always_comb begin
    result = compute(p, q); // p and q are added to sensitivity list
end

// TRAP: always_comb also executes once at time 0 (before any events)
// to initialise outputs. This catches values that depend on initial state.

// Common mistake with Verilog always @(*):
// always @(*) begin
//     if (a) y = b;
//     // If a=0, y is never assigned --> latch inferred
//     // always_comb would flag this as incomplete assignment
// end

// always_comb EQUIVALENT (correct):
always_comb begin
    y = '0;          // default assignment prevents latch
    if (a) y = b;
end
```

**Simulation/synthesis mismatch prevention:** In Verilog, `always @(*)` builds the sensitivity
list at time 0 and only includes signals present in the initial evaluation. If a signal is only
read inside an `if` branch that is not taken at time 0, it may be missing from the list.
`always_comb` performs static analysis and includes all potentially-read signals.

---

### Q3. Why should you never use a plain `always` block for RTL in SystemVerilog?

**Question:** What problems does `always` have that the specialised variants solve? Is `always`
ever acceptable in SystemVerilog RTL?

**Answer:**

Plain `always` is a simulation construct with no implied design intent. Its problems:

```systemverilog
// PROBLEM 1: Wrong sensitivity list (simulation/synthesis mismatch)
always @(a, b) begin  // forgot 'c' in sensitivity list
    y = a & b & c;    // synthesis uses all inputs; sim only triggers on a or b change
end

// PROBLEM 2: Accidental latch (no warning without always_latch)
always @(*) begin
    if (enable)
        q = d;        // no else: synthesiser infers latch; easy to miss
end

// PROBLEM 3: Accidental FF with wrong clock
always @(posedge clk) begin
    q = d;            // BLOCKING assign in always_ff -- leads to race conditions
end

// SystemVerilog solutions:
always_comb begin
    y = a & b & c;    // c is automatically in sensitivity list
end

always_latch begin    // explicitly declares latch intent
    if (enable)
        q = d;
end

always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) q <= '0;
    else        q <= d;  // NON-BLOCKING is enforced by convention (tool may warn)
end
```

**When is plain `always` acceptable in SystemVerilog?**
- Clock generation in testbenches: `always #5 clk = ~clk;`
- Mixed sensitivity in non-synthesisable simulation code
- Legacy code maintenance

**Rule of thumb:** In synthesisable RTL, always use `always_ff`, `always_comb`, or `always_latch`.
Reserve plain `always` for testbench simulation code.

---

### Q4. What are the rules for blocking vs. non-blocking assignments in always blocks?

**Question:** Why must you use non-blocking assignments (`<=`) in `always_ff` and blocking
assignments (`=`) in `always_comb`? What goes wrong if you mix them?

**Answer:**

```systemverilog
// CORRECT: non-blocking in sequential logic
always_ff @(posedge clk) begin
    a <= b;  // a gets b's value at end of time step
    b <= c;  // b gets c's value at end of time step
    // Result: a gets old-b, b gets old-c (flip-flop behaviour)
end

// WRONG: blocking in sequential logic -- creates combinational path/race
always_ff @(posedge clk) begin
    a = b;   // a immediately = new-b
    b = c;   // b immediately = c
    // Result: a = c (not old-b!) -- completely wrong behaviour
end

// CORRECT: blocking in combinational logic
always_comb begin
    tmp = a & b;  // tmp is immediately updated
    y   = tmp | c; // y uses the updated tmp -- correct (combinational chain)
end

// WRONG: non-blocking in combinational logic -- creates 0-time oscillation
// and incorrect simulation results
always_comb begin
    tmp <= a & b;   // tmp scheduled to update "later" in same time step
    y   <= tmp | c; // y reads STALE tmp -- simulation race
end
```

**The underlying reason:**
- Non-blocking assignments (`<=`): the RHS is evaluated immediately, but the LHS update is
  scheduled for the end of the current time step. All flip-flops update simultaneously -- correct
  for RTL.
- Blocking assignments (`=`): the RHS is evaluated and LHS updated before moving to the next
  statement -- correct for combinational logic where intermediate values need to propagate.

**Lint rule:** All assignments in `always_ff` should be non-blocking; all assignments in
`always_comb` should be blocking. Mixing causes simulation/synthesis mismatches and is flagged
by all major lint tools.

---

### Q5. What is a `final` block? How does it differ from `initial`?

**Question:** Explain the `final` block and its intended use.

**Answer:**

```systemverilog
// initial: executes at simulation time 0, can consume simulation time
initial begin
    $display("[%0t] Simulation starting", $time);
    // ... setup code ...
end

// final: executes at the END of simulation (after $finish), zero time
// Cannot use timing controls (@, #, wait)
// Guaranteed to execute after all initial/always blocks have completed

final begin
    // Report coverage
    $display("=== Simulation Complete ===");
    $display("Total transactions: %0d", txn_count);
    if (error_count > 0)
        $display("FAILED: %0d errors", error_count);
    else
        $display("PASSED");
    // Write coverage data to a file
    $fclose(log_file);
end
```

**Key properties of `final`:**
1. Executes exactly once at simulation end (when `$finish` is called).
2. Cannot contain timing controls (`@`, `#`, `wait`).
3. Cannot call tasks that consume simulation time.
4. Multiple `final` blocks in a design execute in unspecified order (like `initial` blocks).
5. Even if `$finish` is called inside an `initial`, the `final` block runs.

**Use cases:** Coverage summary reporting, closing log files, printing pass/fail status,
cleanup of C resources via DPI-C.

---

## Intermediate

### Q6. What does `unique case` mean and how does it differ from `case`?

**Question:** Explain `unique case`, `priority case`, and plain `case` -- what do they guarantee
for synthesis and simulation?

**Answer:**

```systemverilog
logic [1:0] sel;
logic [7:0] y;

// PLAIN case: no guarantees about overlap or completeness
// Missing branches infer latches (combinational) or hold state (sequential)
case (sel)
    2'b00: y = 8'hAA;
    2'b01: y = 8'hBB;
    // 2'b10 and 2'b11 missing -- latch inferred for y!
endcase

// UNIQUE case: TWO guarantees:
// 1. Mutually exclusive: only one branch can be true (no overlapping conditions)
// 2. Complete: all possible values are covered (synthesis: no latch)
// Simulation: runtime error if more than one branch matches OR no branch matches
unique case (sel)
    2'b00: y = 8'hAA;
    2'b01: y = 8'hBB;
    2'b10: y = 8'hCC;
    2'b11: y = 8'hDD;
endcase // all 4 combinations covered -- no latch, no overlap

// PRIORITY case: ONE guarantee:
// Ordered: if multiple branches could match, the FIRST matching one is used
// Simulation: no error if multiple branches match (first wins)
// Synthesis: priority encoder (not balanced logic)
priority case (1'b1)
    (a == b): y = 8'h01; // checked first, highest priority
    (a >  b): y = 8'h02;
    default:  y = 8'h00;
endcase

// UNIQUE0 (SV-2012): like unique but no error if no branch matches
// (useful when default is intentionally omitted for don't-care optimisation)
unique0 case (sel)
    2'b00: y = 8'hAA;
    2'b01: y = 8'hBB;
    // 2'b10, 2'b11 are don't-care -- synthesiser can use for optimisation
endcase
```

**Synthesis implications:**
- `unique case`: synthesiser generates balanced logic (no priority encoder).
- `priority case`: synthesiser generates a priority encoder (more area, but sometimes needed).
- Both eliminate latch inference for variables assigned in the case.

**Common interview trap:** `unique if` (not `unique case`) also exists and has the same
exclusivity guarantee for if-else chains.

---

### Q7. How does `unique if` work? Show a coding example with synthesis implications.

**Question:** Explain `unique if` and `priority if`. When would you use each?

**Answer:**

```systemverilog
// PRIORITY if: Standard if-else (implicit priority, first branch wins)
// No special keyword needed -- default behaviour
if (a)      y = 8'h01; // highest priority
else if (b) y = 8'h02;
else if (c) y = 8'h03;
else        y = 8'h00;
// Synthesis: priority encoder (chain of muxes, longer critical path)

// UNIQUE if: all conditions are mutually exclusive
// Simulation: error if more than one condition is true simultaneously
// Synthesis: parallel logic (balanced tree, shorter critical path)
unique if      (sel == 2'b00) y = 8'hAA;
else unique if (sel == 2'b01) y = 8'hBB;
else unique if (sel == 2'b10) y = 8'hCC;
else                          y = 8'hDD;

// Practical example: one-hot decode (guaranteed mutually exclusive)
logic [3:0] one_hot;
logic [1:0] decoded;

unique if      (one_hot == 4'b0001) decoded = 2'b00;
else unique if (one_hot == 4'b0010) decoded = 2'b01;
else unique if (one_hot == 4'b0100) decoded = 2'b10;
else unique if (one_hot == 4'b1000) decoded = 2'b11;
else                                decoded = 2'bXX; // simulation assertion

// UNIQUE0 if: like unique, but no error if no condition is true
unique0 if     (one_hot[0]) decoded = 2'b00;
else unique0 if(one_hot[1]) decoded = 2'b01;
else unique0 if(one_hot[2]) decoded = 2'b10;
else unique0 if(one_hot[3]) decoded = 2'b11;
```

**When to use each:**
- `unique if`: one-hot decodes, state machines with known exclusivity.
- `priority if`: when explicit priority ordering is part of the design (interrupt controllers,
  arbiters).
- Default (plain `if-else`): when conditions may not be exclusive and no performance optimization
  is needed.

---

### Q8. How do you avoid unintentional latch inference in `always_comb`?

**Question:** Describe three patterns that cause latch inference and the corresponding fixes.

**Answer:**

```systemverilog
// PATTERN 1: Incomplete case (missing branches)
// BAD -- latch for y when sel==2'b10
always_comb begin
    case (sel)
        2'b00: y = a;
        2'b01: y = b;
        // 2'b10, 2'b11: y holds previous value --> LATCH
    endcase
end

// FIX 1a: Add default
always_comb begin
    case (sel)
        2'b00: y = a;
        2'b01: y = b;
        default: y = '0; // explicit default eliminates latch
    endcase
end

// FIX 1b: Default assignment at top of block
always_comb begin
    y = '0;  // default: eliminates all latch inference
    case (sel)
        2'b00: y = a;
        2'b01: y = b;
        // remaining cases: y stays '0 (from default assignment)
    endcase
end

// PATTERN 2: Incomplete if-else (missing else)
// BAD
always_comb begin
    if (enable)
        q = d;   // when enable=0, q must hold --> LATCH
end

// FIX
always_comb begin
    q = '0;      // default: q=0 when enable=0
    if (enable)
        q = d;
end

// PATTERN 3: Output not assigned in all branches
// BAD: z is assigned in the first branch but not in the second
always_comb begin
    if (sel) begin
        y = a;
        z = b;
    end else begin
        y = c;
        // z not assigned --> LATCH for z
    end
end

// FIX: Default assignments cover all outputs
always_comb begin
    y = '0;
    z = '0;
    if (sel) begin
        y = a;
        z = b;
    end else begin
        y = c;
        // z stays '0 from default
    end
end
```

**Tool behavior:** `always_comb` causes tools to WARN or ERROR on latch inference, unlike plain
`always` which silently infers a latch. This makes bugs much more visible.

---

### Q9. Explain the simulation semantics of `always_ff` at time 0.

**Question:** What happens to signals in an `always_ff` block at simulation time 0? How does
the reset mechanism work during initialisation?

**Answer:**

```systemverilog
module reset_demo (
    input  logic clk,
    input  logic rst_n,
    input  logic [7:0] d,
    output logic [7:0] q
);
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            q <= 8'h00;
        else
            q <= d;
    end
endmodule

// At simulation time 0:
// - clk = X (4-state), rst_n = X (4-state)
// - q = X (uninitialised)
// - The always_ff block does NOT execute (waiting for an edge event)

// At time 1 (typically): testbench drives rst_n = 0 (negedge transition from X->0)
// - negedge rst_n event occurs (X to 0 IS a negedge transition in 4-state sim)
// - always_ff executes: !rst_n = !0 = 1 -> q <= 8'h00
// - q is now 8'h00

// Note: if testbench initially drives rst_n = 1 (no negedge ever from X->1?):
// X to 1 is NOT a negedge event, so the reset block may NOT fire!
// This is a common gotcha -- always start rst_n=0, then release to 1

// Testbench correct reset sequence:
initial begin
    rst_n = 1'b0;        // drive reset FIRST
    #100;
    @(posedge clk);      // wait for clock
    #1;
    rst_n = 1'b1;        // release reset
end
```

**The X-to-0 negedge issue:** In a 4-state simulator, a transition from X to 0 IS treated as a
negedge. So if `rst_n` is initialised to X and then immediately driven to 0 in an `initial` block,
the `negedge rst_n` sensitivity will fire and reset the flip-flops. In a 2-state simulator, this
does not apply.

---

### Q10. What is a `program` block and how does it differ from a `module`?

**Question:** Explain the purpose of `program` blocks in SystemVerilog testbenches and the
two-region simulation scheduling difference from modules.

**Answer:**

```systemverilog
// MODULE: executes in the Active region
// Can create races with DUT signals on the same clock edge
module bad_testbench;
    logic clk = 0;
    always #5 clk = ~clk;
    logic dut_out;

    initial begin
        // This drives at the same simulation time as the DUT
        // May see old or new DUT values -- race condition
        @(posedge clk);
        $display("dut_out = %b", dut_out); // may be X or race
    end
endmodule

// PROGRAM: executes in the Reactive region (after Active+NBA regions)
// Testbench code runs AFTER all RTL has settled for that time step
// Eliminates race conditions between testbench and DUT
program correct_testbench (
    input  logic clk,
    input  logic dut_out,
    output logic stim
);
    initial begin
        @(posedge clk);
        // Now in Reactive region: DUT outputs have already settled
        $display("dut_out = %b", dut_out); // guaranteed stable value

        #1; // drive 1ns later (or use clocking block)
        stim = 1'b1;
    end
endprogram
```

**Key differences:**
1. **Scheduling region:** Module always blocks run in the Active/NBA region; program initial blocks
   run in the Reactive region (after all module always blocks for that time step).
2. **Automatic variables:** All variables in a program block are automatic by default.
3. **Termination:** When all initial blocks in a program complete, `$finish` is automatically
   called. In a module, simulation continues until explicitly terminated.
4. **No always blocks:** Programs cannot contain `always` blocks (they are not intended for
   hardware modelling).

**Modern usage:** With UVM and class-based testbenches, `program` blocks are less common. The
clocking block mechanism within interfaces provides the same race-free sampling at the module
level. Many UVM testbenches omit programs entirely.

---

## Advanced

### Q11. How does `always_comb` handle function calls with global variable reads?

**Question:** If an `always_comb` calls a function that reads a global signal not in the block's
port list, is that global signal added to the sensitivity list?

**Answer:**

```systemverilog
logic global_en;   // module-level signal
logic [7:0] a, b, result;

function automatic logic [7:0] masked_add(logic [7:0] x, logic [7:0] y);
    if (global_en)       // reads global_en -- NOT a parameter
        return x + y;
    else
        return '0;
endfunction

// always_comb analyses statically:
// - x, y are parameters (driven from a, b -- in sensitivity list)
// - global_en is a non-local read --> IS added to sensitivity list
always_comb begin
    result = masked_add(a, b); // sensitivity: a, b, AND global_en
end
// If global_en changes, always_comb re-evaluates -- correct behaviour

// WARNING: This static analysis works for automatic functions
// For static functions with static local variables, the analysis
// may not correctly track all dependencies -- another reason to
// always use 'automatic' for functions in always_comb blocks
```

**Interview insight:** This is an often-overlooked feature. The automatic sensitivity analysis of
`always_comb` recursively includes all signals read within called functions, including global
signals. This is another advantage over `always @(*)` where the analysis only covers the top-level
block, not function internals.

---

### Q12. Show how to implement a Gray-code counter using `always_ff` and `always_comb`.

**Question:** Implement a 4-bit Gray code counter that increments on each clock cycle. Use
`always_ff` for state storage and `always_comb` for the next-state logic.

**Answer:**

```systemverilog
module gray_counter #(parameter int WIDTH = 4) (
    input  logic                clk,
    input  logic                rst_n,
    output logic [WIDTH-1:0]    gray_out
);
    logic [WIDTH-1:0] binary_count;   // internal binary counter
    logic [WIDTH-1:0] next_binary;
    logic [WIDTH-1:0] next_gray;

    // Sequential: store binary count
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            binary_count <= '0;
        else
            binary_count <= next_binary;
    end

    // Combinational: next binary value
    always_comb begin
        next_binary = binary_count + 1'b1;
    end

    // Combinational: binary to Gray conversion
    // Gray[i] = Binary[i] XOR Binary[i+1]
    // Gray[MSB] = Binary[MSB]
    always_comb begin
        next_gray = next_binary ^ (next_binary >> 1);
    end

    assign gray_out = binary_count ^ (binary_count >> 1);

endmodule

// Testbench
module tb_gray_counter;
    logic       clk = 0;
    logic       rst_n;
    logic [3:0] gray;

    always #5 clk = ~clk;

    gray_counter #(.WIDTH(4)) dut (
        .clk     (clk),
        .rst_n   (rst_n),
        .gray_out(gray)
    );

    // Verify: consecutive Gray codes differ by exactly 1 bit
    logic [3:0] prev_gray;
    always_ff @(posedge clk) begin
        if (rst_n) begin
            assert ($countones(gray ^ prev_gray) <= 1)
                else $error("Gray code error: %b -> %b", prev_gray, gray);
            prev_gray <= gray;
        end
    end

    initial begin
        rst_n = 0; repeat(2) @(posedge clk); rst_n = 1;
        repeat(20) @(posedge clk);
        $finish;
    end
endmodule
```

---

### Q13. How do `always_ff` sensitivity lists handle asynchronous reset vs. synchronous reset?

**Question:** What is the difference in `always_ff` sensitivity lists for async vs. sync reset?
What are the synthesis and simulation implications of each?

**Answer:**

```systemverilog
// ASYNCHRONOUS RESET: reset signal is in sensitivity list
// Flip-flop resets immediately when rst_n goes low (independent of clock)
always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n)
        q <= '0;       // executes immediately on negedge rst_n
    else
        q <= d;
end
// Synthesis: SET/RESET pin of the flip-flop is connected directly
// Silicon: flip-flop can be reset between clock edges

// SYNCHRONOUS RESET: only clock is in sensitivity list
// Flip-flop only resets on the clock edge when rst_n is low
always_ff @(posedge clk) begin
    if (!rst_n)
        q <= '0;       // only checked on posedge clk
    else
        q <= d;
end
// Synthesis: reset is MUXed into the D input
// Silicon: reset is sampled with the clock -- may require one extra cycle

// ASYNC RESET, SYNC RELEASE (best practice):
// Asynchronous assert, synchronous de-assert
// Prevents metastability when releasing reset asynchronously
logic rst_n_sync1, rst_n_sync2;
always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        rst_n_sync1 <= 1'b0;
        rst_n_sync2 <= 1'b0;
    end else begin
        rst_n_sync1 <= 1'b1;
        rst_n_sync2 <= rst_n_sync1; // two-stage synchroniser
    end
end
// rst_n_sync2 is the synchronised, safe reset for the rest of the design
```

**Trade-offs:**
- Async reset: immediate reset (no clock needed), common in ASIC standard cells.
- Sync reset: easier timing closure (reset is just a data input), simpler CDC handling.
- FPGA: synchronous reset is often preferred (LUT-based FFs may not have async reset).
- ASIC: asynchronous reset is common for reset-sequencing and low-power applications.

---

### Q14. What is the interaction between `unique case` and X values in 4-state simulation?

**Question:** A `unique case` selector has value X at simulation start. What happens? How does this
interact with reset verification?

**Answer:**

```systemverilog
typedef enum logic [1:0] { IDLE=0, RUN=1, DONE=2, ERR=3 } state_t;
state_t state;

always_comb begin
    unique case (state)
        IDLE: next = RUN;
        RUN:  next = DONE;
        DONE: next = IDLE;
        ERR:  next = ERR;
    endcase
end
// Before reset: state = 2'bXX
// The case expression is X -- no branch matches a known value
// unique case: emits a WARNING because no branch matched (unique violation)
// next = X (propagates X)

// With 'default' branch:
always_comb begin
    unique case (state)
        IDLE: next = RUN;
        RUN:  next = DONE;
        DONE: next = IDLE;
        ERR:  next = ERR;
        default: next = ERR; // handles X/other -- but now unique is redundant
    endcase
end
// Now: X matches 'default', next = ERR (no unique violation warning)
// BUT: the 'unique' guarantee is weakened because default handles non-unique cases
```

**Interview insight:** Using `unique case` without a `default` in an FSM is a deliberate choice:
- In simulation, an X state will cause a `unique case` violation warning -- catching missing
  reset or illegal state encoding.
- In synthesis, the "no default" tells the synthesiser all cases are covered and it can optimise
  freely (don't-care for illegal encodings).
- This is the recommended pattern for synthesisable FSMs: `unique case` + no default = correct
  synthesis optimisation + simulation X-detection.

---

### Q15. How does `always_comb` interact with function calls that have output arguments?

**Question:** Can you call a function with output or inout arguments inside `always_comb`?
What are the rules?

**Answer:**

```systemverilog
// Functions in SV can have output/inout arguments
function automatic void compute_both(
    input  logic [7:0] a, b,
    output logic [7:0] sum, diff
);
    sum  = a + b;
    diff = a - b;
endfunction

logic [7:0] x, y, s, d;

// LEGAL: calling function with output args in always_comb
always_comb begin
    compute_both(x, y, s, d); // s and d are outputs from function
    // x and y are in the sensitivity list
    // s and d are DRIVEN by this always_comb block
end

// CAUTION: the function's output arguments drive signals in the always_comb context
// If s or d is driven from ANOTHER block too, you get a multi-driver conflict

// TASKS cannot be called from always_comb (tasks can consume time)
// This is a compile error:
// always_comb begin
//     my_task(x, y); // ERROR: tasks not allowed in functions/always_comb
// end

// VOID functions (zero-time, no timing controls) CAN be called:
function automatic void log_signal(logic [7:0] val);
    $display("[COMB] value = %0h", val);
endfunction

always_comb begin
    s = x + y;
    log_signal(s); // legal: void function with no return, no timing control
end
```

**Rule summary:**
- Functions (not tasks) can be called from `always_comb`.
- Functions must not contain timing controls (`@`, `#`, `wait`).
- Output arguments of functions are driven as if directly assigned in the `always_comb` block.
- All signals read inside the function (including global signals) are added to the sensitivity list.

---

### Q16. Explain the simulation scheduling regions relevant to `always` blocks.

**Question:** Describe the simulation scheduling algorithm (Active, NBA, Reactive regions) and how
it determines when always blocks execute.

**Answer:**

SystemVerilog defines a set of scheduling regions that execute in order within each simulation
time step:

```
For each simulation time step:
1. PREPONED region   -- sample values (SVA clocking blocks, coverage)
2. ACTIVE region     -- evaluate RHS of blocking assignments and continuous assigns
                     -- execute $display and other immediate system tasks
3. INACTIVE region   -- zero-delay (#0) blocking assignments
4. NBA region        -- update LHS of non-blocking assignments (<=)
5. OBSERVED region   -- evaluate concurrent assertions (SVA)
6. REACTIVE region   -- program block initial blocks execute
                     -- testbench code in programs
7. RE-ACTIVE region  -- like Active but for programs
8. POSTPONED region  -- $strobe, $monitor outputs
```

```systemverilog
// always_comb executes in ACTIVE region
// When a is updated (Active), always_comb re-evaluates in Active

// always_ff executes:
// - RHS evaluated in ACTIVE region
// - LHS (flip-flop) updated in NBA region (after all RHS evaluations)
// This is why all FFs can read each other's OLD values:
always_ff @(posedge clk) begin
    a <= b; // RHS 'b' sampled in Active; 'a' updated in NBA
    b <= a; // RHS 'a' sampled in Active (OLD value); 'b' updated in NBA
    // After NBA: a=old_b, b=old_a -- correct swap!
end

// If using blocking assigns (WRONG):
always_ff @(posedge clk) begin
    a = b; // a updated immediately in Active -- a now = new_b
    b = a; // b = new_b (not old_a!) -- WRONG!
end
```

**Practical implication:** The NBA region is what makes non-blocking assignments work correctly
for RTL. Understanding this is essential for debugging simulation races and understanding why
`<=` is required in `always_ff`.
