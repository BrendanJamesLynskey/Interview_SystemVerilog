# UVM Architecture and Component Hierarchy

## Overview

The Universal Verification Methodology (UVM) is a standardised SystemVerilog library and
methodology for building scalable, reusable testbenches. It defines a component hierarchy, a
phased execution model, factory-based object creation, a configuration database, and TLM-based
communication. UVM architecture questions appear in every senior verification interview.

---

## Fundamentals

### Q1. What are the two base classes in UVM and what is the fundamental difference between them?

**Question:** Explain the difference between `uvm_component` and `uvm_object`. Give examples of
which classes derive from each.

**Answer:**

`uvm_component` is the base class for all *structural* elements of the testbench -- things that
persist for the lifetime of the simulation and have a fixed position in the component hierarchy.
Components have a parent-child relationship (the "component tree"), participate in phased
execution, and are created with `create("name", parent)`.

`uvm_object` is the base class for all *data* objects -- things that are created, passed around,
and discarded during simulation. Objects do not have a persistent hierarchy position, do not
participate in phases (directly), and are typically created with `create("name")` (no parent).

| Feature | `uvm_component` | `uvm_object` |
|---------|----------------|--------------|
| Hierarchy | Yes (parent-child) | No |
| Phases | Yes (build, connect, run...) | No |
| Lifespan | Entire simulation | Until garbage collected |
| Factory creation | `type_id::create("name", parent)` | `type_id::create("name")` |
| Examples | env, agent, driver, monitor, scoreboard | sequence_item, sequence, transaction, config object |

```systemverilog
// Component: lives in the hierarchy, has phases
class my_driver extends uvm_driver #(my_item);
    `uvm_component_utils(my_driver)  // Register with factory

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    task run_phase(uvm_phase phase);
        // Executes over time
        forever begin
            seq_item_port.get_next_item(req);
            drive(req);
            seq_item_port.item_done();
        end
    endtask
endclass

// Object: transient data, no hierarchy position
class my_item extends uvm_sequence_item;
    `uvm_object_utils(my_item)  // Register with factory

    rand logic [31:0] addr;
    rand logic [31:0] data;

    function new(string name = "my_item");
        super.new(name);
    endfunction
endclass
```

---

### Q2. Describe the standard UVM testbench hierarchy.

**Question:** Draw the typical component tree for a UVM testbench with a single active agent.
Explain the role of each component.

**Answer:**

```
uvm_test  (top-level test, selects scenario)
  └── uvm_env  (environment, wires up all agents and scoreboards)
        ├── my_agent  (reusable agent: encapsulates protocol stimulus and observation)
        │     ├── my_driver      (drives DUT interface, consumes sequence items)
        │     ├── my_sequencer   (arbitrates between sequences, feeds driver)
        │     └── my_monitor     (passively observes DUT, writes to analysis port)
        ├── ref_model  (golden reference model, optional component)
        └── my_scoreboard  (compares expected vs. actual transactions)
```

**Component roles:**

- **`uvm_test`:** The testcase. Creates and configures the environment. Starts sequences. Manages
  the top-level objection to control simulation lifetime.

- **`uvm_env`:** Container for all agents, scoreboards, and reference models. Wires up analysis
  port connections in `connect_phase`. Typically one env per DUT.

- **`uvm_agent`:** Reusable bundle for a single protocol interface. Active agents have driver +
  sequencer + monitor. Passive agents have monitor only. The `is_active` field controls this.

- **`uvm_driver`:** Converts abstract sequence items into cycle-accurate signal toggling on the
  virtual interface. Implements the `get_next_item() / item_done()` protocol.

- **`uvm_sequencer`:** Queues sequence items from one or more sequences and provides them to the
  driver on demand. Handles priority-based arbitration when multiple sequences are active.

- **`uvm_monitor`:** Passively observes DUT signals (no driving). Reconstructs abstract
  transactions and broadcasts them via an `uvm_analysis_port` to scoreboards and coverage
  collectors.

- **`uvm_scoreboard`:** Receives transactions from monitors, compares actual behaviour against
  expected (from a reference model or predicted from stimulus), and reports errors.

---

### Q3. What are UVM phases and in what order do they execute?

**Question:** List all UVM phases in order. Distinguish the build phases from the run-time phases.
Explain why the separation matters.

**Answer:**

UVM phases execute in a specific order. All components at the same level of the hierarchy complete
a phase before the next phase starts (synchronised across the hierarchy).

**Build phases (zero simulation time, function-based):**

