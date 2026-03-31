# Packages and Type Definitions in SystemVerilog

## Overview

Packages provide a named namespace for sharing type definitions, parameters, functions, tasks, and
classes across multiple compilation units. Without packages, definitions must be duplicated or
passed through includes, making large designs fragile and hard to maintain. Typedefs complement
packages by giving meaningful names to complex types. Together they are tested in virtually every
senior RTL and verification interview because they underpin every professional SystemVerilog project.

---

## Fundamentals

### Q1. What is a SystemVerilog package and why do we need it?

**Question:** Explain what a package is, what it can contain, and what problem it solves compared
to `include directives.

**Answer:**

A package is a named compilation unit that groups type definitions, parameters, enumerations,
functions, tasks, and class declarations so they can be shared without duplication. The package is
compiled once; any module or interface that needs its contents imports it.

Without packages, shared definitions live in header files pulled in with `` `include``. This causes
several problems:
- The same code is re-elaborated inside every file that includes it, increasing compile time.
- Name clashes between different header files are common and hard to diagnose.
- There is no namespacing: two headers defining `state_t` silently conflict.

A package solves all three problems because its contents exist in their own namespace and are
compiled once.

```systemverilog
// axi_pkg.sv -- compiled independently
package axi_pkg;

  // Parameters
  parameter int ADDR_WIDTH = 32;
  parameter int DATA_WIDTH = 64;
  parameter int ID_WIDTH   = 4;

  // Type aliases
  typedef logic [ADDR_WIDTH-1:0] addr_t;
  typedef logic [DATA_WIDTH-1:0] data_t;
  typedef logic [ID_WIDTH-1:0]   id_t;

  // Enumeration for burst type
  typedef enum logic [1:0] {
    FIXED = 2'b00,
    INCR  = 2'b01,
    WRAP  = 2'b10
  } burst_t;

  // Packed struct for the AW channel
  typedef struct packed {
    id_t   id;
    addr_t addr;
    logic [7:0] len;
    burst_t     burst;
  } aw_chan_t;

  // Helper function
  function automatic logic addr_aligned(addr_t a, int bytes);
    return (a & (bytes - 1)) == '0;
  endfunction

endpackage
```

**Common mistake:** Candidates sometimes say "packages are just like Verilog `includes`." They are
not. A `` `include`` performs textual substitution; a package provides a proper scope with a single
compiled instance and explicit import resolution.

---

### Q2. What is the difference between a wildcard import and an explicit import?

**Question:** Contrast `import pkg::*` with `import pkg::item`. Which should you prefer and why?

**Answer:**

Both forms make package contents available in the importing scope, but they differ in what is
imported and when name resolution occurs.

| Aspect | Explicit import (`import pkg::item`) | Wildcard import (`import pkg::*`) |
|--------|--------------------------------------|-----------------------------------|
| What is imported | Only the named identifier | All identifiers, on demand |
| Namespace pollution | None | All names become candidates |
| Conflict detection | Immediate compile error | Silently hidden by a local declaration |
| Readability | Clearly documents dependencies | Opaque -- reader must check the package |

```systemverilog
// Explicit: only addr_t and burst_t are imported
import axi_pkg::addr_t;
import axi_pkg::burst_t;

module explicit_user (
    input  addr_t  addr,
    input  burst_t burst
);
endmodule


// Wildcard: all of axi_pkg is available, but only used names are imported
import axi_pkg::*;

module wildcard_user (
    input  addr_t    addr,
    input  aw_chan_t chan
);
endmodule
```

**When conflicts arise with wildcards:**

```systemverilog
package a_pkg;
  typedef logic [7:0] data_t;
endpackage

package b_pkg;
  typedef logic [31:0] data_t;  // Same name, different type
endpackage

module ambiguous;
  import a_pkg::*;
  import b_pkg::*;

  // data_t here is ambiguous -- the simulator must report an error
  // when data_t is actually used. An explicit import resolves it:
  import a_pkg::data_t;  // This wins
