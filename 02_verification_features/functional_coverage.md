# Functional Coverage in SystemVerilog

## Overview

Functional coverage measures whether the verification environment has exercised the scenarios
specified in the testplan -- it is directly tied to design requirements. Unlike code coverage
(which measures which lines and branches were executed), functional coverage answers the question:
"Did we verify what we set out to verify?" It is the primary sign-off metric for modern functional
verification, and covergroup design is tested heavily in senior interviews.

---

## Fundamentals

### Q1. What is the difference between functional coverage and code coverage?

**Question:** Explain functional coverage and code coverage. Why is functional coverage more
important for verification sign-off?

**Answer:**

**Code coverage** is a structural metric -- it measures which HDL constructs were exercised during
simulation: statement coverage, branch coverage, expression coverage, FSM coverage. Tools compute
it automatically without any user annotation. 100% code coverage means every line was executed at
least once, but it says nothing about whether the *right* scenarios were exercised.

**Functional coverage** is a semantic metric -- it measures whether the behaviours specified in
the testplan have been observed. It requires explicit user-authored covergroups tied to design
requirements.

Example: An AXI memory controller has 4 burst types. 100% branch coverage means every `case` arm
was hit. But functional coverage can additionally require that:
- All burst types appeared with all priority levels (cross coverage).
- Back-to-back accesses to the same address occurred.
- A burst was interrupted by a reset.

Code coverage cannot distinguish these scenarios. A design could have 100% branch coverage with
no back-to-back tests and zero reset-during-burst tests.

**Sign-off hierarchy (typical industry practice):**
1. All assertions pass.
2. All functional coverage points at or above target (e.g., 95%).
3. Code coverage above threshold (e.g., 90% line, 85% FSM).
4. No regressions.

---

### Q2. How is a covergroup declared and instantiated?

**Question:** Show the full syntax for declaring a covergroup, including sampling events, and
demonstrate instantiation with constructor arguments.

**Answer:**

```systemverilog
// Covergroup declaration (at module, program, or class scope)
// The @(event) is the sampling trigger.
covergroup bus_access_cg @(posedge clk iff rst_n);

    // Cover point: which address region is accessed
    cp_addr : coverpoint addr {
        bins low_range  = {[32'h0000_0000 : 32'h0FFF_FFFF]};
        bins mid_range  = {[32'h1000_0000 : 32'h7FFF_FFFF]};
        bins high_range = {[32'h8000_0000 : 32'hFFFF_FFFF]};
    }

    // Cover point: operation type
    cp_op : coverpoint write_en {
        bins read_op  = {1'b0};
        bins write_op = {1'b1};
    }

endgroup

// Instantiation in a module or class
module tb ();
    logic clk, rst_n;
    logic [31:0] addr;
    logic write_en;

    // Simple instantiation (one instance)
    bus_access_cg cg_inst = new();

    // Covergroups can also be declared WITH constructor parameters
    covergroup parameterised_cg (int min_addr, int max_addr) @(posedge clk);
        cp_addr : coverpoint addr {
            bins valid_range = {[min_addr : max_addr]};
        }
    endgroup

    // Instantiate with specific parameters
    parameterised_cg low_mem_cg = new(0, 32'hFFF);
    parameterised_cg hi_mem_cg  = new(32'hF000, 32'hFFFF);

endmodule
```

**Sampling methods:**

| Method | Syntax | When used |
|--------|--------|-----------|
| Clock-triggered | `@(posedge clk)` | Most RTL coverage |
| Conditional clock | `@(posedge clk iff condition)` | Sample only when guard is true |
| Explicit sampling | `cg.sample()` | Software-driven, class-based coverage |
| Event-triggered | `@(my_event)` | Testbench events |

---

### Q3. What are bins and how do you define them?

**Question:** Explain automatic bins versus explicit bins. When should each be used?

**Answer:**

A **bin** is a bucket that collects samples of a coverpoint's values. Coverage is a percentage of
bins that received at least one sample.

