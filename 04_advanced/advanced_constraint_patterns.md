# Advanced Constraint Patterns

## Overview

Advanced constraint patterns enable sophisticated stimulus generation beyond basic random value ranges. Mastering these patterns is essential for generating complex, realistic, and targeted stimulus in verification.

## Core Concepts

### Implication Constraints

Implication constraints express conditional relationships between fields.

```systemverilog
class packet;
  rand bit [31:0] addr;
  rand bit [7:0] burst_len;
  rand bit [1:0] burst_type;

  constraint aligned_burst {
    (burst_type == INCR) -> (burst_len > 1);
    (burst_type == FIXED) -> (burst_len == 1);
  }
endclass
```

### Equivalence and Bidirectional Implications

Equivalence constraints express "if and only if" relationships.

```systemverilog
class config;
  rand bit enable_parity;
  rand bit [7:0] parity_bits;

  constraint parity_valid {
    (enable_parity == 1'b1) -> (parity_bits != 0);
    (parity_bits != 0) -> (enable_parity == 1'b1);
  }
endclass
```

### Foreach Constraints

Foreach loops enable constraints on array elements.

```systemverilog
class packet;
  rand bit [7:0] payload [16];

  constraint payload_valid {
    foreach (payload[i])
      payload[i] != 8'h00 && payload[i] != 8'hFF;
  }
endclass
```

### Subset and Inside Constraints

Restrict values to specific sets.

```systemverilog
class packet;
  rand bit [3:0] packet_type;
  rand bit [15:0] port;

  constraint valid_types {
    packet_type inside {0, 1, 5, 8, 12};
  }

  constraint valid_ports {
    port inside {[80:85], [443:443], 8080};
  }
endclass
```

### Relationship Constraints

Express relationships between multiple fields.

```systemverilog
class transaction;
  rand int start_addr;
  rand int size;
  rand int end_addr;

  constraint addr_relationship {
    end_addr == (start_addr + size - 1);
    start_addr < end_addr;
    size > 0 && size <= 4096;
  }
endclass
```

### Soft Constraints

Soft constraints are hints to the solver; violations produce warnings but allow randomisation.

```systemverilog
class weighted_packet;
  rand bit [7:0] type_field;

  constraint type_dist {
    soft type_field dist {
      0 := 50,
      1 := 30,
      2 := 20
    };
  }
endclass
```

### Unique and Uniqueness

Enforce uniqueness of values across arrays.

```systemverilog
class sequence;
  rand bit [7:0] values [10];

  constraint all_unique {
    unique {values};
  }
endclass
```

### Constraint Inheritance and Composition

Derived classes can add or override constraints.

```systemverilog
class base_packet;
  rand bit [31:0] addr;

  constraint addr_aligned {
    addr % 4 == 0;  // 4-byte aligned
  }
endclass

class extended_packet extends base_packet;
  rand bit [7:0] data;

  constraint data_valid {
    data != 0;
  }

  constraint addr_constraint_override {
    addr % 8 == 0;  // Stricter: 8-byte aligned
  }
endclass
```

### Pre- and Post-Randomisation

Pre- and post-randomisation methods refine constraint satisfaction.

```systemverilog
class packet;
  rand int a, b, c;
  int sum;

  constraint sum_limit {
    a + b + c <= 100;
  }

  function void post_randomize();
    sum = a + b + c;
    $display("Sum: %0d", sum);
  endfunction
endclass
```

### Conditional Constraints with solve Before

The `solve...before` keyword specifies constraint solving order.

```systemverilog
class matrix;
  rand int rows, cols;
  rand int data [];

  constraint size_before_data {
    solve rows, cols before data;
    data.size() == rows * cols;
  }
endclass
```

## Advanced Patterns

### Constraint-Based Scenario Generation

```systemverilog
class scenario_packet extends packet;
  typedef enum {NORMAL, STRESS, EDGE_CASE} scenario_t;
  scenario_t scenario;

  constraint scenario_constraints {
    if (scenario == NORMAL)
      addr inside {[0:'h0FFF_FFFF]};
    else if (scenario == STRESS)
      addr inside {['h1000_0000:'hFFFF_FFFF]};
    else
      addr % ('h1000_0000) == 0;
  }
endclass
```

### Correlation Constraints

Express complex relationships between fields.

```systemverilog
class correlated_data;
  rand bit [15:0] x, y;

  constraint correlation {
    (x > 1000) -> (y < 100);
    (x < 100) -> (y > 1000);
  }
endclass
```

## Constraint Solver Behavior

The constraint solver attempts to satisfy all active constraints. Knowledge of solver algorithms helps diagnose issues:

- **SAT Solvers**: Some tools use satisfiability solvers
- **Infeasible Constraints**: Contradictory constraints cause randomisation failure
- **Solver Limits**: Some constraints are computationally expensive

## Debugging Constraint Issues

```systemverilog
// Check if randomisation succeeds
if (!packet.randomize()) begin
  `uvm_error("CSTR_FAIL", "Constraint randomisation failed")
end

// Use randomize with constraints to diagnose
if (!packet.randomize() with {addr < 32'h1000;}) begin
  `uvm_error("CONSTRAINT", "Constraint conflict detected")
end
```

## Key Interview Topics

1. Implication and equivalence constraints
2. Foreach and array constraints
3. Inside and subset constraints
4. Soft constraints and weighting
5. Constraint inheritance and composition
6. Solver ordering and solve...before
7. Infeasibility detection and debugging
8. Performance considerations for complex constraints
9. Post-randomisation processing

## Further Reading

- IEEE 1800-2017 Section 18: Constraints and Randomisation
- Constraint solver documentation for your tool
- Professional verification methodology guides