endmodule
```

**Best practice for production code:** Use explicit imports. Reserve wildcard imports for rapid
prototyping or when a module genuinely uses most of a package's contents and the package is
well-controlled (no naming conflicts).

---

### Q3. Where can a package be imported -- module, interface, program, or $unit?

**Question:** List all scopes where `import` is legal and explain the implications of each.

**Answer:**

Package imports are legal in the following scopes:

1. **Module/interface/program/checker port list or body**
   ```systemverilog
   module dut
     import axi_pkg::addr_t;   // import in port list -- visible in ports and body
   (
     input  addr_t addr,
     output addr_t raddr
   );
   endmodule
   ```

2. **Package itself** (to create re-exported chains)
   ```systemverilog
   package combined_pkg;
     import axi_pkg::*;
     import apb_pkg::*;
   endpackage
   ```

3. **$unit scope** (the implicit compilation-unit scope)
   ```systemverilog
   // At the top of a file, outside any module or package:
   import axi_pkg::addr_t;
   // Now addr_t is visible to every module compiled in this compilation unit.
   ```

4. **Class body** (within a class declaration)
   ```systemverilog
   class my_driver;
     import axi_pkg::burst_t;
     burst_t b_type;
   endclass
   ```

The **$unit scope** import is the most dangerous: it pollutes the namespace for the entire
compilation unit and can cause subtle conflicts in large projects. Most coding guidelines forbid it
in favour of per-module or port-list imports.

---

### Q4. What is a typedef and how does it differ from a parameter or localparam?

**Question:** Explain the purpose of `typedef`. How does it compare to using `parameter` to define
a constant?

**Answer:**

`typedef` creates a new name (alias) for an existing type. It does not define a value -- it defines
a type. `parameter` and `localparam` define compile-time constant *values*, not types.

```systemverilog
// typedef: creates a type alias
typedef logic [31:0] word_t;      // word_t IS a type
typedef logic [63:0] dword_t;     // dword_t IS a type

// parameter: creates a compile-time constant value
parameter int DATA_WIDTH = 32;    // DATA_WIDTH IS a value

// localparam: a constant that cannot be overridden at instantiation
localparam int HALF = DATA_WIDTH / 2;  // HALF IS a value

module example #(parameter int W = 8) ();
  typedef logic [W-1:0] bus_t;  // Type that adapts to parameter
  bus_t data;                   // 8-bit by default, W-bit when parameterised
endmodule
```

Key differences:

| Feature | typedef | parameter | localparam |
|---------|---------|-----------|------------|
| Defines | A type | A value | A constant value |
| Can be overridden | No | Yes (at instantiation) | No |
| Used in declarations | Yes | No | No |
| Used in expressions | No | Yes | Yes |

**Common mistake:** Candidates confuse `typedef enum` with just `enum`. A bare `enum` without
`typedef` creates an anonymous type and cannot be used as a port type.

```systemverilog
// Anonymous enum -- cannot be used as a port type
enum logic [1:0] { IDLE, BUSY, DONE } state;

// Named enum via typedef -- can be used anywhere
typedef enum logic [1:0] { IDLE, BUSY, DONE } state_t;
state_t current_state, next_state;
```

---

### Q5. How do you define a typedef for a struct and what are packed vs. unpacked structs?

**Question:** Declare a packed struct for an AXI write-address channel. Explain the difference
between packed and unpacked structs.

**Answer:**

A **packed struct** stores all fields as a contiguous bit vector with no padding. Fields are
ordered from MSB (leftmost) to LSB (rightmost). The struct can be cast to/from a logic vector,
which makes it ideal for RTL bus modelling.

An **unpacked struct** may have padding between fields (implementation-defined) and cannot be cast
to a flat bit vector. It is appropriate for testbench data containers where layout does not matter.

```systemverilog
// Packed struct: suitable for RTL ports, FIFO storage, protocol encoding
typedef struct packed {
    logic [3:0]  id;      // bits [55:52]
    logic [31:0] addr;    // bits [51:20]
    logic [7:0]  len;     // bits [19:12]
    logic [2:0]  size;    // bits [11:9]
    logic [1:0]  burst;   // bits [8:7]
    logic        lock;    // bit  [6]
    logic [3:0]  cache;   // bits [5:2]
    logic [2:0]  prot;    // bits [1:0] -- wait, 3 bits doesn't fit...
    // Total = 4+32+8+3+2+1+4+3 = 57 bits
} axi_aw_t;

// Unpacked struct: testbench containers, no bit-width constraint
typedef struct {
    int          transaction_id;
    string       description;
    logic [31:0] expected_data;
    real         timestamp;
} tb_record_t;