| Phase | Purpose |
|-------|---------|
| `build_phase` | Instantiate all child components using the factory |
| `connect_phase` | Connect ports and exports; pass virtual interfaces |
| `end_of_elaboration_phase` | Final configuration; print hierarchy |
| `start_of_simulation_phase` | Print banners; initialise simulation state |

**Run-time phase (executes over simulation time, task-based):**

| Phase | Purpose |
|-------|---------|
| `run_phase` | Main execution: drive stimulus, monitor DUT |

**Cleanup phases (zero simulation time, function-based):**

| Phase | Purpose |
|-------|---------|
| `extract_phase` | Extract results from monitors and scoreboards |
| `check_phase` | Perform final checks (e.g., all expected items received) |
| `report_phase` | Print final coverage and pass/fail status |
| `final_phase` | Post-simulation cleanup |

**Why separation matters:**
- `build_phase` runs parent before child: a parent creates its children, which then create their
  children. This guarantees the hierarchy is built top-down.
- `connect_phase` runs after all components exist: both ends of a TLM port connection must exist
  before `connect()` is called.
- `run_phase` starts simultaneously in all components: all drivers, monitors, and scoreboards
  begin their run tasks concurrently.
- Cleanup phases ensure all components have a chance to report before simulation ends.

```systemverilog
class my_env extends uvm_env;
    `uvm_component_utils(my_env)

    my_agent      agent;
    my_scoreboard sb;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    // build_phase: instantiate children (parent before child)
    function void build_phase(uvm_phase phase);
        super.build_phase(phase);  // ALWAYS call super first
        agent = my_agent::type_id::create("agent", this);
        sb    = my_scoreboard::type_id::create("sb",    this);
    endfunction

    // connect_phase: wire up TLM ports
    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        agent.monitor.ap.connect(sb.analysis_export);
    endfunction

    function void end_of_elaboration_phase(uvm_phase phase);
        super.end_of_elaboration_phase(phase);
        uvm_top.print_topology();  // Print the component tree
    endfunction

endclass
```

---

### Q4. What are phase objections and how do they control simulation lifetime?

**Question:** Explain `phase.raise_objection()` and `phase.drop_objection()`. What happens if
no objections are raised?

**Answer:**

An **objection** is a mechanism that prevents a phase from completing. The `run_phase` continues
executing as long as at least one component has an outstanding objection. When all objections are
dropped, the phase completes and the simulation moves to the next phase.

```systemverilog
class my_test extends uvm_test;
    `uvm_component_utils(my_test)

    my_env env;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        env = my_env::type_id::create("env", this);
    endfunction

    task run_phase(uvm_phase phase);
        my_sequence seq;

        // RAISE: prevent run_phase from completing prematurely
        phase.raise_objection(this, "Starting main sequence");

        seq = my_sequence::type_id::create("seq");
        seq.start(env.agent.sequencer);   // Sequence runs to completion

        // Optional: wait for DUT to drain / become idle
        #100ns;

        // DROP: allow run_phase to complete
        phase.drop_objection(this, "Main sequence complete");
    endtask

endclass
```

**What happens if no objection is raised:**
- If `run_phase` contains no `raise_objection`, the phase immediately proceeds to the next phase.
- In UVM 1.2, the default behaviour is that `run_phase` has an implicit mechanism, but best
  practice is always to raise and drop objections explicitly in the test.

**Common patterns:**

```systemverilog
// Pattern 1: Raise/drop in the test (most common)
task run_phase(uvm_phase phase);
    phase.raise_objection(this);
    run_all_sequences();
    phase.drop_objection(this);
endtask

// Pattern 2: Raise during sequence execution (for multi-sequence tests)
// The sequence base class has start_phase and kill_phase hooks:
task body();
    // Sequences can set the phase:
    starting_phase.raise_objection(this);
    // ... execute items ...
    starting_phase.drop_objection(this);
endtask

// Pattern 3: Drain time -- wait N cycles after sequences complete
task run_phase(uvm_phase phase);
    phase.raise_objection(this);
    seq.start(sequencer);
    #(1000 * CLK_PERIOD);  // Drain: let DUT process remaining items
    phase.drop_objection(this);
endtask
```

---

### Q5. What is the difference between `build_phase` running top-down and `connect_phase` being bottom-up?

**Question:** Why does `build_phase` execute parent-before-child, while `connect_phase` is
often described as child-before-parent? Show an example of why this matters.

**Answer:**

`build_phase` runs **top-down** (parent before child): this is because a parent must create its
children before those children can create their own children. If child phases ran first, the
children would not exist yet.