```systemverilog
covergroup bin_demo_cg;

    // Automatic bins: one bin per value (dangerous for wide variables!)
    cp_auto : coverpoint small_var {
        bins each[] = {[0:7]};   // Creates 8 bins: bins[0]..bins[7]
    }

    // Named explicit bins: map ranges to meaningful names
    cp_named : coverpoint burst_len {
        bins single  = {8'd1};
        bins short   = {[8'd2  : 8'd4]};
        bins medium  = {[8'd5  : 8'd8]};
        bins long_b  = {[8'd9  : 8'd16]};
        // Any value > 16 falls into the default bin (not counted unless declared)
    }

    // Wildcard bins: match a pattern with don't-care bits ('b?')
    cp_wildcard : coverpoint opcode {
        wildcard bins alu_ops = {6'b00????};  // All opcodes with upper 2 bits = 00
        wildcard bins load    = {6'b01_00??};
        wildcard bins store   = {6'b01_01??};
    }

    // Transition bins: capture sequences of values
    cp_state_trans : coverpoint state {
        bins idle_to_run   = (IDLE   => RUN);
        bins run_to_done   = (RUN    => DONE);
        bins idle_to_error = (IDLE   => ERROR);
        bins multi_hop     = (IDLE   => RUN => DONE);  // 3-step sequence
    }

    // Illegal bins: flag impossible/forbidden values as errors
    cp_status : coverpoint status {
        bins valid_status = {[4'd0 : 4'd7]};
        illegal_bins      impossible = {[4'd8 : 4'd15]};
    }

    // Ignore bins: exclude uninteresting values from coverage calculation
    cp_priority : coverpoint priority {
        ignore_bins reserved = {2'd3};  // Value 3 is reserved: exclude from 100% target
        bins normal          = {2'd0, 2'd1, 2'd2};
    }

endgroup
```

**Key distinctions:**

| Bin type | Effect on coverage | Error on hit? |
|----------|--------------------|---------------|
| `bins` | Hit counts toward coverage | No |
| `illegal_bins` | NOT counted; simulation error when hit | Yes |
| `ignore_bins` | NOT counted; no error | No |

---

### Q4. How does cross coverage work and how do you manage bin explosion?

**Question:** Explain `cross`. A 4-state cover point crossed with a 3-state cover point creates 12
cross bins. How does this scale and how do you control it?

**Answer:**

`cross` creates a coverpoint for every combination of bins from two or more cover points.

```systemverilog
covergroup transaction_cg;

    cp_type : coverpoint txn_type {
        bins read   = {2'd0};
        bins write  = {2'd1};
        bins fetch  = {2'd2};
        bins snoop  = {2'd3};
    }

    cp_prio : coverpoint priority {
        bins low    = {2'd0};
        bins med    = {2'd1};
        bins high   = {2'd2};
    }

    // Full cross: 4 * 3 = 12 bins
    // <type,prio> <read,low>, <read,med>, <read,high>,
    //             <write,low>, ..., <snoop,high>
    cx_type_prio : cross cp_type, cp_prio;

    cp_region : coverpoint addr_region {
        bins r0 = {2'd0};
        bins r1 = {2'd1};
        bins r2 = {2'd2};
        bins r3 = {2'd3};
    }

    // Selective cross: only interesting combinations
    cx_write_region : cross cp_type, cp_region {
        // Include only write transactions to all regions
        bins write_to_any_region = binsof(cp_type.write);
        // Ignore all other type/region combinations for this cross
        ignore_bins others =
            binsof(cp_type.read)  ||
            binsof(cp_type.fetch) ||
            binsof(cp_type.snoop);
    }

    // Explicit cross bins: specify only the combinations that matter
    cx_priority_region : cross cp_prio, cp_region {
        bins high_prio_any_region = binsof(cp_prio.high);
        bins any_prio_critical_region = binsof(cp_region.r3);
        // All other combinations -> ignored
        ignore_bins uninteresting = !binsof(cp_prio.high) && !binsof(cp_region.r3);
    }

endgroup
```