// Using packed struct in RTL
module aw_fifo (
    input  logic    clk,
    input  logic    rst_n,
    input  axi_aw_t aw_in,
    input  logic    push,
    output axi_aw_t aw_out,
    output logic    empty
);
    axi_aw_t mem [0:15];
    // ...
endmodule
```

**Casting a packed struct to a logic vector:**

```systemverilog
axi_aw_t chan;
logic [56:0] raw_bits;

raw_bits = 57'(chan);         // struct to vector
chan      = axi_aw_t'(raw_bits);  // vector to struct
```

---

### Q6. What is the $unit scope and why is it considered a pitfall?

**Question:** Describe the `$unit` scope. What does it mean to declare something at `$unit` level
and what are the risks?

**Answer:**

`$unit` is the implicit scope that exists outside all named scopes (packages, modules, interfaces).
Any declaration made at the top level of a compilation unit -- outside any `package`, `module`,
or `interface` keyword -- lives in `$unit`.

```systemverilog
// This typedef lives in $unit -- visible to all modules in this compile unit
typedef logic [31:0] word_t;

module uses_word_t ();
    word_t data;  // Resolves to $unit::word_t
endmodule
```

**Risks of $unit:**

1. **Non-portable:** The contents of `$unit` depend entirely on which files are compiled together
   and in what order. If the file containing the `$unit` definition is not compiled first, the
   identifier is not visible.

2. **Tool-dependent:** Some tools merge all `$unit` scopes into one; others keep per-file `$unit`
   scopes. The standard is ambiguous.

3. **No re-export:** Unlike a package, you cannot `import $unit::something`. There is no
   mechanism to explicitly pull `$unit` declarations into another scope.

4. **Namespace pollution at scale:** In a project with hundreds of files, `$unit` declarations
   from different engineers silently compete.

**The safe alternative:** Always put shared definitions in a named package.

```systemverilog
// BAD: $unit declaration
typedef logic [31:0] addr_t;   // lives at $unit, order-dependent

// GOOD: package declaration
package proj_types_pkg;
    typedef logic [31:0] addr_t;
endpackage
// Any module can now: import proj_types_pkg::addr_t;
```

---

## Intermediate

### Q7. How do you use a typedef inside a parameterised module to create a type that adapts to the parameter?

**Question:** Show how to define a local type alias inside a module that depends on a width
parameter, and explain where this is useful.

**Answer:**

```systemverilog
module shift_register #(
    parameter int WIDTH = 8,
    parameter int DEPTH = 4
) (
    input  logic             clk,
    input  logic             rst_n,
    input  logic [WIDTH-1:0] d_in,
    output logic [WIDTH-1:0] d_out
);

    // Local typedef that adapts to WIDTH
    typedef logic [WIDTH-1:0] data_t;

    // Storage array uses data_t for clarity
    data_t pipe [0:DEPTH-1];

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            foreach (pipe[i]) pipe[i] <= '0;
        end else begin
            pipe[0] <= d_in;
            for (int i = 1; i < DEPTH; i++) begin
                pipe[i] <= pipe[i-1];
            end
        end
    end

    assign d_out = pipe[DEPTH-1];

endmodule
```

The local `typedef` makes the code easier to read: `data_t` communicates intent better than
`logic [WIDTH-1:0]` repeated throughout the body. This is especially valuable when the type
appears many times (as function arguments, temporary variables, loop variables).

---

### Q8. Can a package contain classes? What are the rules?

**Question:** Is it legal to declare a class inside a package? What restrictions apply?

**Answer:**

Yes. Packages can contain class declarations, and this is the standard way to share transaction
types and base classes in UVM-based testbenches.

```systemverilog
package bus_types_pkg;

    // Shared enumeration used by all transaction classes
    typedef enum logic [1:0] {
        READ  = 2'b00,
        WRITE = 2'b01,
        FETCH = 2'b10
    } op_t;

    // Base transaction class in the package
    class bus_transaction;
        rand logic [31:0] addr;
        rand logic [31:0] data;
        rand op_t         op;

        constraint addr_align {
            addr[1:0] == 2'b00;  // word-aligned
        }

        function void display();
            $display("[TXN] op=%s addr=%08h data=%08h", op.name(), addr, data);
        endfunction
    endclass

    // Derived class also in the package
    class write_transaction extends bus_transaction;
        constraint write_op { op == WRITE; }
    endclass

