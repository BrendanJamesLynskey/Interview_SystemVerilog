# Randomisation and Constraints in SystemVerilog

## Overview

Constrained-random verification (CRV) is the primary stimulus generation methodology in modern
functional verification. SystemVerilog provides a rich constraint language: `rand`/`randc`
keywords, constraint blocks, inline constraints, distributions (`dist`), implications (`->`),
solve-before ordering, soft constraints, and `pre_randomize`/`post_randomize` callbacks. Every
senior verification engineer must be fluent in all of these features.

---

## Fundamentals

### Q1. What is the difference between `rand` and `randc`?

**Question:** Explain `rand` and `randc`. In what situation would you choose `randc` over `rand`?

**Answer:**

`rand` marks a variable for unconstrained (or constrained) uniform random generation. Each call
to `randomize()` independently picks a value from the legal distribution -- the same value can
appear on consecutive calls.

`randc` (random cyclic) generates each value in the declared type's range exactly once before
repeating. It is equivalent to shuffling a deck of cards: every card is dealt before reshuffling.

```systemverilog
class rand_demo;
    rand  logic [2:0] uniform_val;  // Same value may repeat each randomize()
    randc logic [2:0] cyclic_val;   // Each of 0..7 appears once before repeating
endclass

module tb ();
    rand_demo obj = new();
    initial begin
        $display("=== rand (uniform) ===");
        repeat (12) begin
            assert (obj.randomize());
            $write("%0d ", obj.uniform_val);  // May repeat: e.g. 3 5 3 1 7 ...
        end
        $display("");

        $display("=== randc (cyclic) ===");
        repeat (16) begin
            assert (obj.randomize());
            $write("%0d ", obj.cyclic_val);   // 0..7 once, then 0..7 again
        end
        $display("");
    end
endmodule
```

**When to use `randc`:**
- Exhaustive scenario coverage in a minimum number of transactions (e.g., exercising all 16
  register addresses before any repeats).
- Stimulus where repeating before completion of a full sweep is undesirable.
- Small value spaces (3-4 bits): `randc` on a 32-bit field would require 2^32 randomisations
  before cycling, which is impractical.

**Limitation:** `randc` cannot be used with arrays. You must use `rand` for dynamic arrays and
queues, and implement your own shuffle if cyclic behaviour is required.

---

### Q2. How is a constraint block declared and what are the operator precedences inside constraints?

**Question:** Show the syntax for constraint blocks. Describe which SystemVerilog operators are
valid inside a constraint expression.

**Answer:**

```systemverilog
class network_packet;
    rand logic [31:0] src_ip;
    rand logic [31:0] dst_ip;
    rand logic [15:0] src_port;
    rand logic [15:0] dst_port;
    rand logic [7:0]  ttl;
    rand logic [1:0]  protocol;  // 0=UDP 1=TCP 2=ICMP

    // Constraint: src and dst must differ
    constraint unique_endpoints {
        src_ip != dst_ip;
    }

    // Constraint: private IP ranges only
    constraint private_ips {
        src_ip inside {
            [32'h0A00_0000 : 32'h0AFF_FFFF],  // 10.0.0.0/8
            [32'hAC10_0000 : 32'hAC1F_FFFF],  // 172.16.0.0/12
            [32'hC0A8_0000 : 32'hC0A8_FFFF]   // 192.168.0.0/16
        };
    }

    // Constraint: valid port ranges depend on protocol
    constraint port_ranges {
        // Implication: if UDP, use ephemeral ports
        (protocol == 2'b00) -> (src_port > 16'd1023);
        // Implication: if TCP, full port range
        (protocol == 2'b01) -> (src_port inside {[1:65535]});
        // Destination port: well-known range
        dst_port inside {[1:1023]};
    }

    // Constraint: TTL must be reasonable (not 0, not max)
    constraint ttl_range {
        ttl inside {[1:128]};
    }

    // Constraint: bitwise and arithmetic operators are legal
    constraint aligned {
        // src_ip lower byte must be nonzero (not a network address)
        src_ip[7:0] != 8'h00;
        // dst_ip must be non-broadcast
        dst_ip[7:0] != 8'hFF;
    }

endclass
```

**Legal operators inside constraint expressions:**

