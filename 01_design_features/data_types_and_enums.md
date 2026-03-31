# Data Types and Enumerations in SystemVerilog

## Overview

SystemVerilog extends Verilog's type system significantly. Understanding the distinctions between
2-state and 4-state types, the various aggregate types (struct, union, enum), and the string/chandle
types is essential for both RTL design and verification. These topics appear in virtually every
senior SystemVerilog interview.

---

## Fundamentals

### Q1. What is the difference between `logic`, `reg`, and `wire` in SystemVerilog?

**Question:** Explain the differences between `logic`, `reg`, and `wire`. When should you use each?

**Answer:**

In Verilog, `wire` models a net (driven continuously) and `reg` models a variable (driven
procedurally). The distinction caused confusion because `reg` does not imply a register in hardware
-- a `reg` assigned in `always @(*)` synthesises to combinational logic.

SystemVerilog introduces `logic`, which is a 4-state variable type that replaces `reg` in most
contexts. The key distinctions are:

| Type    | Kind     | Driver          | States | Use Case                          |
|---------|----------|-----------------|--------|-----------------------------------|
| `wire`  | Net      | Continuous/port | 4      | Connecting modules, multiple drivers |
| `reg`   | Variable | Procedural      | 4      | Legacy Verilog procedural code    |
| `logic` | Variable | Procedural      | 4      | Preferred over `reg` in SystemVerilog |

The critical difference between `wire` and `logic`:
- `wire` supports multiple drivers (resolved via strength); `logic` does NOT support multiple
  drivers (a second driver causes a compile error, which is usually what you want in RTL).
- `logic` can be driven by both `always` blocks and `assign` statements, making it versatile.
- `reg` and `logic` are functionally equivalent in most synthesisers; `logic` is preferred
  because the name is less misleading.

```systemverilog
// Correct: wire for inter-module connections with potential multiple drivers
wire        bus_oe;
wire [31:0] data_bus; // tri-state bus (wire resolves X vs Z vs value)

// Correct: logic for signals driven from a single always block
logic [7:0] counter;
logic       valid;

// Avoid: reg -- legal but semantically misleading
reg [7:0]   old_style_counter; // synthesises identically to logic [7:0]
```

**Common mistake:** Candidates often say "`reg` implies a flip-flop." It does not. The flip-flop
is inferred by the clock sensitivity list in `always_ff`, not by the type name.

---

### Q2. What are 2-state types and when should you use them?

**Question:** Name the 2-state types in SystemVerilog and explain their trade-offs versus 4-state
types.

**Answer:**

4-state types can hold the values `0`, `1`, `X` (unknown), and `Z` (high-impedance). 2-state types
hold only `0` and `1`.

| 2-State Type | Width          | Signed | Equivalent 4-State |
|--------------|----------------|--------|--------------------|
| `bit`        | 1              | No     | `logic`            |
| `byte`       | 8              | Yes    | `logic signed [7:0]` |
| `shortint`   | 16             | Yes    | `logic signed [15:0]` |
| `int`        | 32             | Yes    | `logic signed [31:0]` |
| `longint`    | 64             | Yes    | `logic signed [63:0]` |

Trade-offs:

- **Simulation performance:** 2-state types simulate faster because the simulator does not need to
  track the X/Z states. For large testbench models and reference models, this matters.
- **Reset verification:** Using 2-state types in RTL hides X-propagation bugs. If a register is
  never reset and the design relies on its power-on state being `0`, a 2-state simulation will pass
  but a 4-state simulation (or silicon) may fail. Always use `logic` (4-state) in synthesisable RTL.
- **Testbench classes:** Using `int`, `bit`, and `byte` in testbench classes is idiomatic and
  efficient for purely behavioural models.

```systemverilog
// RTL: always use 4-state
module dut (
    input  logic        clk,
    input  logic [31:0] data_in,
    output logic [31:0] data_out
);

// Testbench/class: 2-state is fine and faster
class packet;
    int          length;      // 32-bit signed, 2-state
    bit [7:0]    payload [];  // dynamic array of bytes
    bit          valid;
endclass
```

---

### Q3. How do you declare and use enumerations in SystemVerilog?

**Question:** Declare an enum for FSM states and demonstrate the built-in enum methods.

**Answer:**

Enumerations provide named symbolic constants and are essential for readable FSM coding. They also
allow tools to check that all states are handled.

