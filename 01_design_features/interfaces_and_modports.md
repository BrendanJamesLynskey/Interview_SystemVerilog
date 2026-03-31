# Interfaces and Modports in SystemVerilog

## Overview

Interfaces are one of the most important SystemVerilog design features. They bundle related signals
together, enforce directional discipline via modports, and dramatically reduce the verbosity of
port lists in large designs. Virtual interfaces extend this to testbenches. These topics are heavily
tested in both RTL and verification interviews.

---

## Fundamentals

### Q1. What is a SystemVerilog interface and what problem does it solve?

**Question:** Explain what an interface is and compare it to connecting modules with individual ports.

**Answer:**

An interface is a named bundle of signals (and optionally tasks, functions, and clocking blocks)
that can be passed as a single port to multiple modules. Without interfaces, a bus with 50 signals
requires declaring all 50 in every module's port list and every instantiation -- error-prone and
verbose.

```systemverilog
// WITHOUT interface: verbose, error-prone, hard to extend
module dut_no_intf (
    input  logic        clk,
    input  logic        rst_n,
    input  logic        valid,
    input  logic [31:0] data,
    input  logic [3:0]  be,
    input  logic [7:0]  addr,
    output logic        ready,
    output logic        ack
);
endmodule

// WITH interface: clean, reusable, single port
interface axi_lite_if (input logic clk, input logic rst_n);
    logic        valid;
    logic [31:0] data;
    logic [3:0]  be;
    logic [7:0]  addr;
    logic        ready;
    logic        ack;
endinterface

module dut_with_intf (axi_lite_if.master bus);
    always_ff @(posedge bus.clk or negedge bus.rst_n) begin
        if (!bus.rst_n) bus.ready <= 1'b0;
        else            bus.ready <= bus.valid;
    end
endmodule
```

**Benefits:**
- Adding a signal to the bus requires only one change (in the interface).
- Modports enforce direction discipline per port user.
- Clocking blocks inside interfaces handle synchronisation.
- Interfaces can contain tasks and functions for protocol reuse.

---

### Q2. What is a modport and how does it work?

**Question:** Explain modports and show a master/slave/monitor pattern for a simple handshake bus.

**Answer:**

A modport (modular port) defines a directional view of an interface for a specific module. It
specifies which signals are `input`, `output`, or `inout` from the perspective of that module.
The same interface can have multiple modports for different roles.

```systemverilog
interface handshake_if (input logic clk);
    logic        valid;
    logic        ready;
    logic [7:0]  data;

    // Master drives valid/data, reads ready
    modport master (
        input  clk,
        output valid, data,
        input  ready
    );

    // Slave reads valid/data, drives ready
    modport slave (
        input  clk,
        input  valid, data,
        output ready
    );

    // Monitor reads everything (no driving)
    modport monitor (
        input  clk,
        input  valid, ready, data
    );
endinterface

module data_source (handshake_if.master bus);
    always_ff @(posedge bus.clk) begin
        bus.valid <= 1'b1;
        bus.data  <= 8'hAB;
        // bus.ready is read-only -- compiler error if driven here
    end
endmodule

module data_sink (handshake_if.slave bus);
    always_ff @(posedge bus.clk) begin
        if (bus.valid) begin
            $display("Received: %h", bus.data);
            bus.ready <= 1'b1;
        end
    end
endmodule

module tb;
    logic clk = 0;
    always #5 clk = ~clk;

    handshake_if hs_bus (.clk(clk));

    data_source src (.bus(hs_bus.master));
    data_sink   snk (.bus(hs_bus.slave));
endmodule
```

**Modport enforcement:** If a module with `modport master` attempts to drive `ready` (declared
`input` in the master modport), the tool issues a compile error. This prevents direction mistakes
that in plain Verilog would silently create multiple drivers.

---

### Q3. What is a clocking block and why is it important in testbenches?

**Question:** Explain clocking blocks: their purpose, input/output skew, and how they address the
RTL-testbench synchronisation problem.

**Answer:**

A clocking block defines synchronous signal access relative to a clock edge. It solves the
classic simulation problem: if the testbench drives signals at the same time the DUT samples them
(both on `posedge clk`), race conditions occur and the DUT may see the old or new value depending
on evaluation order.