**Controlling bin explosion:**

| Strategy | Example | When to use |
|----------|---------|-------------|
| Ignore bins on cross | `ignore_bins i = binsof(cp.a) && binsof(cp.b)` | Exclude forbidden combos |
| Partial cross via binsof | `bins x = binsof(cp.high_prio)` | Only high-priority is interesting |
| Separate covergroups | One for type+prio, another for region+burst | Independent concerns |
| Aggregate bins | Group many values into fewer bins before crossing | Reduce cross dimensionality |

---

### Q5. What are covergroup options and how do coverage goals differ from bin hit counts?

**Question:** Explain `option.goal`, `option.weight`, `option.at_least`, and `type_option.merge_instances`.

**Answer:**

```systemverilog
covergroup per_agent_cg (int agent_id) @(posedge clk);

    // Instance-level options
    option.comment    = $sformatf("Coverage for agent %0d", agent_id);
    option.weight     = 2;      // This covergroup counts double in overall coverage
    option.goal       = 90;     // Target is 90%, not 100% (for hard-to-reach corners)
    option.at_least   = 5;      // Each bin must be hit at least 5 times (not just once)
    option.auto_bin_max = 16;   // Cap automatic bin creation at 16 bins

    cp_addr : coverpoint addr {
        option.goal    = 80;    // Per-coverpoint goal override
        option.weight  = 3;     // This coverpoint is more important
        bins valid = {[0 : 32'hFFFF]};
    }

    cp_data : coverpoint data {
        option.at_least = 10;   // Per-coverpoint at_least override
        bins nz = {[1:$]};
    }

endgroup

// Type options apply to ALL instances of the covergroup
covergroup shared_cg @(posedge clk);
    type_option.merge_instances = 1;  // Merge all instance data for reporting
    type_option.weight          = 1;
    cp_state : coverpoint state;
endgroup
```

**Key options summary:**

| Option | Scope | Effect |
|--------|-------|--------|
| `option.goal` | Group or point | Coverage target (%) for this element |
| `option.weight` | Group or point | Relative contribution to parent aggregate |
| `option.at_least` | Group or point | Minimum hits per bin to count as covered |
| `option.auto_bin_max` | Group | Max auto-created bins per coverpoint |
| `type_option.merge_instances` | Group type | All instances merged in report |
| `type_option.weight` | Group type | Weight in top-level aggregation |

---

## Intermediate

### Q6. How do you build a class-based coverage model for UVM testbenches?

**Question:** Show how to create a coverage collector class that samples from an analysis port in
a UVM testbench.

**Answer:**

```systemverilog
// Transaction type (also used by scoreboard)
class axi_txn extends uvm_sequence_item;
    `uvm_object_utils(axi_txn)

    logic [31:0] addr;
    logic [63:0] data;
    logic        write;
    logic [1:0]  burst;
    logic [7:0]  burst_len;
    logic [2:0]  size;

    function new(string name = "axi_txn"); super.new(name); endfunction
endclass