```systemverilog
// Basic enum declaration -- base type defaults to int (32-bit, 2-state)
typedef enum logic [1:0] {
    IDLE  = 2'b00,
    READ  = 2'b01,
    WRITE = 2'b10,
    DONE  = 2'b11
} state_t;

state_t current_state, next_state;

// Enum built-in methods
module enum_methods_demo;
    typedef enum {RED, ORANGE, GREEN, BLUE} colour_t;
    colour_t c;

    initial begin
        c = colour_t.first();   // RED (first member)
        c = colour_t.last();    // BLUE (last member)
        c = c.next();           // wraps: BLUE.next() = RED
        c = c.prev();           // wraps: RED.prev() = BLUE
        $display("Num members: %0d", colour_t.num());  // 4
        $display("Name: %s", c.name());                // "RED" (string)
    end
endmodule
```

**Important detail:** When specifying a base type (e.g., `logic [1:0]`), the enum values must fit
within that width. Using `logic` as the base type makes the enum 4-state, which allows X/Z
propagation in simulation -- preferred for RTL.

**Common mistake:** Candidates forget that `next()` and `prev()` wrap around. Also, when casting
an integer to an enum (`state_t'(value)`), there is no runtime check that the value is a valid
member. The `$cast()` system function performs a checked cast and returns 0 on failure.

---

### Q4. What is the difference between packed and unpacked structs?

**Question:** Explain packed versus unpacked structs and give a use case for each.

**Answer:**

```systemverilog
// PACKED struct: contiguous bits, can be used as a single vector
// Layout in memory: [31:24]=src_addr, [23:16]=dst_addr, [15:8]=length, [7:0]=flags
typedef struct packed {
    logic [7:0] src_addr;
    logic [7:0] dst_addr;
    logic [7:0] length;
    logic [7:0] flags;
} packet_header_t;  // Total: 32 bits

packet_header_t hdr;
logic [31:0]    raw_bits;

assign raw_bits = hdr;          // valid: packed struct IS a 32-bit vector
assign hdr      = raw_bits;     // valid: cast back to struct
hdr[31:24]      = 8'hAB;        // valid: bit-select on packed struct

// UNPACKED struct: each member is independently allocated
// Cannot be used as a vector
typedef struct {
    int          count;         // 32-bit int
    real         voltage;       // 64-bit IEEE float
    string       label;         // variable-length string
    logic [15:0] data;
} measurement_t;                // NOT a contiguous bit vector

measurement_t m;
m.count   = 42;
m.voltage = 3.3;
m.label   = "vdd";
// logic [63:0] x = m;          // ERROR: cannot cast unpacked struct to vector
```

**Use packed structs for:** Protocol headers, register maps, signal bundles that must be sliced or
cast to a raw vector (common in AXI, PCIe register modelling).

**Use unpacked structs for:** Testbench data containers mixing types (real, string, int), reference
model state, covering heterogeneous data.

---

### Q5. What is a tagged union and how does it differ from a regular union?

**Question:** Explain SystemVerilog unions, including tagged unions, and describe when you would use each.

**Answer:**

A union allows multiple members to share the same storage. Only one member should be "active" at
a time, but a regular union does not enforce this.

```systemverilog
// Regular union -- all members share bits, no enforcement
typedef union packed {
    logic [31:0] word;
    logic [1:0][15:0] halfwords; // two 16-bit halves
    logic [3:0][7:0]  bytes;     // four bytes
} data_union_t;

data_union_t u;
u.word = 32'hDEAD_BEEF;
$display("%h", u.bytes[3]); // DE -- reinterprets same bits

// Tagged union -- includes a tag field that tracks which member is active
// Provides type safety; reading the wrong member is a runtime error
typedef union tagged {
    int   int_val;
    real  real_val;
    logic [7:0] byte_val;
} variant_t;

variant_t v;
v = tagged int_val 42;    // set tag to int_val, value to 42

// Reading active member:
case (v) matches
    tagged int_val .i  : $display("int: %0d", i);
    tagged real_val .r : $display("real: %f", r);
    tagged byte_val .b : $display("byte: %h", b);
endcase
```

**Tagged unions** are primarily a verification/SystemVerilog feature. Regular packed unions are
synthesisable (used for re-interpreting bit layouts). Tagged unions are not synthesisable.

---

## Intermediate

### Q6. How does `typedef` improve code maintainability in large designs?