```systemverilog
interface sync_if (input logic clk);
    logic        valid;
    logic        ready;
    logic [31:0] data;

    // Clocking block: defines timing relative to clock edge
    clocking drv_cb @(posedge clk);
        // Input to testbench (driven by DUT): sample 1ns BEFORE posedge
        input  #1  ready;
        // Output from testbench (driven by TB): drive 1ns AFTER posedge
        output #1  valid, data;
    endclocking

    clocking mon_cb @(posedge clk);
        input #1 valid, ready, data; // monitor reads everything
    endclocking

    modport tb_driver  (clocking drv_cb, input clk);
    modport tb_monitor (clocking mon_cb, input clk);
endinterface

// In a driver task (via virtual interface):
task drive_transfer(virtual sync_if.tb_driver vif, logic [31:0] payload);
    vif.drv_cb.valid <= 1'b1;    // driven 1ns after posedge -- no race
    vif.drv_cb.data  <= payload;
    @(vif.drv_cb);               // wait for next clock edge
    wait(vif.drv_cb.ready);      // sampled 1ns before edge -- stable value
    vif.drv_cb.valid <= 1'b0;
endtask
```

**Key concepts:**
- `input #N`: sample N time units before the active edge (avoids reading a signal that just changed).
- `output #N`: drive N time units after the active edge (avoids setup-time races).
- Default input skew is `#1step` (one time step before edge); default output skew is `#0`.
- Clocking block signals use `##N` for cycle delays and `@(cb)` to advance one clock.

---

### Q4. What is a virtual interface and why can't you use an interface directly in a class?

**Question:** Explain the difference between an interface and a virtual interface, and why virtual
interfaces are needed in OOP-based testbenches.

**Answer:**

An interface is a static hardware construct that exists as a module-like entity during elaboration.
Classes are dynamic objects created at runtime with `new()`. You cannot store an interface as a
class member -- it is not a valid data type in that context.

A `virtual interface` is a variable that holds a reference (pointer) to an interface instance.
It allows classes to access DUT signals at runtime without being bound to a specific instance
at compile time.

```systemverilog
interface my_if (input logic clk);
    logic [7:0] data;
    logic       valid;
endinterface

// WRONG: cannot declare interface as class member
class wrong_driver;
    my_if dut_if; // COMPILE ERROR: interface cannot be a class member
endclass

// CORRECT: use virtual interface
class correct_driver;
    virtual my_if vif; // just a pointer/handle to an interface instance

    function new(virtual my_if _vif);
        this.vif = _vif;
    endfunction

    task drive(logic [7:0] payload);
        @(posedge vif.clk);
        vif.valid <= 1'b1;
        vif.data  <= payload;
    endtask
endclass

module tb;
    logic clk;
    my_if dut_if (.clk(clk));      // actual interface instance

    initial begin
        correct_driver drv = new(dut_if); // pass handle
        drv.drive(8'hAB);
    end
endmodule
```

**Interview summary:** Interface = hardware/static construct. Virtual interface = a typed pointer
to an interface instance, usable in classes. This distinction is fundamental to UVM.

---

### Q5. How do you parameterize an interface?

**Question:** Show a parameterized interface for an AXI-like bus where data width and address
width are configurable.

**Answer:**

```systemverilog
interface axi_if #(
    parameter int DATA_WIDTH = 32,
    parameter int ADDR_WIDTH = 32,
    parameter int STRB_WIDTH = DATA_WIDTH / 8
) (input logic clk, input logic rst_n);

    // Write address channel
    logic [ADDR_WIDTH-1:0]  awaddr;
    logic [2:0]             awprot;
    logic                   awvalid;
    logic                   awready;

    // Write data channel
    logic [DATA_WIDTH-1:0]  wdata;
    logic [STRB_WIDTH-1:0]  wstrb;
    logic                   wvalid;
    logic                   wready;

    // Write response channel
    logic [1:0]             bresp;
    logic                   bvalid;
    logic                   bready;

    modport master (
        input  clk, rst_n,
        input  awready, wready, bresp, bvalid,
        output awaddr, awprot, awvalid, wdata, wstrb, wvalid, bready
    );

    modport slave (
        input  clk, rst_n,
        input  awaddr, awprot, awvalid, wdata, wstrb, wvalid, bready,
        output awready, wready, bresp, bvalid
    );

endinterface

module top;
    logic clk, rst_n;

    axi_if #(.DATA_WIDTH(64), .ADDR_WIDTH(40)) axi64_bus (.clk(clk), .rst_n(rst_n));
    axi_if #(.DATA_WIDTH(32), .ADDR_WIDTH(32)) axi32_bus (.clk(clk), .rst_n(rst_n));

    my_axi_master master_inst (.bus(axi64_bus.master));
    my_axi_slave  slave_inst  (.bus(axi64_bus.slave));
endmodule
```