endpackage

// In the testbench:
import bus_types_pkg::*;

class my_driver extends uvm_driver #(bus_types_pkg::bus_transaction);
    // ...
endclass
```

**Restrictions:**
- Classes in packages cannot have `virtual` interface members (virtual interfaces require a module
  context). Use `config_db` to pass virtual interfaces to classes instead.
- Package classes cannot reference `$time`, `$realtime`, or simulation-time tasks at package
  elaboration time (only inside method bodies, which execute at run time).

---

### Q9. What is the difference between forward typedef and a full typedef?

**Question:** Explain what a forward typedef is and when you need it.

**Answer:**

A **forward typedef** declares that a type name exists without giving its full definition. It lets
two types refer to each other (mutual recursion) or lets a class reference be declared before the
class is defined.

```systemverilog
// Forward typedef: tell the compiler 'node_t' is a class type
typedef class node_t;

class tree_t;
    node_t left;   // Legal because node_t is forward-declared
    node_t right;
    logic [7:0] value;
endclass

class node_t;   // Full definition comes later
    tree_t subtree;  // tree_t is already fully defined above
    logic [3:0] id;
endclass
```

Without the forward typedef, `node_t left` inside `tree_t` would fail because `node_t` has not
been defined yet.

**Forward typedef for structs and enums:**
SystemVerilog only supports forward typedefs for class types. You cannot forward-declare a struct
or enum. If you need mutual struct references, restructure so one struct embeds only a handle
(class reference) to the other, or flatten the design.

---

### Q10. How do package imports interact with port connections and hierarchical references?

**Question:** A module has a typedef in a package. Can a higher-level module use that type in a
port connection without importing the package itself?

**Answer:**

Yes, with a nuance. When connecting ports, the type compatibility is checked based on the underlying
bit representation, not the typedef name. However, to *declare* a signal of the typedef'd type in
the upper-level module, that module must also import the package (or use the fully-qualified name).

```systemverilog
package my_pkg;
    typedef logic [7:0] byte_t;
endpackage

// Lower module uses byte_t in its port
module lower
    import my_pkg::byte_t;
(
    input  byte_t  data_in,
    output byte_t  data_out
);
    assign data_out = data_in;
endmodule

// Upper module option 1: import the package
module upper_v1
    import my_pkg::byte_t;
();
    logic clk;
    byte_t  sig;  // Needs the import
    lower u_lower (.data_in(sig), .data_out(sig));
endmodule

// Upper module option 2: use fully-qualified name without import
module upper_v2 ();
    my_pkg::byte_t sig;  // Scope resolution operator
    lower u_lower (.data_in(sig), .data_out(sig));
endmodule

// Upper module option 3: use plain logic (compatible by width)
module upper_v3 ();
    logic [7:0] sig;  // Same underlying type: connection is legal
    lower u_lower (.data_in(sig), .data_out(sig));
endmodule
```

**Best practice:** Import the package at each module boundary to keep code self-documenting. Relying
on implicit width compatibility works but hides the semantic intent.

---

### Q11. How do you create a typedef for a function type (function pointer) in SystemVerilog?

**Question:** Can you create a typedef for a task or function signature? What is the `typedef
function` syntax?

**Answer:**

SystemVerilog allows typedef for automatic function types. This enables storing function references
in variables and passing callbacks.

```systemverilog
// Define a function type: returns void, takes a logic [7:0] argument
typedef function void byte_callback_t (logic [7:0] data);

// Define a function type that returns int
typedef function int int_transform_t (int a, int b);

class event_dispatcher;

    // Array of registered callbacks
    byte_callback_t registered_cbs[$];

    // Register a callback
    function void register(byte_callback_t cb);
        registered_cbs.push_back(cb);
    endfunction

    // Dispatch all callbacks
    function void dispatch(logic [7:0] data);
        foreach (registered_cbs[i]) begin
            registered_cbs[i](data);
        end
    endfunction

endclass
```

**Note:** Function type typedefs are used primarily in verification testbenches. They are not
synthesisable. Most commercial UVM testbenches use virtual method overriding (polymorphism) instead
of explicit function pointers, which is cleaner.

---

### Q12. How does package elaboration order affect design correctness?

**Question:** Does the order in which packages are compiled matter? What problems arise from
incorrect ordering?

**Answer:**

Yes, order matters. A package can only reference items that are already defined. If package B
imports from package A, then A must be compiled before B.

```systemverilog
// a_pkg.sv (must be compiled first)
package a_pkg;
    typedef logic [7:0] byte_t;
    parameter int BYTE_MAX = 255;