**Question:** Demonstrate how `typedef` is used with structs, enums, and parameterized types, and
explain why it is important for design reuse.

**Answer:**

```systemverilog
// Without typedef: type is anonymous, cannot be reused cleanly
struct packed { logic [7:0] addr; logic [7:0] data; } reg1, reg2;

// With typedef: named type, reusable and easy to change centrally
typedef logic [7:0] byte_t;
typedef logic [31:0] word_t;

typedef struct packed {
    logic        valid;
    logic [6:0]  addr;
    word_t       data;   // using previously defined typedef
} reg_access_t;

// Parameterised typedef (SV-2012)
// Cannot directly parameterize a typedef, but can use a class or package
// Common pattern: use package-level typedefs

// In a package:
package bus_pkg;
    parameter int DATA_W = 32;
    typedef logic [DATA_W-1:0] bus_data_t;
    typedef struct packed {
        logic            valid;
        logic [7:0]      addr;
        bus_data_t       data;
    } bus_txn_t;
endpackage

// In a module:
import bus_pkg::*;
module my_module (
    input  bus_txn_t txn_in,
    output bus_txn_t txn_out
);
```

**Why it matters:** Changing a data width in one `typedef` propagates everywhere. Without
`typedef`, changing from 32-bit to 64-bit data requires modifying every signal declaration --
error-prone in large designs.

---

### Q7. Explain the `string` type and its common methods.

**Question:** What is the `string` type in SystemVerilog? How does it differ from a `reg [N*8-1:0]`
array of characters? Show common string operations.

**Answer:**

`string` is a built-in dynamic type that holds a variable-length sequence of characters. It is
NOT synthesisable; it is a testbench/class construct.

```systemverilog
string s1 = "Hello";
string s2 = ", World";
string s3;

// Concatenation
s3 = {s1, s2};         // "Hello, World"

// Built-in methods
int    len  = s1.len();           // 5
string upper = s1.toupper();      // "HELLO"
string lower = s1.tolower();      // "hello"
string sub   = s1.substr(1, 3);   // "ell" (indices 1 to 3 inclusive)
int    cmp   = s1.compare(s2);    // 0 = equal, negative/positive otherwise
int    icmp  = s1.icompare(s2);   // case-insensitive compare
bit    found = s1.putc(0, "h");   // modifies char at index 0
byte   ch    = s1.getc(0);        // returns ASCII of char at index 0
int    atoi  = "42".atoi();       // 42 (string to int)
string fromi = string'(42);       // illegal: use $sformatf instead

string formatted;
formatted = $sformatf("Value = %0d, Hex = 0x%08h", 255, 255);
// "Value = 255, Hex = 0x000000ff"
```

**Contrast with `reg [N*8-1:0]`:** A packed reg array has fixed width and is synthesisable.
String operations on it require manual bit manipulation. The `string` type is dynamic and provides
rich methods, but only works in simulation.

---

### Q8. What is `chandle` and when would you use it?

**Question:** What is the `chandle` type in SystemVerilog and what is its primary use case?

**Answer:**

`chandle` is an opaque pointer type that holds a reference to a C object or structure allocated
outside SystemVerilog (via DPI-C). It is the SystemVerilog equivalent of a `void *` in C.

```systemverilog
// DPI-C import: C function returns a handle to an opaque C struct
import "DPI-C" function chandle create_reference_model(int seed);
import "DPI-C" function void    drive_reference_model(chandle model, int data_in);
import "DPI-C" function int     read_reference_model(chandle model);
import "DPI-C" function void    destroy_reference_model(chandle model);

module tb;
    chandle ref_model;

    initial begin
        ref_model = create_reference_model(42);   // get C pointer
        drive_reference_model(ref_model, 8'hAB);
        $display("Ref output: %0h", read_reference_model(ref_model));
        destroy_reference_model(ref_model);
        ref_model = null; // chandle can be set to null
    end
endmodule
```

**Key properties of `chandle`:**
- Cannot be assigned any value except from a DPI-C return or `null`.
- Cannot be cast to/from integers.
- Comparison operators (`==`, `!=`) work, primarily to check against `null`.
- Not synthesisable; purely a simulation/verification construct.

---

### Q9. What are the rules for enum base types and value assignment?

**Question:** What base types can an enum have? What happens if you assign an out-of-range value?
What is the result of `state_t'(5)` when `state_t` is a 2-bit enum?