`connect_phase` runs **bottom-up** by convention (though the UVM standard executes it leaf-first):
a leaf component's ports must exist before a parent can connect them. In practice, most `connect_phase`
implementations work correctly regardless of order because all components are already built.

```systemverilog
// Build order (top-down):
// 1. my_test::build_phase  -> creates env
// 2. my_env::build_phase   -> creates agent, scoreboard
// 3. my_agent::build_phase -> creates driver, sequencer, monitor

class my_agent extends uvm_agent;
    my_driver      driver;
    my_sequencer   sequencer;
    my_monitor     monitor;

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        // By the time we get here, the parent (env) has already called build_phase
        // We create our children now:
        driver    = my_driver::type_id::create("driver",    this);
        sequencer = my_sequencer::type_id::create("sequencer", this);
        monitor   = my_monitor::type_id::create("monitor",  this);
    endfunction

    // Connect phase: sequencer connects to driver here (within the agent)
    // The parent env connects monitor.ap to scoreboard in env::connect_phase
    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        driver.seq_item_port.connect(sequencer.seq_item_export);
        // Note: this connection works regardless of phase ordering because
        // both driver and sequencer exist (built in build_phase)
    endfunction

endclass

class my_env extends uvm_env;
    my_agent      agent;
    my_scoreboard sb;

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        // This connection is in the parent but references the child's port
        // Works because all build_phases have completed before connect_phase begins
        agent.monitor.ap.connect(sb.analysis_export);
    endfunction
endclass
```

---

## Intermediate

### Q6. What is a TLM port and how does the analysis port pattern work?

**Question:** Explain the difference between `uvm_blocking_put_port`, `uvm_analysis_port`, and
`uvm_analysis_imp`. How do you connect a monitor to multiple subscribers?

**Answer:**

TLM (Transaction-Level Modelling) ports define how components communicate transactions. The
analysis port is the most commonly used pattern in UVM.

**Port types:**

| Type | Direction | Blocking | Multiple connections |
|------|-----------|----------|---------------------|
| `uvm_blocking_put_port` | Initiator pushes to target | Yes | 1:1 |
| `uvm_nonblocking_put_port` | Initiator pushes, no wait | No | 1:1 |
| `uvm_analysis_port` | Broadcast (fire-and-forget) | No | 1:N |
| `uvm_analysis_imp` | Receives analysis broadcasts | N/A | Connected to port |
| `uvm_analysis_fifo` | Buffers analysis transactions | N/A | Multiple consumers |

```systemverilog
// MONITOR: broadcasts observed transactions to all subscribers
class my_monitor extends uvm_monitor;
    `uvm_component_utils(my_monitor)

    // Analysis port: can connect to N subscribers simultaneously
    uvm_analysis_port #(my_item) ap;

    function new(string name, uvm_component parent);
        super.new(name, parent);
        ap = new("ap", this);  // Construct the port
    endfunction

    task run_phase(uvm_phase phase);
        my_item txn;
        forever begin
            txn = my_item::type_id::create("txn");
            collect_transaction(txn);          // Fill transaction from interface
            ap.write(txn);                     // Broadcast to all connected subscribers
        end
    endtask
endclass

// SCOREBOARD: receives transactions via analysis import
class my_scoreboard extends uvm_scoreboard;
    `uvm_component_utils(my_scoreboard)

    // imp: the receiving end of an analysis connection
    uvm_analysis_imp #(my_item, my_scoreboard) analysis_export;

    function new(string name, uvm_component parent);
        super.new(name, parent);
        analysis_export = new("analysis_export", this);
    endfunction

    // Called automatically when the monitor calls ap.write(txn)
    function void write(my_item txn);
        check_transaction(txn);
    endfunction
endclass

// COVERAGE: also receives the same broadcast
class my_coverage extends uvm_subscriber #(my_item);
    `uvm_component_utils(my_coverage)

    // uvm_subscriber automatically provides analysis_export
    function void write(my_item txn);
        sample_coverage(txn);
    endfunction
endclass

// ENVIRONMENT: connects monitor to multiple subscribers
class my_env extends uvm_env;
    my_agent    agent;
    my_scoreboard sb;
    my_coverage   cov;

    function void connect_phase(uvm_phase phase);
        agent.monitor.ap.connect(sb.analysis_export);   // Monitor -> Scoreboard
        agent.monitor.ap.connect(cov.analysis_export);  // Monitor -> Coverage
        // The analysis port broadcasts to BOTH simultaneously
    endfunction
