# UVM Framework Quiz

## Overview

This quiz tests understanding of the Universal Verification Methodology: component hierarchy, phased execution, factory pattern, configuration, and testbench design.

## Questions

### Question 1: Component Hierarchy

**Question**: Draw or describe the typical UVM testbench hierarchy and explain the role of each component type.

**Answer**:
```
uvm_test
  └── uvm_env
        ├── axi_agent (active)
        │   ├── axi_driver
        │   ├── axi_sequencer
        │   ├── axi_monitor
        │   └── axi_collector
        ├── apb_agent (passive)
        │   ├── apb_monitor
        │   └── apb_collector
        ├── axi_scoreboard
        └── apb_scoreboard
```

**Roles**:
- **test**: Instantiates env and sequences, controls simulation
- **env**: Top-level container, coordinates agents and scoreboards
- **agent**: Reusable component bundle containing driver, sequencer, monitor
  - **Active agent**: Has driver and sequencer (stimulus generation)
  - **Passive agent**: Monitor only (observation)
- **driver**: Converts transactions into protocol signals
- **sequencer**: Arbitrates between sequences, provides items to driver
- **monitor**: Observes interface, collects transactions
- **scoreboard**: Verifies behaviour by comparing expected vs. actual

### Question 2: Build and Connect Phases

**Question**: Explain what happens in build_phase vs. connect_phase, and why they are separate.

**Answer**:
**build_phase**:
- Instantiate all components using factory
- Set configuration in config database
- Purpose: Construct the component tree

**connect_phase**:
- Connect analysis ports between components
- Connect sequencer to driver
- Set virtual interfaces
- Purpose: Link components together

Why separate?
1. Configuration DB is available after build phase (all components instantiated)
2. Port connections require both sides to exist before connecting
3. Virtual interface passing requires parent hierarchy to be complete
4. Phased approach ensures predictable elaboration order

Example:
```systemverilog
class env extends uvm_env;
  agent a1, a2;
  scoreboard sb;

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    a1 = agent::type_id::create("a1", this);
    a2 = agent::type_id::create("a2", this);
    sb = scoreboard::type_id::create("sb", this);
  endfunction

  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    a1.monitor.analysis_port.connect(sb.analysis_port_1);
    a2.monitor.analysis_port.connect(sb.analysis_port_2);
  endfunction
endclass
```

### Question 3: Virtual Sequencer

**Question**: What is a virtual sequencer and when would you use it?

**Answer**:
A virtual sequencer is a top-level sequencer that coordinates multiple agent sequencers. It enables:
1. Multi-agent stimulus generation
2. Sequences requiring coordination across agents
3. Synchronisation between independent protocols

Example:
```systemverilog
class axi_apb_virtual_sequencer extends uvm_sequencer;
  axi_sequencer axi_seq;
  apb_sequencer apb_seq;
endclass

class coordinated_sequence extends uvm_sequence;
  axi_apb_virtual_sequencer vseq;

  task body();
    fork
      axi_read_sequence.start(vseq.axi_seq);
      apb_write_sequence.start(vseq.apb_seq);
    join
  endtask
endclass
```

Use when: Multiple agents must generate correlated stimulus (e.g., AXI bus master coordinating with APB slave).

### Question 4: Factory Pattern and Overrides

**Question**: Explain how factory overrides enable testcase-driven stimulus variation without code changes.

**Answer**:
Factory allows runtime substitution of component types:

```systemverilog
class default_test extends uvm_test;
  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    env = my_env::type_id::create("env", this);
  endfunction
endclass

// Command line: +uvm_set_type_override=my_driver,stress_driver
// Or programmatically:
my_driver::type_id::set_type_override(stress_driver::get_type());
```

Benefits:
1. Create multiple test variants without modifying testbench code
2. Override drivers, sequences, or any factory-registered component
3. Parameterised tests via configuration + factory overrides

Example: Same testbench can run with normal driver, stress driver, or assertions driver via overrides.

### Question 5: Configuration Database

**Question**: Compare these two approaches for passing virtual interfaces. Which is preferred and why?

```systemverilog
// Approach 1: Explicit config_db
uvm_config_db#(virtual axi_if)::set(this, "*", "vif", dut_if);

// Approach 2: Config object
class axi_config extends uvm_object;
  virtual axi_if vif;
endclass
axi_config cfg = new();
cfg.vif = dut_if;
uvm_config_db#(axi_config)::set(this, "*", "config", cfg);
```

**Answer**:
Approach 2 (config object) is preferred because:
1. **Scalability**: Encapsulates multiple related config items
2. **Maintainability**: Adding new config items doesn't require changing config_db calls
3. **Reusability**: Config object can be parameterised and shared
4. **Type safety**: Single object type vs. multiple config_db types

Approach 1 is acceptable for simple scenarios with single virtual interface.

Best practice:
```systemverilog
class env extends uvm_env;
  axi_config cfg;

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);

    if (!uvm_config_db#(axi_config)::get(this, "", "config", cfg))
      cfg = axi_config::type_id::create("cfg");

    agent a = agent::type_id::create("agent", this);
    uvm_config_db#(axi_config)::set(this, "agent", "config", cfg);
  endfunction
endclass
```

### Question 6: Sequence to Driver Flow

**Question**: Explain the sequence-sequencer-driver handshake. How does an item get from sequence to driver?