// Coverage collector: subscribes to monitor via analysis port
class axi_coverage extends uvm_subscriber #(axi_txn);
    `uvm_component_utils(axi_coverage)

    // The covergroup is declared inside the class
    // 'ref' variables connect to local fields sampled in write()
    axi_txn curr_txn;

    covergroup axi_cg;

        cp_write : coverpoint curr_txn.write {
            bins read_op  = {1'b0};
            bins write_op = {1'b1};
        }

        cp_burst : coverpoint curr_txn.burst {
            bins fixed = {2'b00};
            bins incr  = {2'b01};
            bins wrap  = {2'b10};
            illegal_bins reserved = {2'b11};
        }

        cp_burst_len : coverpoint curr_txn.burst_len {
            bins single      = {8'd0};          // AXI: len=0 means 1 beat
            bins short_burst = {[8'd1 : 8'd3]};
            bins med_burst   = {[8'd4 : 8'd15]};
            bins long_burst  = {[8'd16 : 8'd255]};
        }

        cp_addr_region : coverpoint curr_txn.addr[31:28] {
            bins region_0 = {4'h0};
            bins region_1 = {4'h1};
            bins region_f = {4'hF};
            bins others   = default;
        }

        // Cross: burst type vs length
        cx_burst_len : cross cp_burst, cp_burst_len {
            // WRAP bursts with single beat are legal but unusual -- highlight them
            bins wrap_single = binsof(cp_burst.wrap) && binsof(cp_burst_len.single);
        }

        // Cross: operation vs address region
        cx_op_region : cross cp_write, cp_addr_region;

    endgroup : axi_cg

    function new(string name, uvm_component parent);
        super.new(name, parent);
        axi_cg = new();   // Construct the covergroup
    endfunction

    // Called by the analysis port whenever the monitor writes a transaction
    function void write(axi_txn t);
        curr_txn = t;    // Update the local reference
        axi_cg.sample(); // Sample all cover points
    endfunction

    function void report_phase(uvm_phase phase);
        super.report_phase(phase);
        `uvm_info("COV", $sformatf("AXI coverage: %.2f%%",
                  axi_cg.get_inst_coverage()), UVM_LOW)
    endfunction

endclass : axi_coverage


// In the environment, connect monitor to coverage collector:
// monitor.ap.connect(coverage.analysis_export);
```

---

### Q7. What are transition bins and when would you use them?

**Question:** Explain transition coverage. Write a covergroup that verifies a state machine
visits all required state sequences.

**Answer:**

Transition bins capture sequences of *consecutive* values. They are essential for verifying that
a state machine or protocol follows the correct sequences, not just visits individual states.

```systemverilog
typedef enum logic [2:0] {
    IDLE    = 3'd0,
    ARBITRATE = 3'd1,
    GRANT   = 3'd2,
    XFER    = 3'd3,
    WAIT    = 3'd4,
    DONE    = 3'd5,
    ERROR   = 3'd6
} bus_state_t;

covergroup bus_fsm_cg @(posedge clk iff !rst);

    cp_state : coverpoint current_state {
        // All states must be visited
        bins idle      = {IDLE};
        bins arbitrate = {ARBITRATE};
        bins grant     = {GRANT};
        bins xfer      = {XFER};
        bins wait_s    = {WAIT};
        bins done      = {DONE};
        bins error     = {ERROR};
    }

    cp_transitions : coverpoint current_state {
        // Legal 2-step transitions
        bins idle_to_arb   = (IDLE      => ARBITRATE);
        bins arb_to_grant  = (ARBITRATE => GRANT);
        bins grant_to_xfer = (GRANT     => XFER);
        bins xfer_to_done  = (XFER      => DONE);
        bins xfer_to_wait  = (XFER      => WAIT);
        bins wait_to_xfer  = (WAIT      => XFER);    // Retry
        bins done_to_idle  = (DONE      => IDLE);
        bins any_to_error  = (IDLE, ARBITRATE, GRANT, XFER, WAIT => ERROR);
        bins error_to_idle = (ERROR     => IDLE);

        // 3-step sequences (back-to-back transfers with wait)
        bins xfer_wait_xfer = (XFER => WAIT => XFER);

        // Repeated wait (back-pressure scenario)
        bins wait_wait      = (WAIT => WAIT);
    }

    // Illegal transitions: these should NEVER occur
    cp_illegal : coverpoint current_state {
        illegal_bins skip_arb  = (IDLE => GRANT);    // Must go through ARBITRATE
        illegal_bins skip_done = (XFER => IDLE);     // Must go through DONE
    }

