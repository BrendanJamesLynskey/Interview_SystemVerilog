# UVM Factory and Configuration Database

## Overview

The UVM factory and `uvm_config_db` are the two primary mechanisms for making testbenches
flexible and reusable. The factory enables substituting one component or object type for another
at runtime without modifying the testbench code. The config DB provides a hierarchical key-value
store for passing configuration objects, virtual interfaces, and parameters to components deep
in the hierarchy. Both are required knowledge for any UVM interview.

---

## Fundamentals

### Q1. What is the UVM factory and why is it essential?

**Question:** Explain the factory design pattern as implemented in UVM. What problem does it solve
and how is it different from using `new()` directly?

**Answer:**

Without the factory, creating a component looks like: `driver = new("driver", this)`. This
hard-codes the type `my_driver`. If a test needs to replace `my_driver` with `debug_driver`,
every `new()` call in the testbench must be changed.

With the factory, creating a component looks like:
`driver = my_driver::type_id::create("driver", this)`. The factory intercepts this call. If a
type override has been registered for `my_driver`, the factory creates a `debug_driver` instead --
without any code change in the environment.

```systemverilog
// Step 1: Register with the factory using the utility macro
// uvm_component_utils: for components (have parent argument in new())
// uvm_object_utils:    for objects (no parent argument)

class my_driver extends uvm_driver #(my_item);
    `uvm_component_utils(my_driver)  // Registers my_driver with the factory

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    task run_phase(uvm_phase phase);
        `uvm_info("DRV", "Normal driver running", UVM_LOW)
        // ... drive transactions ...
    endtask
endclass

// Replacement driver (overrides my_driver for a specific test)
class debug_driver extends my_driver;
    `uvm_component_utils(debug_driver)  // Also registered

    task run_phase(uvm_phase phase);
        `uvm_info("DRV", "DEBUG driver running -- logging all transactions", UVM_LOW)
        // ... drive with extra logging ...
    endtask
endclass

// Step 2: Use factory creation everywhere (never use new() for factory classes)
class my_agent extends uvm_agent;
    my_driver driver;

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        // Factory creates whatever type is currently registered for my_driver
        driver = my_driver::type_id::create("driver", this);
    endfunction
endclass

// Step 3: In a specific test, override the type
class debug_test extends uvm_test;
    function void build_phase(uvm_phase phase);
        // Register the override BEFORE building the hierarchy
        my_driver::type_id::set_type_override(debug_driver::get_type());

        super.build_phase(phase);  // Builds env, agent -- creates debug_driver now
    endfunction
endclass
```

---

### Q2. What is the difference between a type override and an instance override?

**Question:** Explain `set_type_override` and `set_inst_override`. When would you use each?

**Answer:**

**Type override:** Replaces every instance of class A with class B, everywhere in the hierarchy.
One override affects all instantiations.

**Instance override:** Replaces only the instance at a specific hierarchical path. Other instances
of the same class are unaffected.

```systemverilog
// TYPE OVERRIDE: replace all my_driver instances globally
// Any call to my_driver::type_id::create() returns a debug_driver
my_driver::type_id::set_type_override(debug_driver::get_type());

// INSTANCE OVERRIDE: only replace the driver at a specific path
// The path is relative to the factory, typically starting with the test's name
// Full path: uvm_test_top.env.agent_0.driver
my_driver::type_id::set_inst_override(
    debug_driver::get_type(),
    "uvm_test_top.env.agent_0.*"  // Wildcard: matches any sub-component of agent_0
);

// Alternatively via the uvm_factory singleton:
uvm_factory factory = uvm_factory::get();
factory.set_type_override_by_name("my_driver", "debug_driver");
factory.set_inst_override_by_name("my_driver", "debug_driver",
                                  "uvm_test_top.env.agent_0.*");
```

**Practical use cases:**

| Scenario | Override type |
|----------|---------------|
| Replace all drivers globally for a stress test | Type override |
| Replace only the AXI master driver (not the slave) | Instance override |
| Replace sequence items for a coverage-directed test | Type override on the item |
| Replace the scoreboard with a simpler one for performance | Type override |
| Replace a specific sub-agent with a debug version | Instance override |

