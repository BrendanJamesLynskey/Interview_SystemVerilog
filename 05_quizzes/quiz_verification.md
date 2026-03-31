# Verification Features Quiz

## Overview

This quiz tests understanding of constrained random verification, assertions, coverage, and object-oriented programming in SystemVerilog.

## Questions

### Question 1: Randomisation vs. Simulation

**Question**: Explain why constrained random stimulus is more effective than directed test cases for complex designs.

**Answer**:
1. **State space exploration**: Random stimulus covers more of the design's state space than manually written tests. Complex designs have vast state spaces; directed tests hit only specific paths.
2. **Corner case discovery**: Random generation often finds corner cases engineers miss in directed testing.
3. **Regression efficiency**: One parameterised random test can replace hundreds of directed tests.
4. **Coverage metrics**: Functional coverage shows whether all scenarios have been exercised; directed tests don't provide this feedback.
5. **Maintainability**: Adding constraints to existing sequences is easier than creating new directed tests.

Random stimulus is most effective when paired with constraints that guide generation toward interesting scenarios.

### Question 2: Constraint Solver Failures

**Question**: This randomisation fails. What is the problem and how would you fix it?

```systemverilog
class packet;
  rand bit [7:0] x, y;

  constraint relationship {
    x > y;
    y > x;  // Contradicts previous constraint
  }
endclass

initial begin
  packet p = new();
  if (!p.randomize())
    $display("Randomisation failed");  // This always executes
end
```

**Answer**:
The constraints are contradictory: x > y AND y > x cannot both be true. The solver fails because the constraint system is unsolvable.

Fix: Determine the intended relationship and fix the constraints:
```systemverilog
constraint relationship {
  x > y;  // Remove the contradicting constraint
}
```

Or use implication if the relationship is conditional:
```systemverilog
constraint relationship {
  if (some_flag == 1)
    x > y;
  else
    y > x;
}
```

### Question 3: Coverage vs. Code Coverage

**Question**: Why is functional coverage more important than code coverage for verification sign-off?

**Answer**:
- **Code coverage**: Measures structural coverage (lines executed, branches taken). High code coverage doesn't guarantee functional correctness.
- **Functional coverage**: Measures whether design requirements have been verified. Directly linked to specification and testplan.

Example: Code coverage may show all branches of a state machine executed, but functional coverage verifies all valid state transitions and corner cases within each state.

Functional coverage sign-off criteria:
- All specified scenarios exercised
- All cross-coverage combinations hit
- Interesting corner cases covered

### Question 4: Immediate vs. Concurrent Assertions

**Question**: What is the difference, and when would you use each?

**Answer**:
- **Immediate**: Evaluated synchronously within procedural code. Check current state/values.
  ```systemverilog
  always @(posedge clk)
    assert (valid_state) else $error("Invalid state");
  ```
  Use: Runtime checks of protocol rules, data validity

- **Concurrent**: Evaluated asynchronously across time. Specify temporal relationships.
  ```systemverilog
  property valid_handshake;
    @(posedge clk) valid |-> ##1 ready;
  endproperty
  assert property (valid_handshake);
  ```
  Use: Protocol specifications, timing constraints, temporal properties

### Question 5: Assertion Coverage vs. Functional Coverage

**Question**: Should assertions and coverage serve the same purpose?

**Answer**:
No, they are complementary:

**Assertions**: Check correctness. Detect violations and flag errors. Answer: "Did the design violate any rules?"

**Coverage**: Measures thoroughness. Identify missing scenarios. Answer: "Did we exercise all interesting scenarios?"

Example:
- Assertion: "Write address never exceeds 32'h0FFF_FFFF"
- Coverage: "Did we exercise writes to low, mid, and high address ranges?"

A design may pass all assertions (no violations) but have low coverage (some scenarios untested).

### Question 6: Bin Design in Coverage

**Question**: You have a 32-bit address field. How would you partition it for coverage?

**Answer**:
Simple partitioning by range:
```systemverilog
coverpoint addr {
  bins low    = {[0:'h0FFF_FFFF]};
  bins mid    = {['h1000_0000:'h7FFF_FFFF]};
  bins high   = {['h8000_0000:'hFFFF_FFFF]};
}
```