| Category | Operators |
|----------|-----------|
| Relational | `<`, `<=`, `>`, `>=`, `==`, `!=`, `===`, `!==` |
| Logical | `&&`, `\|\|`, `!` |
| Bitwise | `&`, `\|`, `^`, `~` |
| Arithmetic | `+`, `-`, `*`, `/`, `%` |
| Shift | `<<`, `>>` |
| Concatenation | `{ }` |
| Conditional | `? :` |
| Set membership | `inside { }` |
| Distribution | `dist { }` |
| Implication | `->` |

**Not legal inside constraints:** `#` (delay), system tasks, function calls with side effects,
most string operations.

---

### Q3. How does the `inside` operator work in constraints?

**Question:** Show the full syntax of `inside` in constraints. Can it be negated? Can it use
variables?

**Answer:**

`inside` tests whether a value is within a set of values or ranges. It can be used in constraint
expressions and in ordinary conditional expressions.

```systemverilog
class addr_generator;
    rand logic [31:0] addr;
    rand logic [7:0]  region;

    // Inside with literal ranges
    constraint addr_c {
        addr inside {
            [32'h0000_0000 : 32'h0FFF_FFFF],   // Region 0
            [32'h2000_0000 : 32'h2FFF_FFFF],   // Region 2
            32'h4000_0000                        // Exact value
        };
    }

    // Negated inside: addr must NOT be in the excluded range
    constraint not_reserved {
        !(addr inside {[32'hFFFF_0000 : 32'hFFFF_FFFF]});
    }

    // Inside with a variable set (SystemVerilog 2012+)
    logic [7:0] valid_regions[] = '{8'd0, 8'd2, 8'd5, 8'd7};
    constraint region_c {
        region inside {valid_regions};
    }

endclass

// In procedural code (not just in constraints):
module tb ();
    logic [7:0] x = 8'd42;
    initial begin
        if (x inside {[8'd40:8'd50], 8'd60}) begin
            $display("x is in the set");
        end
    end
endmodule
```

**Common mistake:** Candidates sometimes write `inside` for the exclusive interpretation. Note
that `inside {[a:b]}` includes both endpoints a and b (it is a closed interval). To exclude an
endpoint, add a separate constraint: `addr != 32'h0FFF_FFFF`.

---

### Q4. How does the `dist` operator control probability distributions?

**Question:** Explain the `:=` and `:/` weight forms of `dist`. When would you use each?

**Answer:**

The `dist` operator assigns weights to values or ranges. There are two weight forms:

- `:=` (item weight): Each item or range element gets the given weight. If a range `[a:b]` gets
  weight W, the total weight for the range is `W * (b-a+1)`.
- `:/` (range weight): The given weight is *divided equally* among all elements in the range.

```systemverilog
class traffic_gen;
    rand logic [3:0] packet_type;
    rand logic [7:0] burst_length;

    // := assigns weight to each individual item/element:
    //   type 0: weight 60  (60%)
    //   type 1: weight 30  (30%)
    //   types 2,3,4: weight 5 each  => 5+5+5 = 15% total, 5% each
    //   total = 60 + 30 + 5 + 5 + 5 = 105 (normalised to 100%)
    constraint packet_type_dist {
        packet_type dist {
            4'd0          := 60,
            4'd1          := 30,
            [4'd2 : 4'd4] := 5   // Each value gets weight 5 (15% total)
        };
    }

    // :/ divides the weight across all elements in the range:
    //   Single transfers (1): 50% total
    //   Short (2-4): 30% total, 10% each (30/3)
    //   Long (5-16): 20% total, ~1.8% each (20/12)
    constraint burst_length_dist {
        burst_length dist {
            8'd1          :/ 50,   // 50% chance of length 1
            [8'd2  : 8'd4]  :/ 30, // 30% total across 3 values (10% each)
            [8'd5  : 8'd16] :/ 20  // 20% total across 12 values (~1.67% each)
        };
    }

endclass
```

**Key difference summary:**

| Syntax | Meaning |
|--------|---------|
| `val := W` | Each occurrence of `val` has weight W |
| `[a:b] := W` | Each element from a to b has weight W (total = W*(b-a+1)) |
| `val :/ W` | `val` has weight W (same as `:=` for a single element) |
| `[a:b] :/ W` | Total weight for the range is W; divided equally among elements |

---

### Q5. How do implication constraints (`->`) work? What is the difference between implication and `if-else` in constraints?