---

### Q3. How do you use the factory from the command line?

**Question:** Show the command-line plusargs for factory overrides. Why is this useful?

**Answer:**

UVM supports factory overrides via simulator plusargs, enabling test variation without recompilation.

```bash
# Type override: replace my_driver with debug_driver everywhere
vsim my_tb +UVM_SET_TYPE_OVERRIDE=my_driver,debug_driver

# Instance override: replace driver at a specific path only
vsim my_tb +UVM_SET_INST_OVERRIDE=my_driver,debug_driver,uvm_test_top.env.agent.*

# Multiple overrides (comma-separated within the plusarg):
vsim my_tb \
  +UVM_SET_TYPE_OVERRIDE=my_driver,stress_driver \
  +UVM_SET_TYPE_OVERRIDE=my_scoreboard,fast_scoreboard

# Set verbosity (related config_db feature)
vsim my_tb +UVM_VERBOSITY=UVM_HIGH

# Print factory state (debug override registration)
vsim my_tb +uvm_factory_print_type_overrides
```

**Why command-line overrides are powerful:**
- Run the same compiled testbench with different drivers/scoreboards from a regression script.
- Enable debug modes (verbose drivers, assertion checking drivers) for specific failing tests.
- A/B comparison: run with the standard driver vs. the simplified driver to isolate bugs.
- No recompilation needed when switching between variants.

---

### Q4. What is `uvm_config_db` and how does the `set/get` pair work?

**Question:** Show the complete `set/get` API for `uvm_config_db`. Explain the path matching
rules.

**Answer:**

`uvm_config_db` is a global key-value store organised by component path and key string. Values
are set from high in the hierarchy (e.g., the test) and retrieved from lower in the hierarchy
(e.g., the driver).