Better approach: Use meaningful address regions:
```systemverilog
coverpoint addr {
  bins dram   = {['h0000_0000:'h0FFF_FFFF]};
  bins cache  = {['h1000_0000:'h1FFF_FFFF]};
  bins mmio   = {['h2000_0000:'h3FFF_FFFF]};
  bins rsvd   = {['h4000_0000:'hFFFF_FFFF]};
}
```

Or use wildcard bins for efficiency:
```systemverilog
coverpoint addr {
  bins regions[] = {[0:'h0FFF_FFFF], ['h1000_0000:'h1FFF_FFFF]};
}
```

Choose bins based on design functionality, not just ranges.

### Question 7: Class Inheritance in Testbenches

**Question**: Design a hierarchy for packet classes with READ and WRITE specialisations.

**Answer**:
```systemverilog
class packet_base extends uvm_object;
  rand bit [31:0] addr;
  rand bit [7:0] data;

  constraint addr_valid { addr < 32'h0001_0000; }
endclass

class read_packet extends packet_base;
  constraint read_only {
    data == 0;  // READ packets have no data
  }
endclass

class write_packet extends packet_base;
  constraint write_required {
    data != 0;  // WRITE packets must have data
  }
endclass
```

Benefits:
- Common constraints in base class
- Specialised constraints in derived classes
- Single parameterised testbench for both types
- Inheritance improves maintenance

### Question 8: Constraint Inheritance

**Question**: Will the following code work as intended?

```systemverilog
class base_config;
  rand int value;
  constraint c1 { value > 0; }
endclass

class derived_config extends base_config;
  constraint c1 { value < 100; }  // Override
endclass
```

**Answer**:
The derived class constraint does NOT override the base constraint; both are active. The resulting constraint is the intersection:
- value > 0 (from base)
- value < 100 (from derived)
- Result: 0 < value < 100

To replace a constraint, use a different name:
```systemverilog
class derived_config extends base_config;
  constraint value_range { value < 100; }
endclass
```

Or disable the base constraint:
```systemverilog
class derived_config extends base_config;
  constraint c1 { value inside {[1:99]}; }  // Effectively tightens base
endclass
```

### Question 9: Cross Coverage Explosion

**Question**: You have 5 cover points with 10 bins each. Cross coverage could require 100,000 bins. How would you manage this?

**Answer**:
1. **Selective crossing**: Cross only relevant cover points, not all:
   ```systemverilog
   cross packet_type, priority;  // Only these two
   ```

2. **Explicit cross bins**: Define interesting combinations only:
   ```systemverilog
   cross addr_region, burst_type {
     bins interesting = binsof(addr_region.dram) && binsof(burst_type.incr);
     ignore_bins others = !interesting;
   }
   ```

3. **Wildcard bins**: Group bins together:
   ```systemverilog
   cross packet_type, addr {
     wildcard bins read_low = binsof(packet_type) && binsof(addr) matches {[0:'h0FFF]};
   }
   ```

4. **Separate covergroups**: Monitor related fields in different groups:
   ```systemverilog
   covergroup addr_coverage;
     // Address-specific coverage
   endgroup

   covergroup type_coverage;
     // Type-specific coverage
   endgroup
   ```

Focus on coverage goals, not comprehensive bin explosion.

### Question 10: Class Copy and Clone

**Question**: Explain the difference between assignment and cloning for objects, and demonstrate when each is appropriate.

**Answer**:
```systemverilog
packet p1 = new();
packet p2 = p1;           // Assignment: p2 refers to same object as p1
packet p3 = p1.clone();   // Clone: p3 is a separate copy of p1's data

p2.data = 8'hFF;  // Modifies p1 too (same object)
p3.data = 8'hAA;  // Modifies only p3
```

**Assignment**: Use when you need to share object references. Example: storing pointer to collected transaction.

```systemverilog
class monitor;
  packet last_pkt;  // Reference to last packet

  function void collect(packet pkt);
    last_pkt = pkt;  // Share reference
  endfunction
endclass
```

**Clone**: Use when you need independent copies. Example: storing expected and actual packets for comparison.

```systemverilog
class scoreboard;
  packet expected, actual;

  function void predict(packet pkt);
    expected = pkt.clone();  // Independent copy for later comparison
  endfunction
endclass
```

## Summary

Key verification takeaways:
- Constrained random stimulus is efficient for complex design verification
- Assertions detect violations; coverage measures completeness
- Functional coverage is essential for sign-off
- Class inheritance enables reusable stimulus
- Constraint composition is powerful but requires understanding solver behaviour
- Object copying vs. referencing has important semantic implications