**Answer:**

```systemverilog
// Default base type is int (32-bit, 2-state, signed)
typedef enum { A, B, C } default_enum_t; // values: A=0, B=1, C=2

// Explicit base type -- must be an integral type
typedef enum logic [2:0] { // 4-state, 3-bit
    S0 = 3'b000,
    S1 = 3'b001,
    S2 = 3'b010,
    S3 = 3'b011
} state_t;

// Auto-increment from explicit value
typedef enum int {
    ERR_NONE  = 0,
    ERR_PARITY,    // 1 (auto)
    ERR_FRAME,     // 2 (auto)
    ERR_OVERFLOW = 10,
    ERR_UNDERFLOW  // 11 (auto)
} error_t;
```

**Out-of-range casting:**

```systemverilog
typedef enum logic [1:0] { IDLE=0, RUN=1, DONE=2 } sm_t;

sm_t s;
s = sm_t'(3);   // Static cast: compiles, no runtime error
                // value 3 is assigned even though no enum member has value 3
                // s.name() would return "" (empty string)

// Safe alternative:
sm_t s2;
int  raw = 3;
if (!$cast(s2, raw)) begin
    $display("Invalid enum value: %0d", raw);
end
```

**The interview trap:** `sm_t'(3)` is a static cast and performs no runtime validation. `$cast()`
is a dynamic cast that returns 0 if the value is not a valid enum member. Always use `$cast()` when
converting from runtime values.

---

### Q10. How do packed structs behave in port connections and assignments?

**Question:** Can a packed struct be used directly as a module port? Show how struct port
connections work and the rules for assignment compatibility.

**Answer:**

```systemverilog
// Define struct type in a package
package my_pkg;
    typedef struct packed {
        logic        valid;
        logic [6:0]  addr;
        logic [31:0] data;
    } txn_t;  // Total: 1 + 7 + 32 = 40 bits
endpackage

// Module with struct port
module producer
    import my_pkg::*;
(
    input  logic clk,
    output txn_t txn_out
);
    always_ff @(posedge clk) begin
        txn_out.valid <= 1'b1;
        txn_out.addr  <= 7'h5A;
        txn_out.data  <= 32'hDEAD_BEEF;
    end
endmodule

module consumer
    import my_pkg::*;
(
    input  logic clk,
    input  txn_t txn_in
);
    always_ff @(posedge clk) begin
        if (txn_in.valid)
            $display("Received data: %h at addr %h", txn_in.data, txn_in.addr);
    end
endmodule

module top
    import my_pkg::*;
();
    logic clk;
    txn_t txn_wire;

    producer p (.clk(clk), .txn_out(txn_wire));
    consumer c (.clk(clk), .txn_in(txn_wire));

    // Assignment rules:
    txn_t a, b;
    logic [39:0] raw;
    assign b   = a;          // valid: same type
    assign raw = a;          // valid: packed struct to vector (implicit)
    assign a   = raw;        // valid: vector to packed struct (implicit)
    // assign b = raw_different_struct; // INVALID: different struct types are incompatible
endmodule
```

**Key rule:** Two packed struct types are assignment-compatible only if they are the same named
type. Structural equivalence (same bit layout) is NOT sufficient in SystemVerilog.

---

## Advanced

### Q11. How does X-propagation differ between 2-state and 4-state simulations?

**Question:** Describe a scenario where a 2-state simulation passes but a 4-state simulation (or
silicon) fails. How do you mitigate this risk?

**Answer:**

```systemverilog
// Example: Register without reset
module broken_design (
    input  logic clk,
    input  logic enable,
    input  logic [7:0] data_in,
    output logic [7:0] data_out
);
    logic [7:0] internal_reg; // NO reset

    always_ff @(posedge clk) begin
        if (enable)
            internal_reg <= data_in;
    end

    assign data_out = internal_reg; // X at time 0 in 4-state sim
endmodule
```

In a 2-state simulation, `internal_reg` initialises to `0` automatically. The design appears to
work. In a 4-state simulation, `internal_reg` starts as `8'hXX`. Any logic downstream that depends
on this register before the first `enable` will propagate X, causing assertions to fail and
exposing the missing reset.

**Mitigation strategies:**

1. **Always provide resets** for registers that affect observable outputs:
   ```systemverilog
   always_ff @(posedge clk or negedge rst_n) begin
       if (!rst_n) internal_reg <= 8'h00;
       else if (enable) internal_reg <= data_in;
   end
   ```