endpackage

// b_pkg.sv (must be compiled after a_pkg.sv)
package b_pkg;
    import a_pkg::byte_t;     // Legal only if a_pkg is compiled first
    import a_pkg::BYTE_MAX;

    function byte_t saturate(int val);
        return (val > BYTE_MAX) ? 8'(BYTE_MAX) : 8'(val);
    endfunction
endpackage
```

**Circular dependencies are illegal:**

```systemverilog
// ILLEGAL: a_pkg imports b_pkg, b_pkg imports a_pkg -- circular
package a_pkg;
    import b_pkg::something;  // ERROR: b_pkg imports a_pkg
endpackage

package b_pkg;
    import a_pkg::something;  // ERROR: circular dependency
endpackage
```

**Resolution:** Extract the shared definitions into a third package (e.g., `common_pkg`) that
both `a_pkg` and `b_pkg` import from. Circular dependencies indicate a design flaw in the package
organisation.

---

## Advanced

### Q13. What is a parameterised typedef and how do you achieve parameterised types in SystemVerilog?

**Question:** SystemVerilog does not support parameterised typedefs directly. How do engineers work
around this to create generic type aliases?

**Answer:**

SystemVerilog (unlike C++ templates) does not have parameterised typedefs. The workaround is to
place the typedef inside a parameterised `module`, `interface`, or `class`, or to use a virtual
class (abstract class) with a type parameter.

**Approach 1: Parameterised class as a type container**

```systemverilog
// A class parameterised by width acts as a namespace for the type
class bus_types #(parameter int W = 32);
    typedef logic [W-1:0]   data_t;
    typedef logic [W/8-1:0] strobe_t;
    typedef struct packed {
        data_t   data;
        strobe_t strb;
    } payload_t;
endclass

// Use as: bus_types#(64)::data_t or bus_types#(64)::payload_t
module axi_master #(parameter int DATA_WIDTH = 64) ();
    bus_types #(DATA_WIDTH)::data_t tx_data;
    bus_types #(DATA_WIDTH)::payload_t payload;
endmodule
```

**Approach 2: Parameterised interface (for RTL)**

```systemverilog
interface generic_bus_if #(parameter int W = 32) ();
    typedef logic [W-1:0] bus_t;
    bus_t data;
    logic valid;
    logic ready;
endinterface
```

**Approach 3: Macro (least preferred)**

```systemverilog
`define MAKE_BUS_TYPE(W) typedef logic [W-1:0] bus``W``_t
`MAKE_BUS_TYPE(32);  // Creates bus32_t
`MAKE_BUS_TYPE(64);  // Creates bus64_t
```

The class-based approach (Approach 1) is the most idiomatic and is used in parameterised UVM
verification components.

---

### Q14. How do you export package contents so that an importing module re-exports them to its sub-hierarchy?

**Question:** Module A imports `pkg::my_type`. Can module A's sub-module B see `my_type` without
importing the package itself? How does re-export work?

**Answer:**

Package imports are **not automatically re-exported**. A type imported by module A is visible in
A's scope but not in sub-module B's scope. B must import the package independently.

```systemverilog
package shape_pkg;
    typedef logic [31:0] coord_t;
endpackage

module parent
    import shape_pkg::coord_t;
(
    input coord_t pos_in
);
    // coord_t is visible here

    child u_child (
        // ERROR: child does not see coord_t unless child imports shape_pkg
        .pos(pos_in)
    );
endmodule

module child (
    input logic [31:0] pos  // Must use plain type or import shape_pkg
);
endmodule
```

**Package re-export via a wrapper package:**

You can create a facade package that re-exports everything from sub-packages:

```systemverilog
package project_types_pkg;
    // Re-export: anyone importing project_types_pkg gets all of these
    import shape_pkg::*;
    export shape_pkg::*;

    import color_pkg::*;
    export color_pkg::*;
endpackage
```

Now a module only needs `import project_types_pkg::*` to get types from both `shape_pkg` and
`color_pkg`. This pattern is useful for reducing the number of import lines in large projects.