```systemverilog
// SYNTAX:
// uvm_config_db #(TYPE)::set(context, inst_path, field_name, value)
// uvm_config_db #(TYPE)::get(context, inst_path, field_name, value_out)

// ---- SET: called from high in the hierarchy ----
class chip_test extends uvm_test;
    chip_env env;
    virtual axi_if axi_vif;   // Connected to actual interface in initial block

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);

        // 1. Pass virtual interface to all components matching the path
        uvm_config_db #(virtual axi_if)::set(
            this,                  // Context: this component's scope
            "env.axi_agent.*",     // Relative path from context (wildcards OK)
            "vif",                 // Key
            axi_vif                // Value
        );

        // 2. Pass an integer configuration
        uvm_config_db #(int)::set(this, "env.axi_agent.driver", "timeout_cycles", 100);

        // 3. Pass a configuration object
        axi_config cfg = axi_config::type_id::create("cfg");
        cfg.burst_max = 16;
        cfg.data_width = 64;
        uvm_config_db #(axi_config)::set(this, "env.axi_agent", "cfg", cfg);

        // 4. Global set: null context + "uvm_test_top.*" matches everything
        uvm_config_db #(int)::set(null, "uvm_test_top.*", "global_timeout", 10000);

        env = chip_env::type_id::create("env", this);
    endfunction
endclass

// ---- GET: called from low in the hierarchy ----
class axi_driver extends uvm_driver #(axi_item);
    virtual axi_if vif;
    axi_config     cfg;
    int            timeout_cycles;

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);

        // Retrieve virtual interface -- fatal if not found
        if (!uvm_config_db #(virtual axi_if)::get(this, "", "vif", vif))
            `uvm_fatal("NOVIF", "Virtual interface not configured")

        // Retrieve integer -- use default if not found
        if (!uvm_config_db #(int)::get(this, "", "timeout_cycles", timeout_cycles))
            timeout_cycles = 50;  // Default

        // Retrieve config object -- create default if not found
        if (!uvm_config_db #(axi_config)::get(this, "", "cfg", cfg))
            cfg = axi_config::type_id::create("cfg");  // Use defaults
    endfunction
endclass
```

**Path matching rules:**
- `set(this, "env.agent.*", "key", val)` -- `this` is the base; path is relative to it.
  Matches all components under `env.agent`.
- `set(null, "uvm_test_top.env.*", "key", val)` -- `null` context means absolute path from root.
- More specific paths take precedence over wildcard paths.
- `get(this, "", "key", val)` -- empty string means "this component itself" -- looks up the
  key as set for this exact component's path.

---

### Q5. What is the difference between passing a virtual interface directly via config_db versus wrapping it in a configuration object?

**Question:** Compare the two approaches. What are the trade-offs?

**Answer:**

```systemverilog
// Approach A: Pass virtual interface directly
// Simple, minimal code
uvm_config_db #(virtual axi_if)::set(this, "env.agent.*", "vif", axi_vif);

// Retrieve:
if (!uvm_config_db #(virtual axi_if)::get(this, "", "vif", vif))
    `uvm_fatal("NOVIF", ...)

// Approach B: Config object contains all agent configuration including the VIF
class axi_agent_config extends uvm_object;
    `uvm_object_utils(axi_agent_config)

    virtual axi_if     vif;
    int                data_width     = 64;
    int                burst_max      = 16;
    int                timeout_cycles = 100;
    bit                check_prot     = 1;

    function new(string name = "axi_agent_config");
        super.new(name);
    endfunction
endclass

// Set the config object (includes VIF)
axi_agent_config cfg = axi_agent_config::type_id::create("cfg");
cfg.vif           = axi_vif;
cfg.timeout_cycles = 200;
uvm_config_db #(axi_agent_config)::set(this, "env.agent.*", "cfg", cfg);

// Retrieve config object:
if (!uvm_config_db #(axi_agent_config)::get(this, "", "cfg", cfg))
    `uvm_fatal("NOCFG", "Agent config not found")
// Now cfg.vif, cfg.timeout_cycles, etc. are all available
```

**Comparison:**

| Aspect | Direct VIF | Config object |
|--------|-----------|---------------|
| Code simplicity | Simple | More initial setup |
| Scalability | One config_db call per parameter | One call for all parameters |
| Adding new config | Requires new config_db call | Just add a field to the class |
| Parameterisation | Not parameterised | Can add override logic in class |
| Reuse | Harder: must remember all keys | Easy: distribute the config object |
| Best for | Quick prototypes | Production VIP |

**Industry recommendation:** Always use config objects for production VIP. Direct VIF passing is
acceptable for simple, one-off testbenches.

---

## Intermediate

### Q6. How does `uvm_config_db` resolve conflicts when multiple set() calls match the same get()?

**Question:** If two `set()` calls both match a single `get()`, which value wins?

**Answer:**

When multiple `set()` calls match the same `get()`, the **most specific path** wins. If specificity
is equal, the **last set()** wins (later calls override earlier ones).

Specificity rules (most to least specific):
1. Exact path match (no wildcards).
2. Shorter wildcard path > longer wildcard path? No -- the deeper context wins.
3. Same specificity: **later** `set()` call wins.

```systemverilog
class env extends uvm_env;
    function void build_phase(uvm_phase phase);
        // Both match env.agent.driver "timeout":
        // Call 1: broader scope
        uvm_config_db #(int)::set(this, "agent.*", "timeout", 50);
        // Call 2: more specific scope (set after call 1)
        uvm_config_db #(int)::set(this, "agent.driver", "timeout", 100);

        // The driver will get 100 -- more specific path wins
        // If both had "agent.*", the driver would get 100 (last set wins)
    endfunction
endclass

// Debug: print all config_db entries
// In end_of_elaboration_phase:
if (uvm_config_db#(int)::exists(this, "", "timeout", 1))
    `uvm_info("CFG", "timeout entry found", UVM_LOW)

// To see all entries (Questa):
// +uvm_set_config_int=* (print all int config entries)
```

**Best practice:** Avoid relying on set() ordering. Use distinct key names or more specific
paths to make precedence obvious. If a config_db lookup fails unexpectedly, use
`+UVM_CONFIG_DB_TRACE` (Questa) or equivalent to trace all set/get operations.

---

### Q7. What are `uvm_field_*` macros and when should you avoid them?

**Question:** Explain `uvm_field_int`, `uvm_field_object`, etc. What are the performance
implications and when do you implement `do_copy`, `do_compare` explicitly?

**Answer:**

```systemverilog
// With field automation: auto-generates copy(), compare(), print(), pack()
class auto_txn extends uvm_sequence_item;
    `uvm_object_utils_begin(auto_txn)
        `uvm_field_int    (addr,       UVM_ALL_ON)
        `uvm_field_int    (data,       UVM_ALL_ON)
        `uvm_field_enum   (burst_t, burst, UVM_ALL_ON)
        `uvm_field_array_int(payload,  UVM_ALL_ON | UVM_DEC)
        `uvm_field_object (sub_item,   UVM_ALL_ON)
    `uvm_object_utils_end

    rand logic [31:0] addr, data;
    rand burst_t      burst;
    rand byte         payload[];
    sub_item_t        sub_item;

    function new(string name = "auto_txn");
        super.new(name);
    endfunction

    // No need to implement compare(), copy(), print() -- generated automatically
endclass

// Without field automation: explicit implementation
// (Preferred for performance-critical or complex classes)
class manual_txn extends uvm_sequence_item;
    `uvm_object_utils(manual_txn)

    rand logic [31:0] addr, data;
    rand byte         payload[];

    function new(string name = "manual_txn");
        super.new(name);
    endfunction

    // Explicit do_copy: called by copy() and clone()
    function void do_copy(uvm_object rhs);
        manual_txn rhs_cast;
        super.do_copy(rhs);  // Copy base class fields
        if (!$cast(rhs_cast, rhs))
            `uvm_fatal("CAST", "Type mismatch in do_copy")
        addr    = rhs_cast.addr;
        data    = rhs_cast.data;
        payload = new[rhs_cast.payload.size()];
        foreach (rhs_cast.payload[i]) payload[i] = rhs_cast.payload[i];
    endfunction

    // Explicit do_compare: called by compare()
    function bit do_compare(uvm_object rhs, uvm_comparer comparer);
        manual_txn rhs_cast;
        bit match;
        if (!$cast(rhs_cast, rhs)) return 0;
        match  = super.do_compare(rhs, comparer);
        match &= (addr === rhs_cast.addr);
        match &= (data === rhs_cast.data);
        if (payload.size() == rhs_cast.payload.size()) begin
            foreach (payload[i]) match &= (payload[i] === rhs_cast.payload[i]);
        end else begin
            match = 0;
        end
        return match;
    endfunction

    // Explicit do_print: called by print()
    function void do_print(uvm_printer printer);
        super.do_print(printer);
        printer.print_field_int("addr", addr, 32);
        printer.print_field_int("data", data, 32);
    endfunction

endclass
```

**When to avoid `uvm_field_*` macros:**
1. **Large arrays:** `uvm_field_array_int` iterates the array on every `compare()`, `copy()`,
   and `print()`. For payload arrays of 1500 bytes, this is slow.
2. **Complex comparisons:** Field automation uses simple `==`; you may need `===` or custom
   tolerance logic.
3. **Performance-critical paths:** In high-throughput simulations where transactions are created
   and compared millions of times.

**Recommendation:** Use field automation for development and debugging (easy print/compare).
Switch to explicit `do_*` methods for VIP that must perform well in large regression runs.

---

### Q8. How do factory overrides interact with parameterised classes?

**Question:** Parameterised classes (e.g., `my_driver #(32)` and `my_driver #(64)`) create
distinct factory entries. How do you override a parameterised class?

**Answer:**

Each parameterisation of a class is a separate factory entry. You must override each
parameterisation independently.

```systemverilog
// Parameterised base driver
class generic_driver #(int W = 32) extends uvm_driver #(generic_item #(W));
    `uvm_component_param_utils(generic_driver #(W))  // Note: param_utils for parameterised

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    task run_phase(uvm_phase phase);
        `uvm_info("DRV", $sformatf("Generic driver W=%0d", W), UVM_LOW)
    endtask
endclass

// Specialised debug drivers for specific widths
class debug_driver_32 extends generic_driver #(32);
    `uvm_component_utils(debug_driver_32)
    // Override run_phase with debug behaviour
endclass

class debug_driver_64 extends generic_driver #(64);
    `uvm_component_utils(debug_driver_64)
endclass

// In test: override each parameterisation separately
class debug_test extends uvm_test;
    function void build_phase(uvm_phase phase);
        // Override the 32-bit parameterisation
        generic_driver #(32)::type_id::set_type_override(debug_driver_32::get_type());

        // Override the 64-bit parameterisation
        generic_driver #(64)::type_id::set_type_override(debug_driver_64::get_type());

        super.build_phase(phase);
    endfunction
endclass
```

**Key point:** `uvm_component_param_utils(my_class #(W))` (with the `_param_` variant) registers
the parameterised class correctly. Without it, the factory does not know about the parameterisation
and overrides do not work.

---

### Q9. How do you implement a configuration object hierarchy that mirrors the testbench hierarchy?

**Question:** Show a recommended configuration object structure for a multi-agent environment.

**Answer:**

```systemverilog
// Agent-level config: settings specific to one protocol agent
class axi_agent_config extends uvm_object;
    `uvm_object_utils(axi_agent_config)

    // Virtual interface handle
    virtual axi_if vif;

    // Protocol parameters
    int  data_width         = 64;
    int  addr_width         = 32;
    int  id_width           = 4;
    int  max_outstanding    = 16;
    int  timeout_cycles     = 1000;

    // Agent mode
    uvm_active_passive_enum is_active = UVM_ACTIVE;

    // Sub-configs (if needed)
    // axi_protocol_config protocol_cfg;

    function new(string name = "axi_agent_config");
        super.new(name);
    endfunction

    // Validation: check that parameters are sensible
    function void check_config();
        if (data_width % 8 != 0)
            `uvm_fatal("CFG", "data_width must be a multiple of 8")
        if (max_outstanding < 1 || max_outstanding > 256)
            `uvm_fatal("CFG", "max_outstanding out of range [1:256]")
    endfunction

endclass

// Environment-level config: top-level knobs
class chip_env_config extends uvm_object;
    `uvm_object_utils(chip_env_config)

    // Sub-agent configurations
    axi_agent_config axi_master_cfg;
    axi_agent_config axi_slave_cfg;
    apb_agent_config apb_cfg;

    // Environment-level parameters
    int  sim_timeout_us   = 10000;
    bit  enable_coverage  = 1;
    bit  enable_checker   = 1;
    int  error_threshold  = 0;

    function new(string name = "chip_env_config");
        super.new(name);
        // Create sub-configs with defaults
        axi_master_cfg = axi_agent_config::type_id::create("axi_master_cfg");
        axi_slave_cfg  = axi_agent_config::type_id::create("axi_slave_cfg");
        apb_cfg        = apb_agent_config::type_id::create("apb_cfg");
        // Slave is passive by default
        axi_slave_cfg.is_active = UVM_PASSIVE;
    endfunction

endclass

// Test: customise the config and pass it down
class corner_case_test extends uvm_test;
    chip_env        env;
    chip_env_config cfg;

    function void build_phase(uvm_phase phase);
        // Create and configure
        cfg = chip_env_config::type_id::create("cfg");
        cfg.axi_master_cfg.max_outstanding = 1;  // Serial mode for corner case test
        cfg.axi_master_cfg.timeout_cycles  = 100;
        cfg.axi_master_cfg.vif             = axi_master_vif;  // From tb_top
        cfg.enable_coverage                = 0;  // Disable for performance

        // Validate
        cfg.axi_master_cfg.check_config();

        // Pass to environment and all sub-components
        uvm_config_db #(chip_env_config)::set(this, "env", "cfg", cfg);
        // Also pass individual agent configs to the agents
        uvm_config_db #(axi_agent_config)::set(this, "env.axi_master_agent", "cfg",
                                               cfg.axi_master_cfg);

        super.build_phase(phase);
        env = chip_env::type_id::create("env", this);
    endfunction
endclass
```

---

## Advanced

### Q10. How do you print the factory override state for debugging?

**Question:** During a regression run, you suspect factory overrides are not being applied correctly.
How do you verify which overrides are active?

**Answer:**

```systemverilog
class debug_env extends uvm_env;

    function void end_of_elaboration_phase(uvm_phase phase);
        uvm_factory factory = uvm_factory::get();

        // Print all registered types and active overrides
        factory.print();
        // Output shows:
        // ==========================================================
        // UVM Factory Configuration (* = override)
        // ----------------------------------------------------------
        // Registered Component Types:
        //   my_driver
        //   debug_driver (*)   <- type override applied
        //   my_monitor
        //   ...
        // Override Registrations:
        //   my_driver --> debug_driver (type override)
        //   my_driver --> instance_driver (instance override, path: uvm_test_top.env.agent_0.*)
        // ==========================================================

        // Check a specific type's registration
        if (!factory.is_type_name_registered("my_driver"))
            `uvm_fatal("FACT", "my_driver not registered -- missing uvm_component_utils?")

        // Debug a specific instantiation path
        uvm_component obj = factory.create_component_by_name(
            "my_driver", "", "test_driver", null
        );
        `uvm_info("FACT", $sformatf("Factory would create: %s",
                  obj.get_type_name()), UVM_LOW)
    endfunction

endclass

// Command-line: print factory state at simulation startup (Questa)
// vsim my_tb +UVM_TESTNAME=debug_test +uvm_factory_print
```

---

### Q11. How do you build a testbench that can be configured for different interface widths using the factory?

**Question:** Show how to use factory overrides to switch between 32-bit and 64-bit bus
configurations at the testbench level.

**Answer:**

```systemverilog
// Parameterised sequence item
class bus_item #(int W = 32) extends uvm_sequence_item;
    `uvm_object_param_utils(bus_item #(W))
    rand logic [W-1:0] data;
    function new(string n = "bus_item"); super.new(n); endfunction
endclass

// Specialised (non-parameterised) types for factory use
class bus_item_32 extends bus_item #(32);
    `uvm_object_utils(bus_item_32)
    function new(string n = "bus_item_32"); super.new(n); endfunction
endclass

class bus_item_64 extends bus_item #(64);
    `uvm_object_utils(bus_item_64)
    function new(string n = "bus_item_64"); super.new(n); endfunction
endclass

// Base environment always uses bus_item #(32) internally
// The test switches it via factory override
class base_env extends uvm_env;
    `uvm_component_utils(base_env)

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        // Sequences create bus_item #(32)::type_id::create() --
        // factory override can substitute bus_item_64 here
    endfunction
endclass

// 64-bit test: override the item type
class test_64bit extends uvm_test;
    `uvm_component_utils(test_64bit)
    base_env env;

    function void build_phase(uvm_phase phase);
        // Swap 32-bit items for 64-bit items
        bus_item #(32)::type_id::set_type_override(bus_item_64::get_type());

        super.build_phase(phase);
        env = base_env::type_id::create("env", this);
    endfunction
endclass
```

---

## Quick Reference: Common Mistakes

| Mistake | Consequence | Fix |
|---------|-------------|-----|
| Using `new()` instead of `type_id::create()` | Factory override not applied | Replace all `new()` with `type_id::create()` |
| Calling `set_type_override` AFTER `build_phase` | Override too late; components already created | Call override in `build_phase` BEFORE `super.build_phase()` |
| Missing `uvm_component_utils` or `uvm_object_utils` | Type not registered; factory lookup fails | Add macro immediately after class declaration |
| Using `uvm_component_utils` on an object | Parent argument mismatch | Objects use `uvm_object_utils`; components use `uvm_component_utils` |
| `config_db::get` returns 0, not checked | Silent misconfiguration; default values used silently | Always check return value; `uvm_fatal` if VIF is missing |
| Passing mutable config object without cloning | Multiple components share the same object | Clone the config or use read-only conventions |
| `set_inst_override` path doesn't match | Override silently ignored | Enable `+UVM_CONFIG_DB_TRACE` to trace paths |
| Parameterised class without `_param_utils` | Type not properly registered for that parameterisation | Use `uvm_component_param_utils` for parameterised components |