2. **Use `$isunknown()`** in assertions to detect X propagation:
   ```systemverilog
   assert_no_x: assert property (
       @(posedge clk) disable iff (!rst_n)
       !$isunknown(data_out)
   );
   ```

3. **Lint tools:** Enable X-propagation checks (Mentor Questa X-mode, Synopsys VCS X-prop).

---

### Q12. Explain the difference between `void` functions and tasks. When is `void` used as a type?

**Question:** When is `void` used in SystemVerilog? What is the difference between a void function
and a task?

**Answer:**

`void` is used as a function return type when the function has no return value. It is also used to
discard the return value of a function call.

```systemverilog
// Void function: no return value, executes in zero simulation time
function void print_status(string msg, int val);
    $display("[%0t] %s: %0d", $time, msg, val);
endfunction

// Task: can consume simulation time (blocking), can have output ports
task automatic wait_for_ready(
    input  logic        clk,
    input  logic        ready,
    output logic [7:0]  data_out
);
    @(posedge clk iff ready);
    data_out = 8'hFF;
endtask

// Key differences:
// - Function: zero time, no timing control (@, #, wait), cannot call tasks
// - Task: can consume time, can use @/#/wait, can call functions
// - Void function: like a task with no outputs, but zero-time

// Using void to discard function return value
function int compute(int a, int b);
    return a + b;
endfunction

initial begin
    int result;
    result = compute(3, 4);  // normal use
    void'(compute(3, 4));    // explicitly discarding return value (suppresses warning)
endmodule
```

---

### Q13. What are the rules for struct member ordering in packed structs?

**Question:** In a packed struct, in what order do members appear in the final bit vector? Why does
this matter for hardware design?

**Answer:**

```systemverilog
typedef struct packed {
    logic [7:0]  field_a;  // MSB: bits [23:16]
    logic [7:0]  field_b;  // Mid: bits [15:8]
    logic [7:0]  field_c;  // LSB: bits [7:0]
} my_struct_t;             // Total: 24-bit vector

my_struct_t s;
logic [23:0] raw;

// The FIRST declared member occupies the MOST SIGNIFICANT bits
// s[23:16] = field_a, s[15:8] = field_b, s[7:0] = field_c

assign raw = s;
// raw[23:16] = s.field_a
// raw[15:8]  = s.field_b
// raw[7:0]   = s.field_c
```

**Why it matters:** When modelling protocol headers (e.g., Ethernet, AXI), the bit ordering of
the struct must match the wire protocol exactly. If your protocol spec defines the header as
`[version(4b)][type(4b)][length(8b)][data(16b)]`, the struct must be declared with `version`
first for the packed layout to match.

**Common mistake:** Assuming that the last-declared member is the MSB (as in some other languages).
In SystemVerilog, the first-declared member is the MSB of the packed vector.

---

### Q14. How do you implement a type-parameterized container using typedef and class?

**Question:** Implement a generic stack that can hold any data type, demonstrating parameterized
classes and their relationship to typedef.

**Answer:**

```systemverilog
// Parameterized class -- note: typedef cannot be directly parameterized
// but classes can, and typedef can alias a specific parameterization
class generic_stack #(type T = int, int DEPTH = 16);
    local T   data [DEPTH];
    local int top_ptr;

    function new();
        top_ptr = 0;
    endfunction

    function bit push(T item);
        if (top_ptr >= DEPTH) begin
            $display("Stack overflow");
            return 0;
        end
        data[top_ptr++] = item;
        return 1;
    endfunction

    function bit pop(output T item);
        if (top_ptr == 0) begin
            $display("Stack underflow");
            return 0;
        end
        item = data[--top_ptr];
        return 1;
    endfunction

    function int size();
        return top_ptr;
    endfunction
endclass

// Typedef for specific specialisations
typedef generic_stack #(int, 32)     int_stack_t;
typedef generic_stack #(logic [7:0]) byte_stack_t;

// Usage
module stack_test;
    initial begin
        int_stack_t  istack = new();
        byte_stack_t bstack = new();
        int          val;

        istack.push(10);
        istack.push(20);
        istack.pop(val); // val = 20

        bstack.push(8'hAB);
    end
endmodule
```

---

### Q15. Describe the implications of using `rand` with enums and structs.

**Question:** Can `rand` be applied to enum and struct members? What are the constraints on random
enum values?