**Limitation:** A `virtual interface` for a parameterized interface must declare the same
parameters: `virtual axi_if #(64, 40) vif;`. You cannot have one virtual interface variable that
holds differently-parameterized instances -- each parameter combination is a distinct type.

---

## Intermediate

### Q6. Can an interface contain tasks and functions? How are they used?

**Question:** Show how tasks and functions defined inside an interface can be called from connected
modules, and why this is useful.

**Answer:**

```systemverilog
interface smart_bus_if (input logic clk, input logic rst_n);
    logic        valid;
    logic        ready;
    logic [31:0] data;
    logic [1:0]  resp;

    task automatic wait_ready(int timeout = 100);
        int count = 0;
        while (!ready) begin
            @(posedge clk);
            if (++count > timeout)
                $fatal(1, "wait_ready: timeout after %0d cycles", timeout);
        end
    endtask

    task automatic write_data(input logic [31:0] payload);
        @(posedge clk);
        valid <= 1'b1;
        data  <= payload;
        wait_ready();
        @(posedge clk);
        valid <= 1'b0;
    endtask

    function automatic bit is_error();
        return (resp == 2'b10 || resp == 2'b11);
    endfunction

    modport master (
        import write_data, wait_ready, is_error,
        input  clk, rst_n, ready, resp,
        output valid, data
    );
endinterface

module master_driver (smart_bus_if.master bus);
    task do_transaction(logic [31:0] d);
        bus.write_data(d);
        if (bus.is_error())
            $display("Error response received");
    endtask
endmodule
```

**Advantage:** Protocol-specific tasks live with the interface, not scattered across every module
that uses it. When the protocol changes, only the interface needs updating.

---

### Q7. What happens if you connect a module to an interface without specifying a modport?

**Question:** Is it legal to omit the modport in an interface connection? What are the implications?

**Answer:**

Yes, it is legal. A module can accept an interface port without specifying a modport:

```systemverilog
interface simple_if;
    logic a, b, c;
endinterface

// Without modport: all signals visible, no direction enforcement
module flexible_module (simple_if conn);
    assign conn.c = conn.a & conn.b; // can drive anything
endmodule

// With modport: direction enforced
module strict_module (simple_if.slave conn);
    // can only read/drive what the modport permits
endmodule
```

**Implications of omitting the modport:**
1. No direction checking: the module can drive any signal. A typo driving the wrong signal is not
   caught at compile time.
2. Portability risk: if the interface is refactored, generic connections may silently break.
3. Many lint tools flag interface connections without modports as bad practice.

**When omitting is acceptable:** Top-level testbench where full access is intentional. Even then,
modports with `inout` or monitor-only declarations are cleaner and self-documenting.

---

### Q8. How do interface arrays work and what are the constraints on their use?

**Question:** Demonstrate an array of interfaces and explain the constraints on their use in
modules and testbenches.

**Answer:**

```systemverilog
interface port_if (input logic clk);
    logic [7:0] data;
    logic       valid;
    logic       ready;
    modport master (output data, valid, input ready, input clk);
    modport slave  (input  data, valid, output ready, input clk);
endinterface

module multi_port_router #(parameter int N_PORTS = 4) (
    input logic clk,
    input logic rst_n
);
    port_if port_bus [N_PORTS] (.clk(clk));

    genvar i;
    generate
        for (i = 0; i < N_PORTS; i++) begin : port_gen
            endpoint_module ep (
                .clk   (clk),
                .rst_n (rst_n),
                .bus   (port_bus[i].slave)
            );
        end
    endgenerate
endmodule

// In a class (via virtual interface array):
class multi_monitor;
    virtual port_if vif [4];
    function new(virtual port_if _vif [4]);
        this.vif = _vif;
    endfunction
    task monitor_all();
        foreach (vif[i]) begin
            fork
                automatic int idx = i;
                forever @(posedge vif[idx].clk) begin
                    if (vif[idx].valid) $display("Port %0d: %h", idx, vif[idx].data);
                end
            join_none
        end
    endtask
endclass
```

**Constraints:**
1. All elements must be the same interface type (same name, same parameters).
2. The size must be a constant known at elaboration time.
3. Individual elements can be passed to modules by indexing: `port_bus[0]`.
4. The entire array cannot be passed as a single port -- you must index into it.

---

### Q9. How do you pass a virtual interface to a UVM component?