endgroup
```

**When transition bins are critical:**
- Protocol compliance: the handshake must follow a specific sequence.
- State machine stress: verify that the FSM can enter and exit every state multiple times.
- Safety properties: certain state sequences must never occur (use `illegal_bins`).

---

### Q8. How do you measure and interpret coverage results? What is coverage closure?

**Question:** Explain the coverage closure process. What actions do you take when a bin is
uncovered?

**Answer:**

Coverage closure is the process of iterating verification until all coverage targets are met.

**Typical closure workflow:**

1. **Run regression:** Execute all tests. Merge coverage databases.
2. **Identify uncovered bins:** Use the simulator's coverage report to find bins at 0%.
3. **Root-cause analysis:**
   - Is the bin reachable? (Could the design ever produce this scenario?)
   - Is the testplan wrong? (Should this scenario even be required?)
   - Is the stimulus insufficient? (Needs a new test or constraint tweak?)
4. **Action:**
   - If unreachable and correctly excluded: add to `ignore_bins`.
   - If a real scenario not yet tested: write a directed test or add constraints.
   - If testplan error: update testplan and covergroup together.
5. **Re-run and re-measure.**

```systemverilog
// Example: checking coverage in a report_phase
class env extends uvm_env;

    function void report_phase(uvm_phase phase);
        real cov = $get_coverage();
        `uvm_info("ENV", $sformatf("Overall coverage: %.2f%%", cov), UVM_LOW)

        // Per-group check
        if (my_cg.get_inst_coverage() < 90.0) begin
            `uvm_warning("COV", $sformatf(
                "Coverage below target: %.2f%% (target 90%%)",
                my_cg.get_inst_coverage()))
        end
    endfunction

endclass
```

**Interpreting specific cases:**

| Situation | Action |
|-----------|--------|
| Bin at 0%, scenario is valid | Add directed test or update constraints |
| Bin at 0%, scenario is impossible | Move to `ignore_bins` after design review |
| Cross bin at 0%, individual bins covered | Scenario may need specific ordering -- add a directed test |
| `illegal_bins` triggered | Simulation error -- fix DUT or stimulus |
| Coverage plateaus below target | Review constraint weights; add scenario-specific sequences |

---

### Q9. What is the `$get_coverage` system function and how do you read coverage from within simulation?

**Question:** Show how to read coverage data during and after simulation. What other coverage query
functions exist?

**Answer:**

```systemverilog
covergroup my_cg @(posedge clk);
    cp_a : coverpoint a;
    cp_b : coverpoint b;
    cx   : cross cp_a, cp_b;
endgroup

module tb ();
    my_cg cg_inst = new();

    initial begin
        // After some simulation...

        // 1. Overall design coverage (across all covergroups)
        real overall = $get_coverage();
        $display("Design coverage: %.2f%%", overall);

        // 2. Per-instance coverage
        real inst_cov = cg_inst.get_inst_coverage();
        $display("Instance coverage: %.2f%%", inst_cov);

        // 3. Per-coverpoint coverage (via option query -- tool-dependent)
        // Most tools: use coverage report file rather than run-time query

        // 4. Conditional: stop simulation if coverage is high enough
        while (cg_inst.get_inst_coverage() < 95.0) begin
            // Generate more stimulus...
            @(posedge clk);
        end
        $display("Coverage target reached: %.2f%%", cg_inst.get_inst_coverage());
    end

endmodule
```

**Coverage query API:**

| Function | Returns |
|----------|---------|
| `$get_coverage()` | Overall design coverage (all groups, type-level) |
| `cg.get_coverage()` | Type-level coverage (all instances merged) |
| `cg.get_inst_coverage()` | Per-instance coverage |
| `cg_inst.start()` | Enable sampling for this instance |
| `cg_inst.stop()` | Disable sampling for this instance |

**Coverage-driven verification loop (pseudo-code):**

```systemverilog
// CDV loop: keep running until coverage target met or max iterations reached
task run_until_covered(real target, int max_iters);
    for (int i = 0; i < max_iters; i++) begin
        run_random_sequence();
        if ($get_coverage() >= target) begin
            $display("Coverage reached %.2f%% in %0d iterations", target, i+1);
            return;
        end
    end
    $warning("Coverage %.2f%% below target %.2f%% after %0d iterations",
             $get_coverage(), target, max_iters);
