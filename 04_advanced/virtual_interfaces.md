# Virtual Interfaces

## Overview

Virtual interfaces are SystemVerilog references to interfaces that enable testbenches to interact with the DUT without requiring the testbench code to be part of the module hierarchy. They are essential for UVM and modular testbench design.

## Core Concepts

### Virtual Interface Declaration and Passing

A virtual interface is a reference type that points to an actual interface instance.

```systemverilog
interface simple_if;
  logic clk;
  logic [7:0] data;
  logic valid;
endinterface

module testbench(simple_if intf);
  initial begin
    intf.clk = 1'b0;
    forever #5ns intf.clk = ~intf.clk;
  end
endmodule
```

### Virtual Interface in Classes

Classes can store virtual interface references, enabling component access to the DUT interface.

```systemverilog
class driver;
  virtual simple_if vif;

  function void set_vif(virtual simple_if _vif);
    vif = _vif;
  endfunction

  task run();
    vif.data <= 8'hAA;
    vif.valid <= 1'b1;
    @(posedge vif.clk);
    vif.valid <= 1'b0;
  endtask
endclass
```

### Passing via Configuration Database

The config database passes virtual interfaces from testbench to UVM components.

```systemverilog
module top;
  simple_if dut_if();
  dut_top dut(.intf(dut_if));

  initial begin
    uvm_config_db#(virtual simple_if)::set(null, "*", "vif", dut_if);
    run_test();
  end
endmodule

class uvm_component_using_vif extends uvm_component;
  virtual simple_if vif;

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(virtual simple_if)::get(this, "", "vif", vif))
      `uvm_fatal("NOVIF", "Virtual interface not set")
  endfunction
endclass
```

### Virtual Interface with Modports

Modports can be used with virtual interfaces to restrict visibility.

```systemverilog
interface axi_if;
  logic [31:0] addr;
  logic valid;
  logic ready;

  modport master (output addr, valid, input ready);
  modport slave (input addr, valid, output ready);
endinterface

class master_driver;
  virtual axi_if.master m_vif;

  task drive();
    m_vif.addr <= 32'h1000;
    m_vif.valid <= 1'b1;
    @(posedge clk);
  endtask
endclass
```

## Virtual vs. Static Interfaces

- **Virtual**: References to actual instances, resolved at runtime
- **Static**: Resolved at compile time, less flexible

Virtual interfaces enable late-binding and dynamic component instantiation.

## Common Pitfalls

1. **Null References**: Forgetting to set virtual interface in config database
2. **Modport Restrictions**: Attempting illegal assignments via modports
3. **Clock Domain Crossing**: Ensuring proper synchronisation across clock domains
4. **Interface Lifetime**: Ensuring interface persists during testbench execution

## Key Interview Topics

1. Virtual interface purpose and benefits
2. Passing virtual interfaces via config database
3. Modports and access restrictions
4. Clock domain considerations
5. Multiple virtual interface instances
6. Virtual interface in module ports
7. Debugging virtual interface issues

## Further Reading

- IEEE 1800-2017 Section 25.3: Virtual Interfaces
- UVM methodology documentation