**Question:** Describe the standard pattern for distributing a virtual interface to UVM drivers
and monitors using `uvm_config_db`.

**Answer:**

```systemverilog
interface dut_if (input logic clk);
    logic [7:0] data;
    logic       valid;
    clocking cb @(posedge clk);
        input  data, valid;
    endclocking
    modport monitor_mp (clocking cb, input clk);
endinterface

// Top-level: instantiate and set in config_db
module tb_top;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    logic clk;
    dut_if dut_bus (.clk(clk));
    my_dut dut_inst (.clk(clk), .data(dut_bus.data), .valid(dut_bus.valid));

    initial begin
        // Set BEFORE run_test()
        uvm_config_db #(virtual dut_if)::set(
            null,
            "uvm_test_top.env.agent.*",
            "vif",
            dut_bus
        );
        run_test("my_test");
    end
endmodule

// Driver retrieves in build_phase
class my_driver extends uvm_driver #(my_seq_item);
    `uvm_component_utils(my_driver)
    virtual dut_if vif;

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db #(virtual dut_if)::get(this, "", "vif", vif))
            `uvm_fatal("CFG", "Virtual interface not found in config_db")
    endfunction
endclass
```

**Why config_db over direct passing:** UVM components are built dynamically; you cannot pass
constructor arguments. `config_db` decouples interface assignment from the component hierarchy
and allows one `set()` call to reach multiple agents via wildcard paths.

---

### Q10. Explain the difference between clocking block input skew and output skew.

**Question:** A clocking block is declared with `input #2 data` and `output #1 valid`. Describe
the timing and the purpose of each skew value.

**Answer:**

```
Clock:    ______________|‾‾‾‾‾‾|______________|‾‾‾‾‾‾|
                        posedge                posedge

input #2 data:
  Sampled at: posedge - 2 time units
  Purpose: read the stable pre-edge value; avoids the race condition
  of reading a signal that the DUT is changing at the same edge.

output #1 valid:
  Driven at:  posedge + 1 time unit
  Purpose: drive signals after the clock edge, giving the DUT a
  realistic input timing (not exactly on-clock glitch).
```

```systemverilog
interface timing_if (input logic clk);
    logic [7:0] data;
    logic       valid;

    clocking cb @(posedge clk);
        input  #2  data;   // sample 2 time units before posedge
        output #1  valid;  // drive 1 time unit after posedge
        // Without explicit skew: input=#1step, output=#0
    endclocking
endinterface

task automatic read_data(virtual timing_if vif, output logic [7:0] d);
    @(vif.cb);        // advance to next posedge
    d = vif.cb.data;  // reads the value sampled 2ns before posedge
endtask

task automatic assert_valid(virtual timing_if vif);
    @(vif.cb);
    vif.cb.valid <= 1'b1; // will be driven 1ns after posedge
endtask
```

**The `#1step` default for inputs** means "sample one time step before the active edge" --
effectively reading the pre-clock-edge value, before any procedural assignments execute at
that time step.

---

## Advanced

### Q11. How do you model bidirectional tri-state signals in an interface?

**Question:** Show how to model a bidirectional tri-state bus using an interface with an `inout`
signal and modports.

**Answer:**

```systemverilog
interface tristate_if (input logic clk);
    wire  [7:0] bus_data;  // Must be 'wire' for tri-state resolution
    logic       bus_oe;    // output enable

    modport master (
        input  clk,
        inout  bus_data,
        output bus_oe
    );

    modport slave (
        input  clk,
        inout  bus_data,
        input  bus_oe
    );
endinterface

module master_device (tristate_if.master bus);
    logic [7:0] tx_data;

    // Drive when OE high, else release to Z
    assign bus.bus_data = bus.bus_oe ? tx_data : 8'hZZ;

    always_ff @(posedge bus.clk) begin
        if (!bus.bus_oe)
            $display("Received: %h", bus.bus_data);
    end
endmodule

module slave_device (tristate_if.slave bus);
    logic [7:0] my_data = 8'hAB;
    assign bus.bus_data = !bus.bus_oe ? my_data : 8'hZZ;
endmodule
```

**Key rules:**
- The bidirectional signal must be `wire` inside the interface (supports multiple drivers via
  resolution; `logic` does not).
- Modport `inout` allows both reading and driving from the connected module.
- Each driver must implement the tri-state enable logic (`? data : 'hZ`).

---

### Q12. How do you define SVA properties inside an interface?