**Question:** Show the equivalence between `->` and `if-else` in constraint blocks, and explain the
directionality of implication.

**Answer:**

Implication `A -> B` means "if A is true, then B must be true." It is equivalent to `(!A) || B`.
When A is false, B can be anything (the implication is vacuously true).

```systemverilog
class configurable_burst;
    rand logic [1:0]  burst_type;   // 0=FIXED, 1=INCR, 2=WRAP
    rand logic [7:0]  burst_len;    // Number of beats
    rand logic [31:0] start_addr;

    // Implication: WRAP bursts require power-of-2 lengths
    constraint wrap_requires_pow2 {
        (burst_type == 2'd2) -> (burst_len inside {8'd1, 8'd2, 8'd4, 8'd8, 8'd16});
    }

    // Equivalent using if-else inside constraint:
    constraint wrap_requires_pow2_v2 {
        if (burst_type == 2'd2) begin
            burst_len inside {8'd1, 8'd2, 8'd4, 8'd8, 8'd16};
        end
        // If burst_type != 2 (WRAP), no restriction on burst_len
    }

    // Two-way: FIXED bursts always have length 1
    constraint fixed_is_single {
        (burst_type == 2'd0) -> (burst_len == 8'd1);
        (burst_len  == 8'd1) -> (burst_type inside {2'd0, 2'd1}); // FIXED or INCR-1
    }

    // If-else in constraint: handles all branches explicitly
    constraint addr_alignment {
        if (burst_type == 2'd0) begin
            // FIXED: any alignment
            start_addr[1:0] == 2'b00;  // word-aligned minimum
        end else if (burst_type == 2'd1) begin
            // INCR: aligned to transfer size (4 bytes for simplicity)
            start_addr[1:0] == 2'b00;
        end else begin
            // WRAP: start address must be aligned to (beat_size * burst_len)
            // Simplified: 4-byte aligned, then pow-2 constraint handles the rest
            start_addr[1:0] == 2'b00;
        end
    }

endclass
```

**Important:** The constraint solver treats implication as a Boolean formula. When the solver
picks `burst_type`, it may need to jointly solve `burst_len` to satisfy the implication. This can
slow down the solver if the implication chain is deep. Use `solve ... before ...` if ordering
matters (see Q8).

---

### Q6. What are inline constraints (`.randomize() with { }`) and when should they be used?

**Question:** Demonstrate inline constraints. How do they interact with class-level constraints?

**Answer:**

Inline constraints are constraint expressions added at the call site of `randomize()`, scoped to
that call only. They are ANDed with all active class-level constraints.

```systemverilog
class packet;
    rand logic [31:0] addr;
    rand logic [7:0]  length;
    rand logic [1:0]  priority;

    constraint addr_c    { addr[1:0] == 2'b00; }   // Word-aligned
    constraint length_c  { length inside {[1:64]}; }

endclass

module tb ();
    packet p = new();
    initial begin
        // Normal randomisation -- uses class constraints only
        assert (p.randomize());
        $display("Normal: addr=%08h len=%0d prio=%0d", p.addr, p.length, p.priority);

        // Inline: add extra constraint for this call only
        // addr must be in the high range AND still word-aligned (from class constraint)
        assert (p.randomize() with {
            addr inside {[32'hF000_0000 : 32'hFFFF_FFFF]};
            priority == 2'd3;   // Force highest priority
        });
        $display("High-pri: addr=%08h len=%0d prio=%0d", p.addr, p.length, p.priority);

        // Inline can tighten but NOT relax class constraints
        // This would FAIL if it contradicts addr_c: addr[1:0] == 2'b00
        // (Fortunately the range F000_0000..FFFF_FFFF includes word-aligned values)

        // Randomise only specific fields -- others stay at current value
        assert (p.randomize(addr) with { addr[11:0] == 12'h000; });
        // length and priority are NOT changed by this call
    end
endmodule
```

**When to use inline constraints:**
- Testcase-specific scenarios where modifying the class would affect all tests.
- Directed stress: "send 100 packets all to address region X."
- Temporary constraint tightening without subclassing.

**Pitfall:** Inline constraints that contradict class constraints make the solver fail silently
(returns 0). Always check the return value of `randomize()`.

---

### Q7. What are `pre_randomize` and `post_randomize` callbacks?

**Question:** Explain the `pre_randomize` and `post_randomize` functions. Give a realistic example
of each.