endtask
```

---

## Advanced

### Q10. How do you implement coverage for a protocol with variable-length transactions?

**Question:** The DUT processes AXI bursts of 1 to 16 beats. Design a covergroup that captures
coverage for burst length, and also captures per-beat data patterns during a burst.

**Answer:**

```systemverilog
class axi_burst_cov;

    // Coverage group for burst-level attributes (sampled once per burst)
    covergroup burst_level_cg with function sample(
        logic [1:0]  burst_type,
        logic [3:0]  burst_len,   // 0=1 beat, 15=16 beats
        logic [31:0] start_addr
    );
        cp_len : coverpoint burst_len {
            bins single       = {4'd0};
            bins two_beat     = {4'd1};
            bins four_beat    = {4'd3};
            bins eight_beat   = {4'd7};
            bins sixteen_beat = {4'd15};
            bins other        = default;
        }

        cp_burst : coverpoint burst_type {
            bins fixed = {2'd0};
            bins incr  = {2'd1};
            bins wrap  = {2'd2};
            illegal_bins reserved = {2'd3};
        }

        cp_addr_aligned : coverpoint start_addr[3:0] {
            bins aligned_16 = {4'h0};      // 16-byte aligned
            bins aligned_4  = {4'h4, 4'h8, 4'hC};  // Word-aligned, not 16-byte
            bins unaligned  = default;
        }

        cx_burst_len : cross cp_burst, cp_len;

    endgroup : burst_level_cg

    // Coverage group for beat-level data patterns (sampled once per beat)
    covergroup beat_level_cg with function sample(
        logic [63:0] data,
        logic [7:0]  strobe,
        logic        last
    );
        cp_strobe : coverpoint strobe {
            bins full_word   = {8'hFF};    // All bytes valid
            bins lower_word  = {8'h0F};    // Lower 4 bytes only
            bins upper_word  = {8'hF0};    // Upper 4 bytes only
            bins single_byte = {8'h01, 8'h02, 8'h04, 8'h08,
                                8'h10, 8'h20, 8'h40, 8'h80};
            bins others      = default;
        }

        cp_data_pattern : coverpoint {data[63:32] == data[31:0]} {
            bins upper_eq_lower = {1'b1};    // Pattern repeat
            bins unique_halves  = {1'b0};
        }

        cp_last_beat : coverpoint last {
            bins final_beat    = {1'b1};
            bins mid_beat      = {1'b0};
        }

        cx_last_strobe : cross cp_last_beat, cp_strobe {
            // Final beat with partial strobe -- important corner case
            bins final_partial = binsof(cp_last_beat.final_beat) &&
                                 !binsof(cp_strobe.full_word);
        }

    endgroup : beat_level_cg

    burst_level_cg burst_cg;
    beat_level_cg  beat_cg;

    function new();
        burst_cg = new();
        beat_cg  = new();
    endfunction

    // Called at start of burst
    function void sample_burst(
        logic [1:0] b_type, logic [3:0] b_len, logic [31:0] addr
    );
        burst_cg.sample(b_type, b_len, addr);
    endfunction

    // Called for each beat
    function void sample_beat(logic [63:0] data, logic [7:0] strobe, logic last);
        beat_cg.sample(data, strobe, last);
    endfunction

    function real get_coverage();
        return (burst_cg.get_inst_coverage() + beat_cg.get_inst_coverage()) / 2.0;
    endfunction

endclass
```

The `with function sample(...)` syntax allows covergroups to be sampled with explicit arguments
rather than referencing variables by name in the scope. This is essential for class-based coverage
models where the covergroup must sample data passed as function arguments.

---

### Q11. How do you prevent coverage from being collected during reset or initialisation?

**Question:** Show three different approaches to conditionally suppress coverage sampling.

**Answer:**

```systemverilog
// Approach 1: iff guard in the sampling event
covergroup guarded_cg @(posedge clk iff (rst_n && !init_phase));
    cp_data : coverpoint data;
endgroup

// Approach 2: start()/stop() in the testbench
class tb_env;
    guarded_cg cg;

    task run();
        cg.stop();  // Disable at start

        // Apply reset
        reset();

        // Enable after reset
        cg.start();

        // Now run tests -- coverage is active
        run_tests();
    endtask
endclass

// Approach 3: Explicit sample with guard in write()
class monitored_coverage extends uvm_subscriber #(my_txn);

    covergroup my_cg;
        cp_x : coverpoint curr.x;
    endgroup

    my_txn curr;
    bit    coverge_enabled = 0;

    function void write(my_txn t);
        if (!coverage_enabled) return;  // Suppress during init
        curr = t;
        my_cg.sample();
    endfunction

    function void enable_coverage();  coverage_enabled = 1; endfunction
    function void disable_coverage(); coverage_enabled = 0; endfunction

endclass
```

**Best practice:** Use the `iff` guard (Approach 1) for reset suppression because it is
declarative and requires no procedural calls. Use `start()`/`stop()` (Approach 2) for longer
phases (e.g., a specific test phase where coverage is not meaningful).

---

### Q12. How do you handle coverage for a design with multiple instances of the same IP?

**Question:** An SoC has 4 identical AXI agents. How do you ensure each agent's coverage is
tracked independently while also tracking aggregate coverage?

**Answer:**

```systemverilog
// Agent-specific covergroup: instantiated once per agent
class per_agent_cov;

    int agent_id;

    covergroup agent_cg (int id);
        option.comment = $sformatf("Agent %0d coverage", id);

        // type_option.merge_instances = 0: keep instances separate
        // (default: separate; set to 1 to merge for aggregate)

        cp_op : coverpoint op {
            bins read  = {OP_READ};
            bins write = {OP_WRITE};
        }
        cp_addr : coverpoint addr[15:12];  // 16 regions
    endgroup

    function new(int id);
        agent_id = id;
        agent_cg = new(id);
    endfunction

endclass

// Aggregate covergroup: merges all instances
// Declare with type_option.merge_instances = 1
// so that the TYPE-level coverage merges all per-agent instances
covergroup aggregate_cg @(posedge clk);
    type_option.merge_instances = 1;  // All instances merge in the type report

    cp_op   : coverpoint op;
    cp_addr : coverpoint addr[15:12];
endgroup

// In the testbench:
per_agent_cov agents[4];
aggregate_cg  agg_cg_instances[4];

initial begin
    foreach (agents[i]) begin
        agents[i] = new(i);
        agg_cg_instances[i] = new();
    end

    // After simulation:
    // Per-agent: agents[i].agent_cg.get_inst_coverage() for agent i
    // Aggregate: aggregate_cg::get_coverage() -- merged across all 4 instances
end
```

**`merge_instances` semantics:**
- `= 0` (default): Each instance is tracked independently. The type-level coverage is the average
  of all instances.
- `= 1`: All instances share one pool of bins. A bin is covered if ANY instance hit it. The
  type-level coverage is the union.

For per-agent sign-off, use `merge_instances = 0` so every agent must independently hit all bins.
For design-level aggregation ("was this scenario ever seen anywhere?"), use `merge_instances = 1`.

---

### Q13. What is the `with function sample` covergroup and why is it preferred in class-based testbenches?

**Question:** Explain covergroups with explicit `sample()` function signatures versus implicit
variable sampling. Show when each is appropriate.

**Answer:**

```systemverilog
// IMPLICIT sampling: covergroup references variables in surrounding scope
// Fine for module-level covergroups, fragile for classes
class bad_cov;
    logic [7:0] last_data;  // Coverage variable updated before calling sample()

    covergroup implicit_cg @(posedge clk);
        cp : coverpoint last_data;  // Captures last_data at the clock edge
    endgroup

    function void update(logic [7:0] d);
        last_data = d;        // Must be set BEFORE the clock edge
        // Timing is tricky: when does the clock edge fire?
    endfunction
endclass

// EXPLICIT sampling: covergroup accepts arguments to sample()
// Preferred for class-based models -- no scope aliasing issues
class good_cov;

    covergroup explicit_cg with function sample(
        logic [7:0]  data,
        logic [1:0]  op,
        logic [31:0] addr
    );
        cp_data : coverpoint data {
            bins zero    = {8'd0};
            bins max_val = {8'hFF};
            bins mid     = {[8'd1 : 8'hFE]};
        }
        cp_op : coverpoint op;
        cx    : cross cp_data, cp_op;
    endgroup

    function new();
        explicit_cg = new();
    endfunction

    // Called from monitor's write() method
    function void collect(logic [7:0] d, logic [1:0] o, logic [31:0] a);
        explicit_cg.sample(d, o, a);  // Clean, explicit, no scope issues
    endfunction

endclass
```

**Why explicit sampling is preferred for class-based coverage:**
1. No reliance on variable scope at sampling time.
2. The covergroup can be instantiated in different contexts without binding to specific nets.
3. Arguments are directly passed -- the timing of `sample()` calls is under the caller's control.
4. Easier to understand: the inputs to coverage are clearly stated in the `sample()` signature.

---

### Q14. How do you write a coverage report and use it for coverage closure in a CI/CD flow?

**Question:** Describe the workflow for merging coverage databases from multiple parallel regressions
and checking against coverage targets in an automated flow.

**Answer:**

```
Coverage Database Merge Flow:

  Test 1 (seed A)  -->  ucdb_1.vdb
  Test 2 (seed B)  -->  ucdb_2.vdb     -->  [urg/vcover merge] --> merged.vdb --> report
  Test 3 (seed C)  -->  ucdb_3.vdb
  Directed Test D  -->  ucdb_d.vdb
```

**Tool commands (Questa / VCS examples):**

```bash
# Questa: merge all session databases
vcover merge -out merged.ucdb run1.ucdb run2.ucdb run3.ucdb directed.ucdb

# Questa: generate HTML report
vcover report -details -html -output coverage_report merged.ucdb

# VCS (URG): merge and report
urg -dir simv.vdb run1.vdb run2.vdb -report merge_report -format both

# Check overall coverage programmatically
# (inside regression script, Python example):
# coverage_pct = parse_report("merge_report/dashboard.html")
# assert coverage_pct >= 90.0, f"Coverage {coverage_pct}% below target 90%"
```

**Automated closure checklist (embed in CI pipeline):**

```
1. Run N regression seeds in parallel
2. Merge all .ucdb / .vdb files
3. Parse merged report:
   a. Top-level coverage >= TARGET% (e.g., 95%)
   b. No coverpoint below POINT_TARGET% (e.g., 80%)
   c. No illegal_bins were triggered (assertion check)
   d. All must-hit bins were hit (from a "must-cover" list)
4. If below target: auto-generate seeds and re-run until target met
5. Publish report as CI artefact; fail CI if targets not met
```

---

## Quick Reference: Common Mistakes

| Mistake | Consequence | Fix |
|---------|-------------|-----|
| Coverpoint on a 32-bit variable with auto bins | Billions of bins, tool crash or freeze | Use explicit named bins with ranges |
| Cross of many coverpoints without filtering | Exponential bin count, low hit rate | Use `ignore_bins` or `binsof` to filter |
| Not checking `illegal_bins` violations | Hidden protocol errors not caught | Monitor simulator errors during regression |
| Sampling during reset | False coverage; bins hit in reset state | Add `iff (rst_n)` guard or use `stop()` |
| `option.at_least` = 1 (default) | Single-hit bins may be lucky, not reliable | Set `at_least` >= 3 for meaningful coverage |
| Forgetting `super.report_phase()` in UVM | Coverage stats not printed | Always call `super.report_phase(phase)` |
| Covergroup in a class without `new()` | Null handle; `sample()` crashes | Construct covergroup in class `new()` |
| `merge_instances = 1` when per-instance sign-off needed | Merged bins hide per-agent gaps | Leave default (`= 0`) for per-agent tracking |