**Question:** Show how to write SystemVerilog Assertions (SVA) inside an interface and explain
the advantages.

**Answer:**

```systemverilog
interface valid_ready_if (input logic clk, input logic rst_n);
    logic        valid;
    logic        ready;
    logic [31:0] data;

    // Once valid is asserted, it must hold until ready is seen
    property valid_stability;
        @(posedge clk) disable iff (!rst_n)
        (valid && !ready) |=> valid;
    endproperty

    // Data must not be unknown during a handshake
    property data_known_on_handshake;
        @(posedge clk) disable iff (!rst_n)
        (valid && ready) |-> !$isunknown(data);
    endproperty

    assert_valid_stable:   assert property (valid_stability)
        else $error("valid deasserted before handshake");
    assert_data_known:     assert property (data_known_on_handshake)
        else $error("data unknown during handshake");
    cover_handshake:       cover property (
        @(posedge clk) disable iff (!rst_n)
        valid && ready
    );
endinterface
```

**Benefits of assertions in interfaces:**
- Assertions apply automatically to every module connected to this interface.
- No duplication across modules that use the bus.
- Protocol rules live with the protocol definition -- single point of maintenance.
- The cover property in the interface provides free functional coverage of the handshake.

---

### Q13. Explain the `bind` construct and its relationship to interfaces.

**Question:** Show how `bind` attaches assertions to a DUT without modifying the DUT source.

**Answer:**

`bind` inserts a module instance into the scope of another module or interface without modifying
the target. This is essential for verifying IP where you cannot or should not modify the RTL.

```systemverilog
module fifo_assertions #(parameter int DEPTH = 16) (
    input logic clk,
    input logic rst_n,
    input logic push, pop, full, empty,
    input logic [$clog2(DEPTH):0] count
);
    property no_push_when_full;
        @(posedge clk) disable iff (!rst_n)
        full |-> !push;
    endproperty

    property no_pop_when_empty;
        @(posedge clk) disable iff (!rst_n)
        empty |-> !pop;
    endproperty

    assert_no_overflow:  assert property (no_push_when_full)
        else $error("FIFO overflow");
    assert_no_underflow: assert property (no_pop_when_empty)
        else $error("FIFO underflow");
endmodule

// Bind to DUT -- signals in sync_fifo's scope are directly visible
bind sync_fifo fifo_assertions #(.DEPTH(32)) fifo_chk (
    .clk   (clk),
    .rst_n (rst_n),
    .push  (wr_en),
    .pop   (rd_en),
    .full  (full),
    .empty (empty),
    .count (fill_level)
);
```

**Use cases:** Adding formal properties to third-party IP, retrofitting assertions to legacy RTL,
keeping assertion code separate from design code.

---

### Q14. What are the rules for using `##` cycle delays in clocking blocks?

**Question:** Explain the `##N` cycle delay operator in the context of clocking blocks and show
correct usage.

**Answer:**

```systemverilog
interface clk_if (input logic clk);
    logic req;
    logic gnt;
    logic [7:0] data;

    clocking cb @(posedge clk);
        output #1 req, data;
        input  #1 gnt;
    endclocking
endinterface

// Using ## for multi-cycle delays
task automatic send_with_delay(virtual clk_if vif);
    // ## delays are only valid in clocking block context (or SVA sequences)
    @(vif.cb);           // wait 1 cycle
    vif.cb.req <= 1'b1;

    ##2 vif.cb.req;      // This is SVA sequence syntax -- not valid in tasks

    // Correct procedural way: use repeat/@
    repeat(2) @(vif.cb); // wait 2 more cycles
    vif.cb.req <= 1'b0;
endtask

// ## is valid in SVA sequences and properties:
interface with_sva (input logic clk, input logic rst_n);
    logic req, gnt;
    clocking cb @(posedge clk);
        input req, gnt;
    endclocking

    // req must be followed by gnt within 1-4 cycles
    property req_gnt_latency;
        @(posedge clk) disable iff (!rst_n)
        req |-> ##[1:4] gnt;
    endproperty
    assert_latency: assert property (req_gnt_latency);
endinterface
```

**Common mistake:** Using `##N` in a procedural task. It is only valid in SVA sequences and
properties. In tasks, use `repeat(N) @(clocking_block);` for multi-cycle delays.

---

### Q15. How do modport `import` and `export` differ for tasks?

**Question:** Explain the `import` and `export` keywords in modport declarations for tasks.

**Answer:**