**Answer:**

`pre_randomize()` is called automatically by the simulator *before* the constraint solver runs.
`post_randomize()` is called *after* the solver has populated all `rand` fields.

Both are virtual functions on every class that inherits from an implicit base (or `uvm_object` in
UVM). Overriding them requires no `override` keyword.

```systemverilog
class complex_packet;
    rand logic [31:0] addr;
    rand logic [7:0]  length;
    rand logic [7:0]  crc;         // Computed in post_randomize -- not a free variable
    byte              payload[];   // Dynamic array, sized in post_randomize

    // Enable/disable a constraint at runtime
    logic             constrain_to_low_memory = 1'b0;

    constraint addr_c {
        // constrain_to_low_memory is a non-rand variable -- it acts as a parameter
        if (constrain_to_low_memory)
            addr inside {[0 : 32'h0FFF_FFFF]};
        else
            addr[1:0] == 2'b00;   // Word-aligned only
    }

    // pre_randomize: prepare the constraint environment before solving
    function void pre_randomize();
        // Could read a config object here to set constrain_to_low_memory
        // Could enable/disable specific constraints
        $display("[pre_randomize] About to randomise, current addr=%08h", addr);
    endfunction

    // post_randomize: derive dependent fields from the randomised values
    function void post_randomize();
        // Size and fill the payload array based on randomised length
        payload = new[length];
        foreach (payload[i]) payload[i] = $urandom();

        // Compute CRC over addr and payload (8-bit XOR for simplicity)
        crc = addr[7:0] ^ addr[15:8] ^ addr[23:16] ^ addr[31:24];
        foreach (payload[i]) crc ^= payload[i];

        $display("[post_randomize] addr=%08h length=%0d crc=%02h", addr, length, crc);
    endfunction

endclass

// In UVM, call super.post_randomize() when overriding in a derived class
class extended_packet extends complex_packet;
    rand logic [3:0] tag;

    function void post_randomize();
        super.post_randomize();  // Compute base CRC first
        crc ^= {4'b0, tag};     // Extend CRC to include tag
    endfunction

endclass
```

**Key rules:**
- `pre_randomize()` and `post_randomize()` are called automatically -- you never call them
  explicitly.
- They are called on the *current class* and, by default, on base classes through the chain.
- In UVM, always call `super.pre_randomize()` / `super.post_randomize()` when overriding to
  preserve the chain.
- `post_randomize()` must not re-randomise `rand` variables (would bypass the solver). Use
  `$urandom()` or `$urandom_range()` for fields that don't need constraint-solving.

---

### Q8. What is the `solve ... before ...` constraint and when is it necessary?

**Question:** Explain the `solve X before Y` syntax. Give an example where the default solver
ordering produces the wrong probability distribution.

**Answer:**

The constraint solver may choose to solve variables in any order that satisfies all constraints.
This can produce non-uniform distributions when implications are involved. `solve X before Y`
forces the solver to determine X's value *first*, then solve Y given X.

```systemverilog
class biased_test;
    rand bit        is_error;    // 0=normal, 1=error (1-bit: 2 values)
    rand bit [3:0]  error_code;  // Only meaningful when is_error==1

    // Without solve-before:
    // The solver sees 2 values for is_error and 16 values for error_code.
    // Total combinations: 32 (0,*) x 16 and (1,0..15) x 16
    // But (is_error=0) covers 16 combinations (any error_code)
    // and (is_error=1) covers 16 combinations.
    // => 50% chance of error, NOT what we want.

    constraint err_implies_code {
        !is_error -> (error_code == 4'd0);  // No error: code must be 0
    }

    // Without solve-before: is_error=0 has 16 equally-weighted states,
    // is_error=1 also has 16 states => 50% error rate.
    // With solve-before is_error: is_error is solved first (50/50 coin flip),
    // THEN error_code is solved (any value when error, 0 when not).
    // Both interpretations give 50% -- but the intent is clearer.

    // TYPICAL USE CASE: mode selects a sub-range of values
    rand bit [1:0]  mode;     // 0=small, 1=medium, 2=large, 3=huge
    rand bit [7:0]  size;

    constraint size_by_mode {
        (mode == 2'd0) -> (size inside {[1:15]});
        (mode == 2'd1) -> (size inside {[16:63]});
        (mode == 2'd2) -> (size inside {[64:127]});
        (mode == 2'd3) -> (size inside {[128:255]});
    }

    // Without solve-before: solver jointly picks mode and size.
    // mode=0 has 15 valid sizes, mode=3 has 128 valid sizes.
    // => mode=3 is 128/342 = ~37% likely (not 25%).
    // With solve-before mode: mode is uniform (25% each), THEN size is uniform
    // within the selected range.
    solve mode before size;

endclass
```