endclass
```

---

### Q7. What is the `is_active` field in `uvm_agent` and when do you use a passive agent?

**Question:** Explain `UVM_ACTIVE` vs `UVM_PASSIVE`. In what scenario would you configure an
agent as passive?

**Answer:**

The `is_active` field of `uvm_agent` (type `uvm_active_passive_enum`) controls whether the agent
drives stimulus:

- `UVM_ACTIVE` (default): The agent has a driver and sequencer in addition to the monitor. It
  generates and drives stimulus onto the DUT interface.
- `UVM_PASSIVE`: The agent only has a monitor. It observes the interface but does not drive
  anything. No driver or sequencer is instantiated.

```systemverilog
class my_agent extends uvm_agent;
    `uvm_component_utils(my_agent)

    my_driver     driver;
    my_sequencer  sequencer;
    my_monitor    monitor;

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);

        // Monitor is ALWAYS created (active or passive)
        monitor = my_monitor::type_id::create("monitor", this);

        // Driver and sequencer are only created in active mode
        if (get_is_active() == UVM_ACTIVE) begin
            driver    = my_driver::type_id::create("driver",    this);
            sequencer = my_sequencer::type_id::create("sequencer", this);
        end
    endfunction

    function void connect_phase(uvm_phase phase);
        if (get_is_active() == UVM_ACTIVE) begin
            driver.seq_item_port.connect(sequencer.seq_item_export);
        end
    endfunction

endclass

// Configure active/passive via config DB in the test:
class chip_test extends uvm_test;
    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        // Set the AXI master agent active (it drives stimulus)
        uvm_config_db #(uvm_active_passive_enum)::set(
            this, "env.axi_master_agent", "is_active", UVM_ACTIVE);
        // Set the AXI slave agent passive (it only observes)
        uvm_config_db #(uvm_active_passive_enum)::set(
            this, "env.axi_slave_agent", "is_active", UVM_PASSIVE);
    endfunction
endclass
```

**When to use a passive agent:**
1. Observing a DUT interface that is driven by another DUT (e.g., monitoring an internal bus
   between two IP blocks in an SoC).
2. Protocol checking without stimulus (bind an SVA module + passive agent to a specific interface).
3. Regression reuse: the same agent IP can be used as active in a component-level testbench and
   as passive in a chip-level testbench.

---

### Q8. How does `uvm_top` relate to the component hierarchy?

**Question:** What is `uvm_top` and what role does it play?

**Answer:**

`uvm_top` is a singleton instance of `uvm_root`, the implicit root of the UVM component hierarchy.
All user-created components are children (directly or indirectly) of `uvm_top`. You never
instantiate `uvm_top` explicitly -- it is created automatically by the UVM library.

```systemverilog
// uvm_top provides:
// 1. Root of the component hierarchy (all components are children)
// 2. Phase execution controller (runs build, connect, run phases for all components)
// 3. Global timeout
// 4. Reporting (uvm_top.set_report_verbosity_level_hier())

module top_tb;
    // The UVM test is started by:
    initial run_test("my_test_name");  // Tells uvm_top to instantiate this test

    // uvm_top automatically:
    // 1. Creates the test via the factory
    // 2. Starts the phase execution engine
    // 3. Monitors objections for run_phase
    // 4. Calls report_phase when all objections dropped
endmodule

// Accessing uvm_top:
class my_env extends uvm_env;
    function void end_of_elaboration_phase(uvm_phase phase);
        // Print the full component hierarchy
        uvm_top.print_topology();

        // Set verbosity for all components below this env
        set_report_verbosity_level_hier(UVM_MEDIUM);

        // Set global timeout (simulation error if run_phase takes longer)
        uvm_top.set_timeout(10ms, 1);
    endfunction
endclass
```

---

### Q9. What is a virtual interface and how is it passed to UVM components?

**Question:** Why can't a virtual interface be a class member by default? Show the standard pattern
for passing virtual interfaces from the top-level module to deep components.

**Answer:**

An interface is a static construct (it is part of the design hierarchy). A class is a dynamic
construct (created on the heap). A class cannot directly hold an interface instance as a member
because interfaces exist at elaboration time, not at run time.

The solution is a **virtual interface handle**: a class member that is a reference (pointer) to
an interface. Virtual interfaces are legal class members and can be passed through the `config_db`.