```systemverilog
interface protocol_if (input logic clk);
    logic [31:0] data;
    logic        valid;
    logic        ready;

    // Task defined in the interface body -- available for import
    task automatic send(input logic [31:0] d);
        @(posedge clk);
        data  <= d;
        valid <= 1'b1;
        @(posedge clk iff ready);
        valid <= 1'b0;
    endtask

    modport master (
        input  clk, ready,
        output data, valid,
        import send       // this modport user CAN CALL 'send'
    );

    modport slave (
        input  clk, data, valid,
        output ready
        // 'send' not imported -- slave cannot call it
    );
endinterface

module master_module (protocol_if.master bus);
    task do_work(logic [31:0] payload);
        bus.send(payload); // legal: 'send' was imported
    endtask
endmodule

module slave_module (protocol_if.slave bus);
    // bus.send(x); // COMPILE ERROR: 'send' not in slave's import list
endmodule
```

**`export` (less common):** When a modport declares `export task_name`, the module connected via
that modport must provide an implementation of the task. Other modport users that `import` the
same task will call the exported implementation. This is an advanced pattern for protocol
abstraction layers.

**Summary:**
- `import task_name`: the connected module can call the interface-defined task.
- `export task_name`: the connected module provides the task implementation to the interface.
- Without either: the task is not accessible via that modport.

---

### Q16. What is the correct way to handle interface connections in a generate loop?

**Question:** Show how to connect N DUT instances to N interface instances using a generate loop
and manage them in the testbench.

**Answer:**

```systemverilog
module multi_dut_tb;
    parameter int N = 4;
    logic clk = 0;
    always #5 clk = ~clk;

    // Array of interface instances
    my_if bus_arr [N] (.clk(clk));

    // Generate loop to instantiate DUTs
    genvar i;
    generate
        for (i = 0; i < N; i++) begin : dut_gen
            my_dut #(.ID(i)) dut_inst (.bus(bus_arr[i].slave));
        end
    endgenerate

    // Testbench: array of virtual interfaces
    virtual my_if vif_arr [N];

    initial begin
        // Assign each virtual interface
        foreach (vif_arr[k]) begin
            vif_arr[k] = bus_arr[k];
        end

        // Drive all DUTs in parallel
        fork
            begin drive_dut(vif_arr[0], 8'hA0); end
            begin drive_dut(vif_arr[1], 8'hB0); end
            begin drive_dut(vif_arr[2], 8'hC0); end
            begin drive_dut(vif_arr[3], 8'hD0); end
        join
    end

    task automatic drive_dut(virtual my_if vif, logic [7:0] data);
        @(posedge vif.clk);
        vif.data  <= data;
        vif.valid <= 1'b1;
        @(posedge vif.clk);
        vif.valid <= 1'b0;
    endtask
endmodule
```

**Common pitfall:** `foreach` in a generate block is not allowed. Use `genvar` with
`for (i = 0; i < N; i++)` for generate loops. `foreach` in the `initial` block is legal
because it is procedural code.

---

### Q17. Can you have multiple clocking blocks in one interface? When would you need this?

**Question:** Show an interface with multiple clocking blocks and explain the use case for each.

**Answer:**

```systemverilog
interface multi_clk_if (
    input logic clk_wr,   // write clock domain
    input logic clk_rd,   // read clock domain
    input logic rst_n
);
    // Write-side signals
    logic [31:0] wr_data;
    logic        wr_valid;
    logic        wr_ready;

    // Read-side signals
    logic [31:0] rd_data;
    logic        rd_valid;
    logic        rd_ready;

    // Clocking block for write-side testbench driver
    clocking wr_cb @(posedge clk_wr);
        output #1 wr_data, wr_valid;
        input  #1 wr_ready;
    endclocking

    // Clocking block for read-side testbench driver
    clocking rd_cb @(posedge clk_rd);
        input  #1 rd_data, rd_valid;
        output #1 rd_ready;
    endclocking

    // Clocking block for write-side monitor
    clocking wr_mon @(posedge clk_wr);
        input #1 wr_data, wr_valid, wr_ready;
    endclocking

    modport wr_driver  (clocking wr_cb, input rst_n);
    modport rd_driver  (clocking rd_cb, input rst_n);
    modport wr_monitor (clocking wr_mon, input rst_n);
endinterface
```

**Use case:** Async FIFO verification. The write clock and read clock are independent; each
requires its own clocking block to correctly sample and drive signals without cross-domain races.
Multiple clocking blocks in one interface keep all the bus signals together while supporting
multi-clock verification.