**When to use `solve ... before ...`:**
1. A binary or discrete selector controls which range a dependent variable is drawn from.
2. The desired distribution is uniform over the selector values, not weighted by the sub-range size.
3. Performance: solving a small variable first can dramatically speed up the solver.

---

## Intermediate

### Q9. What are soft constraints and when are they useful?

**Question:** Explain the `soft` constraint qualifier. How does it differ from simply disabling a
constraint?

**Answer:**

A `soft` constraint is a preference, not a requirement. If the solver cannot satisfy the soft
constraint without violating a hard constraint, the soft constraint is silently dropped. Soft
constraints have lower priority than hard constraints; if two soft constraints conflict, one is
dropped (implementation-defined which one).

```systemverilog
class flexible_packet;
    rand logic [7:0]  length;
    rand logic [1:0]  priority;

    // Hard constraint: length must fit in a valid range
    constraint length_hard { length inside {[1:128]}; }

    // Soft constraint: prefer short packets unless overridden
    soft constraint prefer_short { length < 32; }

    // Soft constraint: prefer low priority
    soft constraint prefer_low_prio { priority == 2'd0; }

endclass

module tb ();
    flexible_packet p = new();
    initial begin
        // Normal: soft constraints active -- expects short, low-priority packets
        assert (p.randomize());
        $display("Default: length=%0d prio=%0d", p.length, p.priority);

        // Override: force large packet; soft constraint is dropped automatically
        assert (p.randomize() with {
            length inside {[64:128]};  // Conflicts with prefer_short (soft)
            // prefer_short is silently dropped; prefer_low_prio may still apply
        });
        $display("Large: length=%0d prio=%0d", p.length, p.priority);

        // Override: force high priority; prefer_low_prio is dropped
        assert (p.randomize() with { priority == 2'd3; });
        $display("High-prio: length=%0d prio=%0d", p.length, p.priority);
    end
endmodule
```

**Soft constraints vs. disabling constraints:**

| Feature | Soft constraint | `constraint_mode(0)` |
|---------|-----------------|---------------------|
| Override mechanism | Inline constraint automatically wins | Must explicitly call `constraint_mode(0)` |
| Declarative | Yes -- written in class definition | No -- procedural call outside class |
| Partial override | Soft is dropped per-solve | Constraint is off for all subsequent calls |
| Recovery | Automatically re-applied next solve | Must call `constraint_mode(1)` to restore |

Soft constraints are ideal for modelling "default bias" that individual test cases can override
without requiring subclassing.

---

### Q10. How do you randomise arrays? What constraints apply to dynamic arrays?

**Question:** Show how to constrain the size and contents of a `rand` dynamic array and a `rand`
queue.

**Answer:**

```systemverilog
class array_packet;
    // Fixed-size: each element is independently randomised
    rand logic [7:0] fixed_payload [16];

    // Dynamic array: size itself can be constrained
    rand logic [7:0] dynamic_payload[];

    // Queue: also randomisable
    rand logic [3:0] hop_list[$];

    // Constraint on dynamic array size
    constraint payload_size_c {
        dynamic_payload.size() inside {[4:64]};
        dynamic_payload.size() % 4 == 0;  // Multiple of 4 bytes
    }

    // Constraint on queue size
    constraint hop_count_c {
        hop_list.size() inside {[1:8]};
    }

    // Constraint on array element values (foreach)
    constraint payload_nonzero_c {
        foreach (dynamic_payload[i]) {
            dynamic_payload[i] != 8'h00;
        }
    }

    // Constraint on queue elements: hops must be increasing (ordered path)
    constraint hops_ordered_c {
        foreach (hop_list[i]) {
            if (i > 0) hop_list[i] > hop_list[i-1];
        }
    }

    // Cross-element constraint: first and last payload bytes
    constraint frame_markers_c {
        dynamic_payload.size() > 1;  // Safety: ensure at least 2 elements
        dynamic_payload[0]                          == 8'hAA;  // Start-of-frame
        dynamic_payload[dynamic_payload.size()-1]   == 8'h55;  // End-of-frame
    }

endclass

module tb ();
    array_packet p = new();
    initial begin
        assert (p.randomize());
        $display("Payload size: %0d", p.dynamic_payload.size());
        $display("First byte: %02h (should be AA)", p.dynamic_payload[0]);
        $display("Last byte:  %02h (should be 55)", p.dynamic_payload[p.dynamic_payload.size()-1]);
        $display("Hop count: %0d", p.hop_list.size());
    end
endmodule
```