**Answer**:
1. **Sequence creates item**:
   ```systemverilog
   `uvm_create_on(req, m_sequencer)
   ```
   Creates req and sets its sequencer to m_sequencer

2. **Sequence sends to sequencer**:
   ```systemverilog
   finish_item(req)
   ```
   Adds req to sequencer's queue, waits for sequencer to give it to driver

3. **Driver requests item**:
   ```systemverilog
   seq_item_port.get_next_item(req)
   ```
   Blocks until item available, receives item from sequencer

4. **Driver processes item**:
   ```systemverilog
   drive_item(req)
   ```
   Drive protocol signals based on item

5. **Driver signals completion**:
   ```systemverilog
   seq_item_port.item_done()
   ```
   Notifies sequencer item is complete

6. **Sequencer unblocks next sequence item**:
   - If multiple sequences, arbitration selects next
   - Original sequence may continue to next item generation

### Question 7: Scoreboard Connections

**Question**: Design a scoreboard for comparing two data streams. Show how monitors connect.

**Answer**:
```systemverilog
class dual_stream_scoreboard extends uvm_scoreboard;
  uvm_analysis_imp #(packet_t, dual_stream_scoreboard) exp_port;
  uvm_analysis_imp #(packet_t, dual_stream_scoreboard) act_port;

  protected packet_t exp_queue[$];
  protected packet_t act_queue[$];

  function new(string name, uvm_component parent);
    super.new(name, parent);
    exp_port = new("exp_port", this);
    act_port = new("act_port", this);
  endfunction

  function void write_exp(packet_t pkt);
    exp_queue.push_back(pkt);
    check_match();
  endfunction

  function void write_act(packet_t pkt);
    act_queue.push_back(pkt);
    check_match();
  endfunction

  function void check_match();
    if (exp_queue.size() > 0 && act_queue.size() > 0) begin
      packet_t exp = exp_queue.pop_front();
      packet_t act = act_queue.pop_front();
      if (exp.compare(act) != 0)
        `uvm_error("SB_MISMATCH", "Packet mismatch")
    end
  endfunction
endclass

// In env:
function void connect_phase(uvm_phase phase);
  super.connect_phase(phase);
  exp_monitor.analysis_port.connect(sb.exp_port);
  act_monitor.analysis_port.connect(sb.act_port);
endfunction
```

### Question 8: Objections and Simulation Control

**Question**: Explain how objections control simulation end time. When would you manually raise/drop objections?

**Answer**:
Objections prevent test completion until all objections are dropped.

**Automatic objections**: UVM driver and monitor raise/drop objections automatically in run_phase.

**Manual objections**: Raise objections when starting sequences:
```systemverilog
task run_phase(uvm_phase phase);
  phase.raise_objection(this, "Starting stimulus");
  seq.start(sequencer);
  phase.drop_objection(this, "Stimulus complete");
endtask
```

**When to manually manage**:
1. Custom stimulus generation outside normal sequences
2. Waiting for specific events (e.g., "wait until interface is idle")
3. Clean-up operations requiring additional cycles

Without objections, simulation ends immediately; with objections, simulation continues until all dropped. This enables:
- Proper stimulus completion
- Timeout detection (objections not dropped)
- Clean shutdown of all components

### Question 9: Testcase Hierarchy

**Question**: Design a testcase hierarchy for a protocol with basic, stress, and corner-case tests.

**Answer**:
```systemverilog
class base_test extends uvm_test;
  my_env env;

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    env = my_env::type_id::create("env", this);
  endfunction

  task run_phase(uvm_phase phase);
    phase.raise_objection(this);
    run_sequence(base_sequence::type_id::create());
    phase.drop_objection(this);
  endtask

  virtual task run_sequence(uvm_sequence seq);
    seq.start(env.agent.sequencer);
  endtask
endclass

class stress_test extends base_test;
  task run_phase(uvm_phase phase);
    phase.raise_objection(this);
    repeat (100)
      run_sequence(stress_sequence::type_id::create());
    phase.drop_objection(this);
  endtask
endclass

class corner_case_test extends base_test;
  task run_phase(uvm_phase phase);
    phase.raise_objection(this);
    run_sequence(corner_case_sequence::type_id::create());
    phase.drop_objection(this);
  endtask
endclass
```

Benefits:
- Common setup in base test
- Reusable env and agent definitions
- Test-specific stimulus via override

### Question 10: UVM Phases and Synchronisation

**Question**: Name the major UVM phases in order and explain their purpose. Why does synchronisation between phases matter?

**Answer**:
**Build phases** (static construction):
1. build_phase: Instantiate components
2. connect_phase: Connect ports, set interfaces
3. end_of_elaboration_phase: Final config after hierarchy complete

**Run phase** (dynamic execution):
4. start_of_simulation_phase: Print banners, initialise simulation state
5. run_phase: Main stimulus and monitoring
6. extract_phase: Gather coverage, extract results
7. check_phase: Verify results, scoreboards
8. report_phase: Print final reports

**Why synchronisation matters**:
- Ensures all components complete each phase before moving to next
- Prevents drivers from running before connections are complete
- Guarantees scoreboards are ready before run_phase
- Allows coordinated cleanup and reporting

Objections synchronise run_phase completion across all components.

## Summary

Key UVM takeaways:
- Component hierarchy enables modular, reusable testbenches
- Phased execution ensures proper elaboration and execution order
- Factory pattern enables polymorphic stimulus without code changes
- Config database and config objects parameterise testbenches
- Proper phase synchronisation is critical for correct testbench behaviour
- Understanding sequence-sequencer-driver handshake is fundamental