**Answer:**

```systemverilog
typedef enum logic [1:0] {
    IDLE  = 2'b00,
    READ  = 2'b01,
    WRITE = 2'b10
    // Note: 2'b11 is NOT a valid enum value
} op_t;

class rand_demo;
    rand op_t    operation;   // random enum
    rand int     count;
    rand struct packed {
        logic [7:0] addr;
        logic [7:0] data;
    } payload;               // random packed struct

    // When 'operation' is randomized, the solver considers only
    // valid enum values: IDLE, READ, WRITE
    // The value 2'b11 will never be generated unless explicitly constrained

    constraint valid_count {
        count inside {[1:10]};
    }

    // Constraining enum:
    constraint write_heavy {
        operation dist {
            WRITE := 60,    // 60% weight
            READ  := 30,    // 30% weight
            IDLE  := 10     // 10% weight
        };
    }
endclass

// Verification
module rand_test;
    initial begin
        rand_demo d = new();
        repeat (100) begin
            assert(d.randomize());
            // operation is guaranteed to be IDLE, READ, or WRITE
            assert(d.operation != 2'b11); // this assertion always passes
        end
    end
endmodule
```

**Key insight:** The SystemVerilog randomisation solver automatically constrains enum variables to
valid enumeration values. You do not need to manually exclude invalid values. However, if the base
type has more values than enum members, the solver still respects this. This is why using a
4-state `logic` base type with exactly the right width is good practice.

---

### Q16. What happens when you compare two enum variables with `==` vs `===`?

**Question:** When are `==` and `===` different for enum comparisons? Why does this matter in
formal verification and simulation?

**Answer:**

```systemverilog
typedef enum logic [1:0] { A=2'b00, B=2'b01, C=2'b10 } state_t;

state_t s1, s2;

// In simulation, s1 and s2 start as 2'bXX (4-state logic base)

// == (equality): if either operand has X or Z, result is X (unknown)
// === (case equality): X matches X, Z matches Z, always returns 0 or 1

initial begin
    // Before any assignment: s1 = 2'bXX
    if (s1 == A)   $display("==  match");   // X (unknown) -- if-branch NOT taken
    if (s1 === A)  $display("=== match");   // 0 (2'bXX !== 2'b00) -- NOT taken
    if (s1 === s2) $display("=== equal");   // 1 (XX === XX) -- TAKEN

    // Practical implication: use === to check for X values explicitly
    if (s1 === 2'bXX) $display("State is undefined (X)"); // detecting X

    // In formal verification:
    // assume (s1 != 2'b11); // exclude invalid enum value from formal state space
    // formal tools treat === differently -- consult tool documentation
end
```

**Why it matters:** In simulation, using `==` with an X-valued enum silently propagates X through
`if` conditions, hiding bugs. Using `===` for explicit X-state checking in assertions and debug
code is critical for finding reset-related issues.

---

### Q17. How are enum members scoped? Can two enums share the same member name?

**Question:** Explain enum name scoping in SystemVerilog. What error occurs if two enums in the
same scope define the same member name, and how do you resolve it?

**Answer:**

```systemverilog
// ERROR: both enums define RED in the same scope
// typedef enum { RED, GREEN, BLUE } colour_t;
// typedef enum { RED, AMBER, WHITE } light_t;  // compile error: RED redefined

// SOLUTION 1: Use prefixes (common in RTL)
typedef enum logic [1:0] {
    COL_RED = 2'b00, COL_GREEN = 2'b01, COL_BLUE = 2'b10
} colour_t;

typedef enum logic [1:0] {
    LIT_RED = 2'b00, LIT_AMBER = 2'b01, LIT_WHITE = 2'b10
} light_t;

// SOLUTION 2: Encapsulate in packages (different scopes)
package colour_pkg;
    typedef enum { RED, GREEN, BLUE } colour_t;
endpackage

package light_pkg;
    typedef enum { RED, AMBER, WHITE } light_t;  // different package scope
endpackage

// Usage with explicit scope:
colour_pkg::colour_t c = colour_pkg::RED;
light_pkg::light_t   l = light_pkg::RED;
```

**Best practice:** Always use either prefixes or packages for enum types in shared/IP code to
avoid name collisions. This is especially important in large projects where multiple engineers
define enums.

---

### Q18. Explain the `void` cast and when it is necessary.