```systemverilog
// 1. Interface definition (in design hierarchy)
interface my_bus_if (input logic clk);
    logic [31:0] data;
    logic        valid;
    logic        ready;
endinterface

// 2. Top-level module: creates interface and passes it to UVM via config_db
module tb_top;
    logic clk = 0;
    always #5ns clk = ~clk;

    // Interface instance (in module hierarchy, not class hierarchy)
    my_bus_if bus_if (.clk(clk));

    // DUT connection
    my_dut dut (.bus(bus_if));

    // Pass the interface to the UVM world BEFORE run_test
    initial begin
        uvm_config_db #(virtual my_bus_if)::set(
            null,        // Context: null = from outside UVM hierarchy
            "uvm_test_top.env.agent",  // Path to the target component
            "vif",                     // Config key
            bus_if                     // The actual interface instance
        );
        run_test("my_test");
    end
endmodule

// 3. Agent: retrieves the virtual interface
class my_agent extends uvm_agent;
    virtual my_bus_if vif;

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db #(virtual my_bus_if)::get(
                this, "", "vif", vif))
            `uvm_fatal("NOVIF", "Virtual interface not found in config_db")
    endfunction
endclass

// 4. Driver: uses the virtual interface (received from agent via config_db or direct assignment)
class my_driver extends uvm_driver #(my_item);
    virtual my_bus_if vif;

    // Best practice: driver gets vif from config_db independently,
    // or agent passes it directly via a local connection after build.
    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db #(virtual my_bus_if)::get(this, "", "vif", vif))
            `uvm_fatal("NOVIF", "Driver: virtual interface not found")
    endfunction
endclass
```

---

## Advanced

### Q10. Describe the full UVM phase execution model including sub-phases.

**Question:** What are run-time sub-phases? When would you use them instead of `run_phase`?

**Answer:**

UVM defines 12 run-time sub-phases within `run_phase`, each running concurrently across all
components that implement them:

```
run_phase (umbrella)
├── pre_reset_phase
├── reset_phase         <- Apply reset, hold DUT in reset
├── post_reset_phase
├── pre_configure_phase
├── configure_phase     <- Write configuration registers
├── post_configure_phase
├── pre_main_phase
├── main_phase          <- Main stimulus generation
├── post_main_phase
├── pre_shutdown_phase
├── shutdown_phase      <- Drain transactions, clean up
└── post_shutdown_phase
```

**Rules:**
- All sub-phases of `run_phase` execute concurrently across all components.
- Each sub-phase completes when all objections to it are dropped.
- Sub-phases execute in order: `reset_phase` completes before `configure_phase` starts.
- Components can participate in any subset of sub-phases.

```systemverilog
class my_driver extends uvm_driver #(my_item);

    // Participate in reset_phase specifically
    task reset_phase(uvm_phase phase);
        phase.raise_objection(this);
        vif.rst_n <= 1'b0;
        repeat (10) @(posedge vif.clk);
        vif.rst_n <= 1'b1;
        @(posedge vif.clk);
        phase.drop_objection(this);
    endtask

    // Override main_phase for stimulus
    task main_phase(uvm_phase phase);
        // Note: objections should be managed by the test, not the driver
        forever begin
            seq_item_port.get_next_item(req);
            drive_item(req);
            seq_item_port.item_done();
        end
    endtask

endclass
```

**When to use sub-phases vs. `run_phase`:**
- Use `run_phase` for most testbenches (simpler, widely supported).
- Use sub-phases when different components need guaranteed ordering within the run phase (e.g.,
  reset must complete before configuration, which must complete before main stimulus).
- Sub-phases are especially useful in reusable VIP (Verification IP) where the agent must
  apply reset before the test's sequences start.

---

### Q11. What are `uvm_report_*` macros and how do you control verbosity?

**Question:** Explain the UVM reporting macros. What verbosity levels exist and how do you set
them per-component or globally?

**Answer:**

```systemverilog
// UVM reporting macros -- always prefer these over $display
`uvm_info("TAG", "message", UVM_LOW)      // Informational; UVM_LOW always shown
`uvm_info("TAG", "message", UVM_MEDIUM)   // Shown at default verbosity
`uvm_info("TAG", "message", UVM_HIGH)     // Debug detail; suppressed by default
`uvm_info("TAG", "message", UVM_DEBUG)    // Verbose debug; almost always suppressed
`uvm_warning("TAG", "message")            // Non-fatal warning; always shown
`uvm_error("TAG", "message")              // Error; increments error count; can be demoted
`uvm_fatal("TAG", "message")              // Fatal error; kills simulation immediately