**Key rules for array randomisation:**
1. `dynamic_payload.size()` in a constraint controls the array size, but the array must be
   allocated either by the constraint solver (which allocates it) or in `pre_randomize`.
2. `foreach` in a constraint iterates over *all* array elements simultaneously -- the solver
   treats each element as a separate variable.
3. Constraints referencing `size()-1` (the last element) require `size() > 0` to be satisfiable.
4. Very large arrays in constraints can make the solver slow or run out of memory.

---

### Q11. How do you disable and enable individual constraints at runtime?

**Question:** Explain `constraint_mode()`. Demonstrate a scenario where disabling constraints at
runtime is the right choice.

**Answer:**

`constraint_mode(0)` disables a named constraint; `constraint_mode(1)` re-enables it.
`rand_mode(0)` prevents a variable from being randomised (it keeps its current value).

```systemverilog
class memory_access;
    rand logic [31:0] addr;
    rand logic [7:0]  data;
    rand logic        write_en;

    // Normal operation: word-aligned addresses
    constraint aligned_access {
        addr[1:0] == 2'b00;
    }

    // Normal operation: valid data range
    constraint valid_data {
        data != 8'hXX;  // Trivially true for logic, but explicit is clearer
        data inside {[8'h01:8'hFE]};  // No all-zeros or all-ones
    }

    // Burst mode: not constrained for alignment (allows byte, half, word)
    constraint burst_mode { addr[0] == 1'b0; }  // Only half-word aligned minimum

endclass

module tb ();
    memory_access m = new();

    initial begin
        // Phase 1: standard aligned accesses
        m.burst_mode.constraint_mode(0);  // Disable burst_mode
        repeat (5) begin
            assert (m.randomize());
            $display("Aligned: addr=%08h data=%02h write=%b", m.addr, m.data, m.write_en);
        end

        // Phase 2: byte-access stress -- disable alignment constraint
        m.aligned_access.constraint_mode(0);
        m.burst_mode.constraint_mode(1);
        repeat (5) begin
            assert (m.randomize());
            $display("Burst: addr=%08h data=%02h", m.addr, m.data);
        end

        // Phase 3: fixed address, random data
        m.aligned_access.constraint_mode(1);  // Re-enable
        m.addr.rand_mode(0);   // Freeze addr: keep current value
        m.addr = 32'h1000;     // Set the address we want
        repeat (5) begin
            assert (m.randomize());  // Only randomises data and write_en
            $display("Fixed addr: addr=%08h data=%02h", m.addr, m.data);
        end
    end
endmodule
```

**`rand_mode` vs. `constraint_mode`:**

| Feature | `rand_mode(0)` | `constraint_mode(0)` |
|---------|---------------|---------------------|
| Applied to | A specific variable | A named constraint block |
| Effect | Variable is not randomised (keeps value) | Constraint is ignored by solver |
| Use case | Fix a field while randomising others | Temporarily relax constraints |

---

### Q12. What is constraint inheritance in a class hierarchy?

**Question:** When a class is extended, what happens to the base class constraints? Show how the
derived class's constraints interact with the base class's.

**Answer:**

All constraints from the base class are inherited and remain active unless explicitly disabled in
the derived class. Derived class constraints are ANDed with base class constraints. The combined
constraint set is what the solver sees.

