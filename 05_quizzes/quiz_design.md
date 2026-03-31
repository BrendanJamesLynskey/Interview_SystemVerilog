# Design Features Quiz

## Overview

This quiz tests understanding of SystemVerilog design fundamentals: data types, procedural blocks, interfaces, packages, and HDL best practices.

## Questions

### Question 1: Data Types and Type Safety

**Question**: What is the key advantage of using `logic` over `wire` for design code, and what is the advantage of using `bit` in verification code?

**Answer**:
- `logic` can be driven from multiple procedural blocks and models realistic hardware with 4-state values (0, 1, X, Z). It's safer than `wire` because it catches multiple drivers at compile time in many tools.
- `bit` is 2-state only, which is appropriate for verification where we control all sources. It's simpler and faster than `logic` in testbenches where we never need X or Z values.

### Question 2: Always Block Correctness

**Question**: Identify the issues in the following code and explain how to fix them:

```systemverilog
always @(posedge clk) begin
  result = a & b | c;  // Issue here
  next_value = result + 1;
end
```

**Answer**:
Issue: Using blocking assignments (=) in sequential logic (always @(posedge clk)). This causes:
- Simulation timing issues (assignments execute immediately)
- Potential race conditions when variables are used in combinational logic
- Synthesis/simulation mismatch

Fix: Use non-blocking assignments (<= ) for sequential logic:
```systemverilog
always_ff @(posedge clk) begin
  result <= a & b | c;
  next_value <= result + 1;
end
```

### Question 3: Enumeration Design

**Question**: Why is using enumerations better than using integer constants for state machines?

**Answer**:
Enumerations provide:
1. Type safety: State variables can only hold defined enum values; invalid values are caught
2. Readability: Code is self-documenting with meaningful state names
3. Synthesis verification: Tools can verify all states are handled
4. Debugging: Waveform viewers display state names instead of binary values
5. Maintainability: Adding states is localised to enum definition

### Question 4: Package Scope

**Question**: What are the differences between these two import styles, and when should each be used?

```systemverilog
import axi_pkg::*;
import axi_pkg::axi_item;
```

**Answer**:
- `import axi_pkg::*` (wildcard): Imports all package contents into current scope. Use at module level for ease but be aware of namespace pollution.
- `import axi_pkg::axi_item` (explicit): Imports only specified item. More explicit and safer for large packages with many definitions. Reduces namespace conflicts.

Best practice: Use explicit imports in production code to avoid accidentally using unintended package items.

### Question 5: Interface Modports

**Question**: Explain the purpose of modports and provide an example where they improve design correctness.

**Answer**:
Modports define directional views of interface signals from different perspectives. Example:

```systemverilog
interface axi_if;
  logic [31:0] awaddr;
  logic awvalid;
  logic awready;

  modport master (output awaddr, awvalid, input awready);
  modport slave (input awaddr, awvalid, output awready);
endinterface
```

Benefits:
- **Type safety**: Master can only drive outputs, preventing accidental connections
- **Readability**: Clear which signals are inputs vs. outputs from each perspective
- **Error prevention**: Tools catch invalid assignments at compile time
- **Documentation**: Signal directions are self-documenting

### Question 6: Parameter vs. Localparam

**Question**: When should you use `parameter` vs. `localparam`?

**Answer**:
- `parameter`: Can be overridden at instantiation or via config_db. Use for values that may vary between instances.
- `localparam`: Cannot be overridden. Use for derived values and constants internal to the module.

Example:
```systemverilog
module fifo #(
  parameter int DATA_WIDTH = 32,  // Can be overridden
  parameter int DEPTH = 16        // Can be overridden
) (
  // ...
);
  localparam int PTR_WIDTH = $clog2(DEPTH);  // Derived, not overridable
endmodule
```

### Question 7: Blocking vs. Non-blocking in Testbenches

**Question**: Can you use non-blocking assignments in testbench procedural code? Why or why not?

**Answer**:
Non-blocking assignments can be used but are not recommended in testbenches. Reasons:

- **No benefit**: Testbenches don't model hardware timing; we directly control execution order
- **Confusion**: Non-blocking in testbenches makes code harder to understand
- **No synchronisation needed**: Unlike hardware, we control when assignments take effect
- **Standard practice**: Testbenches use blocking assignments for clarity

Exception: Use non-blocking in assertions and protocol monitoring where synchronisation is relevant.

### Question 8: Combinational Logic Errors

**Question**: Identify the issue in this combinational logic code:

```systemverilog
always_comb begin
  y = 1'b0;
  if (sel[1])
    y = a & b;
  if (sel[0])
    y = c | d;  // Issue if both sel bits are high
end
```

**Answer**:
If both sel[1] and sel[0] are high, the second assignment overwrites the first. This may not be the intended behaviour.

Fix options:
1. Use `if-else` for mutually exclusive cases
2. Use conditional operator: `y = sel[1] ? (a & b) : (c | d)`
3. Verify intended behaviour and document

### Question 9: Sensitivity Lists

**Question**: Why is this sensitivity list problematic?

```systemverilog
always @(a, b, c) begin
  result = a & b | c;
end
```

**Answer**:
The sensitivity list is incomplete. If 'd' participates in the logic, it must also be in the list. Missing signals cause:
- Simulation/synthesis mismatch
- Tool warnings or errors
- Difficult-to-debug timing issues

Fix: Use `always @(*)` or include all inputs: `always @(a, b, c, d)`

### Question 10: Parameterised Interface Usage

**Question**: How would you create a parameterised interface for a bus with configurable address and data widths?

**Answer**:
```systemverilog
interface axi_bus #(
  parameter int ADDR_WIDTH = 32,
  parameter int DATA_WIDTH = 64
) (input logic clk);
  logic [ADDR_WIDTH-1:0] awaddr;
  logic [DATA_WIDTH-1:0] wdata;
  // ... more signals
endinterface

// Instantiation with parameters
axi_bus #(.ADDR_WIDTH(48), .DATA_WIDTH(128)) bus_inst (clk);
```

Parameters enable single interface definition with various configurations.

## Summary

Key design takeaways:
- Use language features for safety and clarity
- Prefer synthesis-safe coding (always_ff, always_comb)
- Enumerations improve code quality and debugging
- Modports add type safety to interfaces
- Blocking vs. non-blocking assignments have specific, correct use cases