---

### Q15. Describe the scope resolution operator `::` and how it differs from `.` in SystemVerilog.

**Question:** What is the `::` operator, where is it used, and how does it differ from the `.`
(hierarchical path) operator?

**Answer:**

The `::` operator is the **scope resolution operator**. It accesses a named item within a static
scope (package, class, enumeration) that is known at compile time.

The `.` operator is the **hierarchical/member access operator**. It accesses:
- An instance member of a class object (runtime).
- A signal or submodule in the design hierarchy (elaboration time).

```systemverilog
package my_pkg;
    typedef logic [7:0] byte_t;
    parameter int MAXVAL = 255;
    function int double_it(int x); return x * 2; endfunction
endpackage

class MyClass;
    int value;
    function void set(int v); value = v; endfunction
endclass

module top ();

    // :: for package scope (compile-time, static)
    my_pkg::byte_t   data;          // type from package
    int x = my_pkg::MAXVAL;         // parameter from package
    int y = my_pkg::double_it(10);  // function from package

    // . for class instance member (run-time)
    MyClass obj = new();
    initial begin
        obj.set(42);          // member function via .
        $display(obj.value);  // member variable via .
    end

    // . for hierarchical reference (elaboration-time)
    // $display(u_sub.internal_sig);  // access sub-module signal

endmodule
```

**Summary table:**

| Operator | Context | Resolved at |
|----------|---------|-------------|
| `::` | Package, class static, enum | Compile / elaborate time |
| `.` | Class instance, hierarchy | Run time / elaborate time |

---

### Q16. How do `typedef` and `enum` interact with unique case and full_case synthesis pragmas?

**Question:** When you use an enum-based state variable in a `unique case` statement, what guarantees
does the tool provide compared to using a plain `logic` variable?

**Answer:**

When a `case` statement switches on an enum-typed variable, synthesis and lint tools know the
complete set of legal values. Combined with `unique case`, this provides three guarantees:

1. **No-overlap guarantee:** The tool verifies at elaboration that no two `case` items match the
   same value (because enum members are unique by definition).

2. **Full-case guarantee with `unique`:** The tool infers that all legal values are covered. If any
   enum value is missing from the `case` items, the tool warns (or errors with `unique`). This
   eliminates the need for the Synopsys `// synthesis full_case` pragma.

3. **X-propagation control:** An enum variable can only legally hold defined values. During
   simulation, assigning an out-of-range value to an enum triggers an error (tool-dependent), which
   catches state machine bugs early.

```systemverilog
typedef enum logic [1:0] {
    IDLE  = 2'b00,
    FETCH = 2'b01,
    EXEC  = 2'b10,
    DONE  = 2'b11
} state_t;

state_t current_state;

always_comb begin
    unique case (current_state)   // 'unique' asserts no overlap AND full coverage
        IDLE  : next = FETCH;
        FETCH : next = EXEC;
        EXEC  : next = DONE;
        DONE  : next = IDLE;
        // No default needed: unique case + enum guarantees full coverage
        // A tool will WARN if you add a default (unreachable code)
    endcase
end
```

**Contrast with plain logic:**

```systemverilog
logic [1:0] plain_state;

always_comb begin
    case (plain_state)
        2'b00 : next = FETCH;
        2'b01 : next = EXEC;
        2'b10 : next = DONE;
        2'b11 : next = IDLE;
        default: next = IDLE;  // Must handle X and Z explicitly
    endcase
end
```

With `plain_state`, the tool cannot know which values are legal. `unique case` on a plain 2-bit
signal still requires a `default` to handle X/Z in simulation correctly.

---

### Q17. What are the rules for using package types in module port lists versus inside the module body?

**Question:** Is there a difference in how `import` statements must appear when a typedef is used
in a port list versus only in the module body?

**Answer:**

Yes. When a type from a package is used in the **port list** (the formal parameters of the module),
the import statement must appear in the module **header** -- either before the port list or in the
parameter/import area of the module declaration. This is because port types are part of the module
interface and must be resolved at the point of instantiation.