```systemverilog
class base_txn;
    rand logic [31:0] addr;
    rand logic [7:0]  size;

    // Both constraints are ALWAYS active in any derived class
    constraint base_align  { addr[1:0] == 2'b00; }   // Word-aligned
    constraint base_size_c { size inside {[1:16]}; }  // Small-to-medium
endclass

class extended_txn extends base_txn;
    rand logic [1:0] burst;

    // This tightens base_size_c: effective range is {[4:8]}
    // (AND of {[1:16]} and {[4:8]} = {[4:8]})
    constraint ext_size_c  { size inside {[4:8]}; }

    // New constraint on burst -- not in base
    constraint ext_burst_c { burst != 2'd3; }  // Exclude reserved value

endclass

class override_txn extends base_txn;

    // Same constraint name as base -- DOES NOT OVERRIDE, both are active!
    // Effective: (addr[1:0]==00) AND (addr[3:2]==01) => addr[3:0] == 4'b0100
    constraint base_align { addr[3:2] == 2'b01; }  // Same name: additive!

    function new();
        // To truly disable the base constraint for this object:
        super.base_align.constraint_mode(0);  // Turn off base version
        // Note: this is procedural, not declarative -- must be done in new()
        //       or wherever appropriate
    endfunction

endclass
```

**Summary of constraint composition rules:**
1. All base class constraints are active in all derived class objects.
2. Same-named constraints in derived classes are additive, NOT overriding.
3. To replace a constraint, disable the base version via `constraint_mode(0)`.
4. To completely exclude a constraint, use a different name.

---

## Advanced

### Q13. How does the constraint solver handle real-valued (`real`) variables?

**Question:** Can you use `rand` with `real` type? What workarounds exist for floating-point
randomisation?

**Answer:**

The standard constraint solver does not support `real` (floating-point) as a `rand` variable.
Real-valued random generation requires a workaround using integer approximations.

```systemverilog
class analog_model;
    // Cannot be 'rand real' -- not supported by most tools
    real voltage;
    real frequency;

    // Workaround 1: integer representation with scaling
    rand int unsigned voltage_mv;   // millivolts: 800..1200 = 0.8V..1.2V
    rand int unsigned freq_khz;     // kHz: 10_000..100_000 = 10 MHz..100 MHz

    constraint voltage_range_c {
        voltage_mv inside {[800 : 1200]};
    }

    constraint frequency_range_c {
        freq_khz inside {[10_000 : 100_000]};
        // Add distribution bias toward typical operating frequencies
        freq_khz dist {
            [10_000  :  24_999] :/ 20,  // Low frequencies: 20%
            [25_000  :  74_999] :/ 60,  // Mid frequencies: 60%
            [75_000  : 100_000] :/ 20   // High frequencies: 20%
        };
    }

    // post_randomize converts integers to real
    function void post_randomize();
        voltage   = real'(voltage_mv) / 1000.0;    // Convert mV to V
        frequency = real'(freq_khz)   * 1000.0;    // Convert kHz to Hz
    endfunction

endclass

// Workaround 2: use $itor and $urandom for simple cases
module tb ();
    real r;
    initial begin
        // Random real in [0.0, 1.0)
        r = real'($urandom()) / real'(32'hFFFF_FFFF);
        // Random real in [min, max)
        real min_val = 0.5, max_val = 1.5;
        r = min_val + (max_val - min_val) * real'($urandom()) / real'(32'hFFFF_FFFF);
        $display("r = %f", r);
    end
endmodule
```

---

### Q14. What are unique and bidirectional constraints, and what are their performance implications?

**Question:** Explain how uniqueness constraints (`unique { }`) work. When does the constraint
solver become exponentially slow?

**Answer:**

The `unique` constraint keyword forces all specified variables to have distinct values in a single
`randomize()` call.

```systemverilog
class multi_address;
    rand logic [31:0] addr[4];  // 4 address registers

    // All 4 addresses must be distinct (unique values)
    constraint unique_addrs {
        unique { addr[0], addr[1], addr[2], addr[3] };
        // Equivalent to: addr[i] != addr[j] for all i != j
    }

    // Also requires 4K alignment
    constraint aligned_c {
        foreach (addr[i]) addr[i][11:0] == 12'h000;
    }

endclass

// For smaller types, foreach with nested constraints:
class unique_ids;
    rand logic [3:0] id[8];  // 8 IDs, each 4 bits

    constraint all_unique {
        unique { id };  // All 8 values must differ (requires at least 8 distinct values in [0:15])
    }

endclass
```

**Performance implications:**