**Question:** What is `void'(expression)` and when must you use it?

**Answer:**

`void'(expression)` evaluates the expression and discards the result. It is used when:

1. A function with a return value is called purely for its side effects.
2. The simulator or lint tool issues a warning about unused return values.
3. The function is also usable as a task (cannot be called with void' in task context).

```systemverilog
class tracker;
    int count;
    function int increment();
        return ++count;
    endfunction
endclass

module tb;
    tracker t = new();

    initial begin
        int val;
        val = t.increment();  // use return value
        void'(t.increment()); // explicitly discard -- suppresses lint warning

        // Common case: $cast returns 0 on failure
        // If you are certain the cast will succeed:
        typedef enum { A, B, C } e_t;
        e_t e;
        void'($cast(e, 2));  // suppress "unused return" warning
                             // BUT: in production code, always check the return!
    end
endmodule
```

**Interview note:** Seeing `void'(...)` in production code should raise a flag. While syntactically
correct, ignoring the return value of `$cast()` means a failed cast goes undetected. The idiomatic
correct pattern is `assert($cast(e, val));`.

---

### Q19. What is the difference between `static` and `automatic` lifetime for variables?

**Question:** Explain static versus automatic variable lifetime. What is the default lifetime for
module-level variables vs. function variables? Give an example where the wrong choice causes a bug.

**Answer:**

```systemverilog
// Module-level variables: STATIC by default
// Exist for the entire simulation, shared across all procedural blocks
module counter_mod;
    logic [7:0] count; // static: shared, persists across all initial/always blocks

    initial count = 0;
    always @(...) count++;
endmodule

// Function/Task in a module: STATIC by default unless module is 'automatic'
// This causes bugs with recursive functions and re-entrant calls!
module static_function_bug;
    function int factorial(int n); // STATIC by default -- NOT safe for recursion
        if (n <= 1) return 1;
        return n * factorial(n-1); // The local variable 'n' is SHARED -- BROKEN
    endfunction
    // factorial(5) may give wrong result because 'n' is shared across calls

    // FIX: declare function as automatic
    function automatic int safe_factorial(int n);
        if (n <= 1) return 1;
        return n * safe_factorial(n-1); // each call has its own copy of 'n'
    endfunction
endmodule

// Programs and classes: AUTOMATIC by default
program tb;
    // all variables here are automatic by default -- good for testbenches
endprogram

class my_class;
    // all member functions are automatic -- correct for OOP
endclass
```

**The critical rule:** Always declare tasks and functions as `automatic` if they are:
- Recursive
- Called from multiple threads simultaneously (fork/join)
- In a module (not a program or class)

Forgetting `automatic` in module-level functions is a common source of race conditions in
testbenches.

---

### Q20. How do you use the scope resolution operator `::` with enums and packages?

**Question:** Demonstrate the `::` operator for enum methods, package members, and class static
members. What would happen without it?

**Answer:**

```systemverilog
package constants;
    parameter int MAX_DEPTH = 256;
    typedef enum logic [1:0] { IDLE, BUSY, ERROR, DONE } status_t;
endpackage

class processor;
    static int instance_count = 0;  // class static member

    typedef enum { LOW, MED, HIGH } priority_t; // nested typedef

    function new();
        instance_count++; // access via this class
    endfunction
endclass

module scope_demo;
    import constants::*; // wildcard import -- all names brought in

    // Explicit scope resolution when wildcard import creates ambiguity
    constants::status_t s1;  // explicit package scope
    status_t            s2;  // works due to wildcard import

    initial begin
        // Enum method via type name (not instance)
        $display("First status: %s", constants::status_t.first().name());
        $display("Num statuses: %0d", status_t.num()); // via wildcard import

        // Class static member
        processor p1 = new();
        processor p2 = new();
        $display("Instances: %0d", processor::instance_count); // 2

        // Nested typedef from class
        processor::priority_t pri = processor::HIGH;

        // Without :: there would be ambiguity or name resolution failure:
        // status_t first_val = first(); // ERROR: first() is not a free function
        // must be: status_t::first() or status_t.first() (method on type)
    end
endmodule
```

**Summary of `::` uses:**
1. `package_name::member` -- access package-level item
2. `enum_type::method()` -- call enum built-in method via type (same as `.method()` on instance)
3. `class_name::static_member` -- access class static without an instance
4. `class_name::nested_type` -- access typedef declared inside a class