// Verbosity levels (from lowest to highest detail):
// UVM_NONE   = 0  -- suppress everything except fatal
// UVM_LOW    = 100
// UVM_MEDIUM = 200  (default threshold)
// UVM_HIGH   = 300
// UVM_FULL   = 400
// UVM_DEBUG  = 500

// Setting verbosity -- in build_phase or end_of_elaboration_phase:
class my_test extends uvm_test;
    function void end_of_elaboration_phase(uvm_phase phase);
        // Set verbosity for all components
        uvm_top.set_report_verbosity_level_hier(UVM_HIGH);

        // Set verbosity for a specific component only
        env.agent.driver.set_report_verbosity_level(UVM_DEBUG);

        // Suppress a specific message tag across the hierarchy
        uvm_top.set_report_id_action_hier("NOISY_TAG", UVM_NO_ACTION);

        // Demote all errors to warnings for a specific phase (rarely needed)
        // set_report_severity_action_hier(UVM_ERROR, UVM_DISPLAY | UVM_COUNT);
    endfunction
endclass
```

**Best practices:**
- Always use `uvm_fatal` for unrecoverable errors (missing virtual interface, null handle).
- Use `uvm_error` for functional mismatches in scoreboards.
- Use `uvm_warning` for unexpected but recoverable conditions.
- Use `uvm_info` with `UVM_LOW` for important milestone messages.
- Use `uvm_info` with `UVM_HIGH` or `UVM_DEBUG` for detailed trace output.

---

### Q12. How do you implement field automation with `uvm_field_*` macros?

**Question:** Explain the `uvm_object_utils_begin/end` block and the `uvm_field_*` macros. What
does field automation provide?

**Answer:**

Field automation generates implementations of standard `uvm_object` methods automatically:
`copy()`, `clone()`, `compare()`, `print()`, `pack()`, `unpack()`, and `record()`.

```systemverilog
class my_transaction extends uvm_sequence_item;
    `uvm_object_utils_begin(my_transaction)

        // Register each field for automation
        `uvm_field_int    (addr,       UVM_ALL_ON)        // 32-bit logic/int
        `uvm_field_int    (data,       UVM_ALL_ON)        // All operations enabled
        `uvm_field_enum   (burst_t, burst_type, UVM_ALL_ON) // Enum field
        `uvm_field_array_int (payload, UVM_ALL_ON)        // Dynamic array
        `uvm_field_string (description, UVM_PRINT | UVM_COPY) // Only print and copy

        // Flags: UVM_ALL_ON enables all operations
        // Individual flags: UVM_COPY, UVM_COMPARE, UVM_PRINT, UVM_PACK, UVM_RECORD

    `uvm_object_utils_end

    rand logic [31:0] addr;
    rand logic [31:0] data;
    rand burst_t      burst_type;
    rand byte         payload[];
    string            description;

    function new(string name = "my_transaction");
        super.new(name);
    endfunction

endclass

// Now compare() works automatically:
my_transaction t1 = new(), t2 = new();
if (!t1.compare(t2)) begin
    `uvm_error("SB", "Transaction mismatch")
end

// And print() shows all fields:
t1.print();  // Displays addr, data, burst_type, payload, description
```

**Trade-offs of field automation:**
- **Pros:** Reduces boilerplate; automatic `compare()`, `copy()`, `print()`.
- **Cons:** `uvm_field_*` macros can be slow for large arrays or complex objects; fine-grained
  control requires overriding `do_compare()`, `do_copy()`, etc. Many teams prefer implementing
  these methods explicitly for better performance and clarity.

---

## Quick Reference: Common Mistakes

| Mistake | Consequence | Fix |
|---------|-------------|-----|
| Forgetting `super.build_phase(phase)` | Children may not be built correctly | Always call `super` first in every phase |
| Creating components in `connect_phase` | Component not in hierarchy at right time | Create ALL components in `build_phase` only |
| Not raising an objection in `run_phase` | Simulation ends immediately | Raise objection before launching sequences |
| Connecting ports in `build_phase` | Null pointer if other component not yet built | Connect ONLY in `connect_phase` |
| Using `new()` instead of `type_id::create()` | Bypasses factory; overrides don't work | Always use factory creation |
| Not calling `item_done()` after `get_next_item()` | Sequencer blocks; hangs simulation | Always call `item_done()` in the driver |
| Virtual interface not set before `run_test()` | `uvm_fatal` at component build time | Set all config_db entries before `run_test()` |
| Missing `uvm_component_utils` or `uvm_object_utils` | Component not registered; factory fails | Add macro after class declaration |