The constraint solver must track which combinations of values have been assigned and which remain
available. Uniqueness on N variables over a domain of D values requires the solver to track
combinatorial spaces that can explode:
- 4 variables with `unique` over a 32-bit domain: fine (very few constraints).
- 100 variables with `unique` over an 8-bit domain (256 values): impossible if N > 256, very slow
  if N is close to 256 (pigeonhole exhaustion).
- For large N, use `randc` or shuffle-based `post_randomize` logic instead.

**Workaround for large unique sets:**

```systemverilog
function void post_randomize();
    // Fisher-Yates shuffle to generate N unique values
    logic [7:0] pool[256];
    foreach (pool[i]) pool[i] = 8'(i);

    for (int i = 255; i > 0; i--) begin
        int j = $urandom_range(0, i);
        logic [7:0] tmp = pool[i];
        pool[i] = pool[j];
        pool[j] = tmp;
    end

    // Take the first N values
    foreach (unique_vals[i]) unique_vals[i] = pool[i];
endfunction
```

---

### Q15. How do you debug constraint failures? What tools and techniques do you use?

**Question:** `randomize()` returns 0 (failure). Walk through the systematic debugging process.

**Answer:**

```systemverilog
class debug_example;
    rand logic [7:0] x;
    rand logic [7:0] y;

    constraint c1 { x > 10; }
    constraint c2 { y > x; }
    constraint c3 { x + y < 20; }  // Likely unsolvable: x>10, y>x, x+y<20
    //   x > 10 => x >= 11
    //   y > x  => y >= 12
    //   x+y >= 23 -- contradicts x+y < 20

endclass

module tb ();
    debug_example obj = new();

    initial begin
        // Step 1: check return value
        if (!obj.randomize()) begin
            $display("[DBG] randomize() failed");

            // Step 2: try removing constraints one by one
            obj.c3.constraint_mode(0);
            if (obj.randomize())
                $display("[DBG] c3 is the problem constraint");
            obj.c3.constraint_mode(1);

            // Step 3: call $cast + display all constraint info (tool-dependent)
            // Many simulators: obj.print_constraints() or use tool-specific API

            // Step 4: try with only one constraint active at a time
            obj.c1.constraint_mode(0);
            obj.c2.constraint_mode(0);
            if (obj.randomize())
                $display("[DBG] c3 alone is satisfiable");
        end
    end
endmodule
```

**Systematic debugging checklist:**

1. **Check `randomize()` return value** -- always capture and assert. `assert(obj.randomize())`
   gives a tool-generated failure with context.

2. **Binary search:** Disable half the constraints. If solve succeeds, the problem is in the
   disabled half. Repeat.

3. **Contradictory range check:** Manually compute the feasible range for each variable. If any
   range is empty, that constraint combination is unsatisfiable.

4. **Implication analysis:** Enumerate what each implication forces. `A -> B` with `A=true` means
   B is hard-required.

5. **Tool-specific features:**
   - Questa/VCS: `randomize()` with `DEBUG` flag enables constraint solver tracing.
   - Use `constraint_mode()` to isolate the failing constraint block.
   - Check if dynamic array size constraints pre-allocate the array.

6. **Soft constraints test:** Replace hard constraints with soft and re-run. A solver that succeeds
   with soft but fails with hard indicates a contradiction between those specific constraints.

---

## Quick Reference: Common Mistakes

| Mistake | Consequence | Fix |
|---------|-------------|-----|
| Not checking `randomize()` return value | Silent failure; variables keep old values | `assert(obj.randomize())` or explicit `if (!...)`|
| Contradictory constraints | `randomize()` always fails | Binary-search constraint blocks to isolate |
| `randc` on a wide variable (e.g., 32-bit) | Infinite loop waiting for full cycle | Use `rand` and control coverage differently |
| Inline constraint that relaxes a class constraint | Still fails -- class constraints are always active | Disable class constraint with `constraint_mode(0)` first |
| Using `inside` with inclusive endpoints when exclusive is needed | Off-by-one error | Add explicit `!= endpoint` constraint |
| Forgetting `solve X before Y` with implication | Non-uniform distribution | Analyse distribution and add `solve` ordering |
| Large array with `unique` constraint | Exponential solver time | Use shuffle in `post_randomize` instead |
| Same constraint name in derived class | Both are active (additive AND) | Use a unique name or disable base constraint |
| `post_randomize` re-randomising `rand` fields | Bypasses solver; constraints may be violated | Use `$urandom` for unconstrained fields only |