```systemverilog
// CORRECT: import before port list (module header style)
module dut_v1
    import axi_pkg::addr_t;          // Import in module header
    import axi_pkg::data_t;
#(
    parameter int ID_WIDTH = 4
)(
    input  addr_t  awaddr,            // Uses imported type in port list
    input  data_t  wdata,
    output logic   bvalid
);
    // addr_t and data_t also visible in body
endmodule


// CORRECT: import inside module body (type used only inside, not in ports)
module dut_v2 (
    input  logic [31:0] awaddr,       // Plain logic in port list
    input  logic [63:0] wdata,
    output logic        bvalid
);
    import axi_pkg::addr_t;           // Import inside body -- type used locally only
    addr_t internal_addr;
    assign internal_addr = awaddr;
endmodule


// INCORRECT: import inside body when type is used in port list
// This would cause a compile error -- port type unknown at module boundary
/*
module dut_bad (
    input  addr_t  awaddr,            // ERROR: addr_t not yet imported
    output logic   bvalid
);
    import axi_pkg::addr_t;           // Too late for port list
endmodule
*/
```

**Interview tip:** This distinction trips up many candidates. The rule is: port types must be
resolvable at the module boundary. `import` in the module header (before `(`), or placing imports
in the `package` that is imported by the parent, are the two correct approaches.

---

### Q18. Write a package that provides a generic queue data structure using a parameterised class, and show how to instantiate and use it.

**Question:** Demonstrate the combination of packages, parameterised classes, and typedefs in a
reusable data structure.

**Answer:**

```systemverilog
// generic_queue_pkg.sv
package generic_queue_pkg;

    // Parameterised generic queue class
    class GenericQueue #(type T = int);

        // Internal storage
        protected T   data[$];
        protected int max_depth;

        function new(int depth = 256);
            max_depth = depth;
        endfunction

        // Push item -- returns 1 on success, 0 if full
        function bit push(T item);
            if (data.size() >= max_depth) begin
                $warning("[GenericQueue] Push on full queue (depth=%0d)", max_depth);
                return 1'b0;
            end
            data.push_back(item);
            return 1'b1;
        endfunction

        // Pop item -- returns 1 on success, 0 if empty
        function bit pop(output T item);
            if (data.size() == 0) begin
                $warning("[GenericQueue] Pop on empty queue");
                return 1'b0;
            end
            item = data.pop_front();
            return 1'b1;
        endfunction

        function int size(); return data.size(); endfunction
        function bit empty(); return (data.size() == 0); endfunction
        function bit full();  return (data.size() >= max_depth); endfunction

    endclass

endpackage


// In a testbench:
import generic_queue_pkg::*;

// Specialise the queue for two different types
typedef GenericQueue #(logic [31:0]) word_queue_t;
typedef GenericQueue #(logic [7:0])  byte_queue_t;

// A struct used as the queue element
typedef struct {
    logic [31:0] addr;
    logic [63:0] data;
    logic        write;
} axi_txn_t;

typedef GenericQueue #(axi_txn_t) txn_queue_t;

module tb ();
    word_queue_t wq = new(64);
    txn_queue_t  tq = new(128);

    initial begin
        logic [31:0] val;
        axi_txn_t    txn;

        // Use the word queue
        void'(wq.push(32'hDEAD_BEEF));
        void'(wq.push(32'hCAFE_BABE));
        void'(wq.pop(val));
        $display("Popped: %08h", val);  // 32'hDEAD_BEEF

        // Use the transaction queue
        txn.addr  = 32'h1000;
        txn.data  = 64'hABCD_EFAB_CDEF_1234;
        txn.write = 1'b1;
        void'(tq.push(txn));
        $display("Queue size: %0d", tq.size());
    end
endmodule
```

This example shows how packages, parameterised classes, and typedefs work together to create
reusable, type-safe data structures -- a common pattern in professional verification environments.

---

## Quick Reference: Common Mistakes

| Mistake | Consequence | Fix |
|---------|-------------|-----|
| Using `` `include`` instead of packages | Duplicate definitions, name clashes | Move to a named package |
| Wildcard import of two packages with same-named item | Ambiguity error (good) or silent wrong resolution | Use explicit imports |
| `typedef` without `packed` keyword on struct used in RTL | Unpredictable bit layout | Add `packed` |
| Forward typedef for a struct (not legal) | Compile error | Use a class or restructure |
| Importing a package inside a module body but using the type in the port list | Compile error | Move import to module header |
| Circular package imports | Compile error | Extract shared types to a third package |
| Declaring at `$unit` scope | Order-dependent, non-portable | Put declarations in packages |
