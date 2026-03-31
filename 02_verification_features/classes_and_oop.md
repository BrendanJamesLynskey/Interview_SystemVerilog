# Classes and Object-Oriented Programming in SystemVerilog

## Overview

SystemVerilog's class system brings full OOP to hardware verification. Classes model transactions,
environments, drivers, monitors, scoreboards, and the entire UVM component tree. Understanding
class declaration, instantiation, inheritance, polymorphism, abstract classes, static members,
parameterised classes, and `$cast` is essential for any verification engineer at a senior level.
These topics appear in almost every UVM interview.

---

## Fundamentals

### Q1. How is a class declared and instantiated in SystemVerilog, and how does garbage collection work?

**Question:** Show how to declare a class, instantiate an object, and explain the memory model. How
are objects reclaimed?

**Answer:**

A class is declared with the `class ... endclass` block. Objects are created with `new()`. Class
variables hold *handles* (references), not values -- they are analogous to pointers in C++.

```systemverilog
class packet;
    // Member variables (properties)
    logic [31:0] addr;
    logic [7:0]  data;
    int          length;

    // Constructor (called by new())
    function new(logic [31:0] a = '0, int len = 1);
        addr   = a;
        length = len;
        data   = '0;
    endfunction

    // Member function (method)
    function void display();
        $display("[PKT] addr=%08h data=%02h length=%0d", addr, data, length);
    endfunction

    // Function that returns a value
    function logic [31:0] end_addr();
        return addr + length - 1;
    endfunction

endclass

// Instantiation
module tb ();
    packet p1, p2;  // Declares two handles (both null at this point)

    initial begin
        p1 = new(32'h1000, 4);  // Allocates object, calls constructor
        p2 = new();             // Default arguments: addr=0, length=1

        p1.display();           // Calls method on p1
        p2.addr = 32'h2000;     // Direct field access

        p1 = null;  // p1 no longer references the object
        // If no other handle points to that object, the simulator's
        // garbage collector reclaims the memory.
    end
endmodule
```

**Garbage collection:** SystemVerilog uses automatic reference counting (implementation-defined).
An object is eligible for collection when its reference count drops to zero -- i.e., no live handle
points to it. Unlike C++, there is no `delete` keyword. Engineers must be careful about circular
references (A holds a handle to B, B holds a handle to A): both objects may never be collected,
causing a memory leak.

**Common mistake:** Candidates say "assigning `null` frees memory." It does not directly -- it
decrements the reference count. Memory is freed only when the count reaches zero.

---

### Q2. What is the difference between a class handle and a class object?

**Question:** Explain the difference between `packet p` and `packet p = new()`. What does
assignment copy?

**Answer:**

- A **handle** is a variable that can hold a reference to an object. It occupies a fixed amount
  of memory (like a pointer). A handle that is not yet assigned holds the value `null`.
- An **object** is the heap-allocated instance created by `new()`.

```systemverilog
packet p1;           // Handle p1, currently null
packet p2 = new();   // Handle p2, refers to a new object
packet p3;

p1 = p2;             // ASSIGNMENT: p1 and p2 now refer to the SAME object
p1.addr = 32'hFFFF;  // Modifying through p1 also changes what p2 sees!

$display(p2.addr);   // Prints 0000FFFF -- both handles share the same object

p3 = new p2;         // COPY CONSTRUCTOR (shallow copy):
                     // p3 refers to a NEW object with the same field values
p3.addr = 32'hAAAA;  // p2 is NOT affected; p3 has its own object
$display(p2.addr);   // Prints 0000FFFF -- p2 unchanged
```

**Summary:**

| Operation | Result |
|-----------|--------|
| `p1 = p2` | Both handles point to the same object (alias) |
| `p1 = new p2` | Shallow copy: new object, same field values |
| `p1 = p2.clone()` (UVM) | Deep copy: new object, recursively copied |

---

### Q3. What are access modifiers and why are they important in verification?

**Question:** Describe `local`, `protected`, and `public`. When should each be used?

**Answer:**

Access modifiers control the visibility of class members from outside the class and from derived
classes. They enforce encapsulation -- the principle that internal state should only be accessible
through controlled interfaces.

```systemverilog
class secure_register;

    // Public: accessible from anywhere (default if no modifier is given)
    logic [31:0] reg_addr;

    // Protected: accessible within this class and any class that extends it,
    //            but NOT from external code.
    protected logic [31:0] shadow_value;  // Internal "mirror" of DUT register

    // Local: only accessible within this class -- not even derived classes
    local logic [31:0] secret_init_value;

    function new();
        secret_init_value = 32'hDEAD_BEEF;  // Only new() can set this
        shadow_value      = '0;
    endfunction

    // Public API: controlled write
    function void write(logic [31:0] val);
        shadow_value = val;
    endfunction

    // Public API: controlled read
    function logic [31:0] read();
        return shadow_value;
    endfunction

endclass

class extended_register extends secure_register;

    function void reset_to_init();
        // shadow_value = shadow_value;  // LEGAL: protected is accessible
        // secret_init_value = '0;       // ILLEGAL: local is not accessible
    endfunction

endclass

module tb ();
    secure_register r = new();
    initial begin
        r.reg_addr = 32'h100;        // LEGAL: public
        r.write(32'hABCD);           // LEGAL: public method
        // r.shadow_value = 32'h0;   // ILLEGAL: protected
        // r.secret_init_value = '0; // ILLEGAL: local
    end
endmodule
```

**Why this matters in verification:** A UVM scoreboard should not directly write to a driver's
internal state. Access modifiers enforce this boundary during development, catching bugs at compile
time rather than runtime.

---

### Q4. How does inheritance work in SystemVerilog classes? What is the `super` keyword?

**Question:** Show a class hierarchy where a derived class extends a base class. How does the
derived class call the base class constructor and methods?

**Answer:**

```systemverilog
// Base transaction class
class bus_txn;
    rand logic [31:0] addr;
    rand logic [31:0] data;
    logic             write;
    int               id;

    // Static counter shared across ALL instances
    static int txn_count = 0;

    function new(logic w = 1'b0);
        write     = w;
        id        = ++txn_count;  // Unique ID per transaction
    endfunction

    // Virtual: derived class can override
    virtual function string to_string();
        return $sformatf("TXN[%0d] %s addr=%08h data=%08h",
                         id, write ? "WR" : "RD", addr, data);
    endfunction

    virtual function bit compare(bus_txn rhs);
        return (addr === rhs.addr) && (data === rhs.data) && (write === rhs.write);
    endfunction

endclass


// Derived class: AXI burst transaction
class axi_burst_txn extends bus_txn;

    rand logic [7:0]  burst_len;    // AXI ARLEN/AWLEN
    rand logic [1:0]  burst_type;   // FIXED, INCR, WRAP
    rand logic [2:0]  burst_size;   // Bytes per beat (2^burst_size)

    // Call super.new() to initialise the base class fields
    function new(logic w = 1'b0);
        super.new(w);               // MUST be first statement in constructor
        burst_type = 2'b01;         // Default INCR
    endfunction

    // Override the virtual function
    virtual function string to_string();
        // Call the base class version, then add our own info
        string base_str = super.to_string();
        return $sformatf("%s len=%0d type=%0d", base_str, burst_len, burst_type);
    endfunction

    // Override compare to also check burst fields
    virtual function bit compare(bus_txn rhs);
        axi_burst_txn rhs_cast;
        if (!$cast(rhs_cast, rhs)) return 1'b0;  // Type mismatch
        return super.compare(rhs) &&
               (burst_len  === rhs_cast.burst_len) &&
               (burst_type === rhs_cast.burst_type);
    endfunction

endclass
```

**Key rules:**
- `super.new()` must be the *first* statement in a derived class constructor if the base class
  constructor has arguments.
- `super.method()` calls the parent's version of a method from within an override.
- If the base class constructor has default arguments, `super.new()` can be omitted (the
  compiler inserts it automatically), but being explicit is best practice.

---

### Q5. What is a virtual method and why is it essential for polymorphism?

**Question:** Explain the `virtual` keyword on a method. What happens when you call a method
through a base-class handle that points to a derived-class object?

**Answer:**

Without `virtual`, method dispatch is **static**: the method called is determined by the type of
the *handle*, not the type of the *object*.

With `virtual`, method dispatch is **dynamic**: the method called is determined by the actual
runtime type of the *object*.

```systemverilog
class animal;
    // Non-virtual: resolved at compile time based on handle type
    function void speak_static();
        $display("Animal sound");
    endfunction

    // Virtual: resolved at run time based on object type
    virtual function void speak();
        $display("Animal sound");
    endfunction
endclass

class dog extends animal;
    virtual function void speak();
        $display("Woof");
    endfunction
    function void speak_static();
        $display("Woof (static)");
    endfunction
endclass

module tb ();
    animal a_handle;
    dog    d_obj = new();

    initial begin
        a_handle = d_obj;  // Base handle pointing at derived object

        a_handle.speak_static();  // Prints "Animal sound" -- static dispatch
        a_handle.speak();         // Prints "Woof" -- dynamic dispatch (virtual)
    end
endmodule
```

**Why this matters in UVM:** The UVM `write()` method in analysis ports is virtual. When a monitor
calls `ap.write(txn)`, the analysis port dispatches to the `write()` implementation in the
scoreboard (or coverage collector) that is actually connected -- even though the port only knows
about the base class type. This is polymorphism in action.

---

### Q6. What is an abstract class (`virtual class`) and when do you use one?

**Question:** Explain virtual (abstract) classes in SystemVerilog. Provide an example where an
abstract class defines a required interface that derived classes must implement.

**Answer:**

A `virtual class` cannot be instantiated directly. It exists solely to define a base interface
(set of methods and properties) that all derived classes must provide. Any `pure virtual function`
declared in the abstract class *must* be overridden in concrete derived classes.

```systemverilog
// Abstract base class: defines what a "checker" must do
virtual class base_checker #(type T = int);

    // Pure virtual: concrete classes MUST implement this
    pure virtual function bit check(T actual, T expected);

    // Pure virtual: must implement a display method
    pure virtual function void report();

    // Concrete method: all checkers share this error counter
    protected int error_count = 0;
    protected int check_count = 0;

    function int get_errors();  return error_count; endfunction
    function int get_count();   return check_count; endfunction

endclass


// Concrete checker for 32-bit data
class data_checker extends base_checker #(logic [31:0]);

    // Must implement all pure virtual functions
    virtual function bit check(logic [31:0] actual, logic [31:0] expected);
        check_count++;
        if (actual !== expected) begin
            $error("[CHECKER] Mismatch: actual=%08h expected=%08h", actual, expected);
            error_count++;
            return 1'b0;
        end
        return 1'b1;
    endfunction

    virtual function void report();
        $display("[CHECKER] %0d checks, %0d errors (%.1f%% pass rate)",
                 check_count, error_count,
                 check_count > 0 ? real'(check_count - error_count) / real'(check_count) * 100 : 0.0);
    endfunction

endclass

// Concrete checker that allows a tolerance band (e.g., for ADC values)
class tolerance_checker extends base_checker #(int);

    int tolerance;

    function new(int tol = 1);
        tolerance = tol;
    endfunction

    virtual function bit check(int actual, int expected);
        check_count++;
        if ((actual < expected - tolerance) || (actual > expected + tolerance)) begin
            $error("[TOL_CHK] Out of range: actual=%0d expected=%0d tol=%0d",
                   actual, expected, tolerance);
            error_count++;
            return 1'b0;
        end
        return 1'b1;
    endfunction

    virtual function void report();
        $display("[TOL_CHK] %0d checks, %0d errors", check_count, error_count);
    endfunction

endclass

module tb ();
    // base_checker bc = new();  // ILLEGAL: cannot instantiate abstract class
    data_checker      dc = new();
    tolerance_checker tc = new(5);  // ±5 tolerance

    // Use through base-class handle (polymorphism)
    base_checker #(logic [31:0]) bc_handle;

    initial begin
        bc_handle = dc;
        void'(bc_handle.check(32'hDEAD, 32'hDEAD));  // pass
        void'(bc_handle.check(32'h0001, 32'h0000));  // fail
        bc_handle.report();
    end
endmodule
```

---

### Q7. What are static members and static methods?

**Question:** Explain the `static` keyword applied to class members and methods. Give a realistic
example of where static members are useful in a verification environment.

**Answer:**

A **static member variable** is shared across all instances of the class -- there is only one copy,
regardless of how many objects exist. A **static method** can be called without an object handle.

```systemverilog
class transaction;

    // Static: single shared counter across ALL transaction objects
    static int next_id    = 0;
    static int total_sent = 0;
    static int total_recv = 0;

    // Instance variables: each object has its own copy
    int         id;
    logic [7:0] payload;

    function new();
        id = next_id++;  // Each new object gets the next ID
    endfunction

    function void send();
        total_sent++;
        $display("[TXN %0d] Sent payload=%02h", id, payload);
    endfunction

    function void receive();
        total_recv++;
    endfunction

    // Static method: called without an object handle
    static function void print_stats();
        $display("[STATS] IDs created: %0d  Sent: %0d  Received: %0d",
                 next_id, total_sent, total_recv);
    endfunction

    // Static method: reset all counters (e.g., between test phases)
    static function void reset_stats();
        next_id    = 0;
        total_sent = 0;
        total_recv = 0;
    endfunction

endclass

module tb ();
    initial begin
        transaction t1 = new();
        transaction t2 = new();
        transaction t3 = new();

        t1.payload = 8'hAA;
        t2.payload = 8'hBB;

        t1.send();
        t2.send();
        t1.receive();

        // Call static method via class name (preferred) or via any handle
        transaction::print_stats();   // IDs:3  Sent:2  Received:1

        transaction::reset_stats();
        transaction::print_stats();   // IDs:0  Sent:0  Received:0
    end
endmodule
```

**Interview tip:** Static members are initialised at elaboration time. They persist for the entire
simulation. This is useful for global counters, ID generators, and singleton configuration objects.

---

## Intermediate

### Q8. How does `$cast` work and when is it necessary?

**Question:** Explain the `$cast` system function. What is the difference between a hard cast and
a dynamic cast?

**Answer:**

In SystemVerilog, you can assign a derived-class handle to a base-class variable (upcasting) --
this is always safe and implicit. Going the other way (downcasting: base handle to derived type)
requires an explicit check because the base handle might point to an object that is not actually of
the derived type.

`$cast` performs a **checked dynamic cast**: it checks at runtime whether the object pointed to
by the source handle is actually an instance of the target class (or a subclass of it).

```systemverilog
class vehicle;
    virtual function string type_name(); return "vehicle"; endfunction
endclass

class car extends vehicle;
    int num_doors;
    virtual function string type_name(); return "car"; endfunction
endclass

class truck extends vehicle;
    real payload_tons;
    virtual function string type_name(); return "truck"; endfunction
endclass

module tb ();
    vehicle v_handle;
    car     c_obj  = new();
    truck   t_obj  = new();
    car     c_cast;

    initial begin
        // UPCAST: safe, implicit (derived -> base)
        v_handle = c_obj;              // Legal: car IS-A vehicle

        // DOWNCAST: requires $cast (base -> derived)
        // Hard cast (compile-time, unchecked): may cause runtime error
        // c_cast = car'(v_handle);    // Verilog-style: no runtime check

        // Dynamic cast: returns 1 on success, 0 on failure
        if ($cast(c_cast, v_handle)) begin
            $display("Cast succeeded: %s with %0d doors",
                     c_cast.type_name(), c_cast.num_doors);
        end else begin
            $display("Cast failed: v_handle does not point to a car");
        end

        // Now point v_handle at a truck and try the car cast again
        v_handle = t_obj;
        if (!$cast(c_cast, v_handle)) begin
            $display("Expected: cannot cast truck to car");
        end
    end
endmodule
```

**In UVM:** `$cast` is used extensively -- for example, when creating a specific sequence item
type from a `uvm_sequence_item` base-class handle retrieved from the factory.

---

### Q9. What are parameterised classes and how are they used in verification?

**Question:** Declare and use a parameterised class. Show a concrete example of a scoreboard that
is parameterised by transaction type.

**Answer:**

A parameterised class is a class template instantiated with specific types or values. The type
parameter `type T = default_type` is the most common form.

```systemverilog
// Generic scoreboard: works for any transaction type T
// Requirement: T must have a compare() method and a to_string() method
class generic_scoreboard #(type T = int);

    protected T  expected_q[$];
    protected T  actual_q[$];
    protected int errors    = 0;
    protected int successes = 0;

    // Add an expected transaction (from stimulus / predictor)
    function void add_expected(T txn);
        expected_q.push_back(txn);
        try_compare();
    endfunction

    // Add an actual transaction (from monitor)
    function void add_actual(T txn);
        actual_q.push_back(txn);
        try_compare();
    endfunction

    local function void try_compare();
        while (expected_q.size() > 0 && actual_q.size() > 0) begin
            T exp = expected_q.pop_front();
            T act = actual_q.pop_front();
            if (exp.compare(act)) begin
                successes++;
            end else begin
                errors++;
                $error("[SB] Mismatch:\n  exp: %s\n  act: %s",
                       exp.to_string(), act.to_string());
            end
        end
    endfunction

    function void report();
        $display("[SB] %0d checks: %0d PASS, %0d FAIL", successes + errors, successes, errors);
        if (expected_q.size() > 0)
            $warning("[SB] %0d expected transactions never matched", expected_q.size());
        if (actual_q.size() > 0)
            $warning("[SB] %0d actual transactions were unexpected", actual_q.size());
    endfunction

endclass


// Concrete transaction
class mem_txn;
    logic [31:0] addr;
    logic [63:0] data;
    logic        write;

    function bit compare(mem_txn rhs);
        return (addr === rhs.addr) && (data === rhs.data) && (write === rhs.write);
    endfunction
    function string to_string();
        return $sformatf("%s addr=%08h data=%016h", write ? "WR" : "RD", addr, data);
    endfunction
endclass

// Specialise the generic scoreboard for mem_txn
typedef generic_scoreboard #(mem_txn) mem_scoreboard_t;

module tb ();
    mem_scoreboard_t sb = new();
    mem_txn exp_txn     = new();
    mem_txn act_txn     = new();

    initial begin
        exp_txn.addr = 32'h1000; exp_txn.data = 64'hABCD; exp_txn.write = 1'b1;
        act_txn.addr = 32'h1000; act_txn.data = 64'hABCD; act_txn.write = 1'b1;

        sb.add_expected(exp_txn);
        sb.add_actual(act_txn);
        sb.report();    // 1 check: 1 PASS, 0 FAIL
    end
endmodule
```

---

### Q10. How do you implement a deep copy (clone) method in SystemVerilog?

**Question:** Implement `copy()` and `clone()` methods for a class hierarchy. What is the
difference between a shallow copy and a deep copy?

**Answer:**

A **shallow copy** (`new obj` or the default copy constructor) copies all field values. If any
field is itself a class handle (reference), both the original and the copy point to the *same*
sub-object. Modifying the sub-object through one handle affects both.

A **deep copy** recursively copies all sub-objects, so the copy is completely independent.

```systemverilog
class payload_data;
    byte data[];

    function new(int size = 0);
        data = new[size];
    endfunction

    // Deep copy of payload
    function payload_data clone();
        payload_data c = new(data.size());
        foreach (data[i]) c.data[i] = data[i];
        return c;
    endfunction
endclass

class packet;
    logic [31:0] addr;
    logic [15:0] length;
    payload_data payload;   // Handle to a sub-object

    function new();
        payload = new(0);
    endfunction

    // Shallow copy: payload handle is copied (aliased!)
    function packet shallow_copy();
        shallow_copy = new this;   // Built-in shallow copy
    endfunction

    // Deep copy: sub-objects are also cloned
    function packet deep_copy();
        deep_copy         = new this;         // Copy scalars
        deep_copy.payload = payload.clone();  // Recursively copy sub-object
    endfunction

endclass

module tb ();
    packet orig = new();
    packet shallow, deep;

    initial begin
        orig.addr         = 32'hAAAA;
        orig.payload      = new(4);
        orig.payload.data = '{8'h01, 8'h02, 8'h03, 8'h04};

        shallow = orig.shallow_copy();
        deep    = orig.deep_copy();

        // Modify orig's payload
        orig.payload.data[0] = 8'hFF;

        // Shallow copy sees the change (same payload object)
        $display("Shallow payload[0] = %02h", shallow.payload.data[0]);  // FF

        // Deep copy is unaffected (independent payload object)
        $display("Deep payload[0]    = %02h", deep.payload.data[0]);     // 01
    end
endmodule
```

**UVM convention:** The `copy()` method updates an existing object's fields from another object,
while `clone()` creates a new object and calls `copy()`. UVM's `uvm_object` base class provides
`copy()` and `clone()` infrastructure, with the `do_copy()` virtual hook for customisation.

---

### Q11. What is the difference between `function` and `task` in class methods?

**Question:** When must a class method be a `task` rather than a `function`? What are the
implications for test execution?

**Answer:**

| Feature | `function` | `task` |
|---------|-----------|--------|
| Simulation time | Cannot consume time (0-time) | Can consume time (wait, @, #) |
| Return value | Can return a value | Void only (output via arguments) |
| Can call | Only functions | Functions and tasks |
| Can use | No timing constructs | `@`, `#`, `wait`, `fork...join` |

```systemverilog
class apb_driver;

    virtual apb_if vif;

    // Function: sets up configuration -- no simulation time consumed
    function void configure(int timeout);
        // Can only call other functions here
        $display("Configuring with timeout=%0d", timeout);
    endfunction

    // Task: drives the interface -- must wait for clock edges
    task automatic drive_transaction(input logic [31:0] addr, logic [31:0] data);
        @(posedge vif.clk);          // Wait for clock -- requires task
        vif.paddr  <= addr;
        vif.pwdata <= data;
        vif.pwrite <= 1'b1;
        vif.psel   <= 1'b1;
        vif.penable <= 1'b0;
        @(posedge vif.clk);
        vif.penable <= 1'b1;

        // Wait for PREADY
        while (!vif.pready) @(posedge vif.clk);

        vif.psel    <= 1'b0;
        vif.penable <= 1'b0;
        @(posedge vif.clk);
    endtask

endclass
```

**Important:** In UVM, `run_phase` is a task (it executes over simulation time). Build phases and
connect phases are functions (they execute at zero time during elaboration). Calling a task from
a function is a compile error.

---

## Advanced

### Q12. What are `extern` method declarations and why would you use them?

**Question:** Explain `extern` methods in SystemVerilog classes. When does the standard require
their use?

**Answer:**

An `extern` declaration inside the class body declares the method's prototype (name, return type,
arguments) without the implementation. The implementation is provided outside the class with the
`classname::method_name` prefix.

```systemverilog
class large_driver;

    virtual apb_if    vif;
    int               num_txns;
    logic [31:0]      last_addr;

    function new(virtual apb_if v);
        vif = v;
    endfunction

    // Prototype only -- implementation is outside the class
    extern task        run();
    extern function    void check_protocol(logic [31:0] addr);
    extern function    string to_string();

endclass

// Out-of-body implementation using the scope resolution operator
task large_driver::run();
    forever begin
        @(posedge vif.clk);
        if (vif.psel) check_protocol(vif.paddr);
    end
endtask

function void large_driver::check_protocol(logic [31:0] addr);
    if (addr[1:0] != 2'b00)
        $error("[DRV] Unaligned address: %08h", addr);
    last_addr = addr;
endfunction

function string large_driver::to_string();
    return $sformatf("[DRV] last_addr=%08h txns=%0d", last_addr, num_txns);
endfunction
```

**When to use `extern`:**
1. Splitting large classes across multiple files for maintainability.
2. Circular class references where a method body needs a type that is not yet declared.
3. Enforcing a clean separation between interface (declaration) and implementation.

The standard requires that `extern` be used when a method body refers to a class whose definition
comes after the current class -- i.e., mutual class dependencies.

---

### Q13. How do you implement an interface (pure virtual class) pattern to achieve multiple inheritance-like behaviour?

**Question:** SystemVerilog does not support multiple inheritance. How do you simulate it?

**Answer:**

SystemVerilog allows a class to extend only one base class. To achieve multiple interface
implementation, use abstract base classes (virtual classes with only pure virtual methods) in a
chain:

```systemverilog
// Abstract "interface": anything that can be compared
virtual class comparable #(type T);
    pure virtual function bit equals(T rhs);
    pure virtual function int compare_to(T rhs);  // <0, 0, >0
endclass

// Abstract "interface": anything that can be serialised
virtual class serialisable;
    pure virtual function byte unsigned to_bytes()[];
    pure virtual function void from_bytes(byte unsigned bytes[]);
endclass

// Intermediate abstract class: implements one interface, declares the other
virtual class base_txn extends comparable #(base_txn);
    rand logic [31:0] addr;
    rand logic [31:0] data;

    virtual function bit equals(base_txn rhs);
        return (addr === rhs.addr) && (data === rhs.data);
    endfunction

    virtual function int compare_to(base_txn rhs);
        if (addr < rhs.addr) return -1;
        if (addr > rhs.addr) return  1;
        return 0;
    endfunction

    // Subclasses must still implement serialisable-like methods
    pure virtual function string to_string();

endclass

// Concrete class: implements everything
class memory_txn extends base_txn;

    logic write;

    virtual function string to_string();
        return $sformatf("[MTXN] %s addr=%08h data=%08h",
                         write ? "WR" : "RD", addr, data);
    endfunction

endclass
```

The pattern used in UVM is similar: `uvm_object` provides the base infrastructure, and mixins
(classes that extend `uvm_object` and add a specific capability) are chained through single
inheritance. The key insight is that deep hierarchies of abstract classes effectively provide the
same modular composition as multiple inheritance.

---

### Q14. Explain the interaction between class randomisation and OOP. How do constraints compose across an inheritance hierarchy?

**Question:** If a base class has constraint `c1` and a derived class declares a constraint with the
same name `c1`, what happens?

**Answer:**

Constraints in SystemVerilog are **additive**, not overriding. A derived class constraint with the
same name as a base class constraint does NOT replace it -- both are active simultaneously. The
effective constraint is the logical AND of all active constraints (base + derived).

```systemverilog
class base_pkt;
    rand logic [7:0] size;
    rand logic [7:0] mode;

    constraint c_size { size > 0; }         // size must be positive
    constraint c_mode { mode inside {1,2,3}; }
endclass

class derived_pkt extends base_pkt;
    // Tightens c_size -- does NOT replace it
    // Effective: (size > 0) AND (size < 64)  =>  1 <= size < 64
    constraint c_size { size < 64; }

    // New constraint not in base
    constraint c_aligned { size[1:0] == 2'b00; }  // Must be 4-byte multiple
endclass

module tb ();
    derived_pkt p = new();
    initial begin
        repeat (5) begin
            assert (p.randomize());
            $display("size=%0d mode=%0d", p.size, p.mode);
            // size will be in {4, 8, 12, ..., 60}
            // mode will be in {1, 2, 3}
        end
    end
endmodule
```

**To effectively "replace" a base constraint**, you have two options:
1. Give the new constraint a different name (it is additive with the base).
2. Disable the base constraint in the derived class: `constraint c_size { size inside {[1:255]}; }`
   combined with `c_size.constraint_mode(0)` at runtime (not declarative, procedural only).

**Interview tip:** The additive nature of constraints is a common source of interview questions.
Always remember: inheritance concatenates all constraints; it never substitutes.

---

### Q15. What is the `this` handle and what is it used for?

**Question:** Explain the `this` keyword inside a class method. When is it necessary?

**Answer:**

`this` is a special handle that always refers to the current object (the one on which the method
was invoked). It is automatically available inside any non-static method.

```systemverilog
class counter;
    int value;
    string name;

    function new(string name = "default");
        this.name  = name;   // 'this.name' (field) vs 'name' (argument) -- disambiguation
        this.value = 0;
    endfunction

    // Returns the object itself -- enables method chaining
    function counter increment(int amount = 1);
        this.value += amount;
        return this;
    endfunction

    function counter reset();
        this.value = 0;
        return this;
    endfunction

    function void display();
        $display("[%s] value = %0d", this.name, this.value);
    endfunction

endclass

module tb ();
    counter c = new("my_counter");

    initial begin
        // Method chaining via 'return this'
        void'(c.increment(5).increment(3).increment(2));
        c.display();   // [my_counter] value = 10

        void'(c.reset().increment(1));
        c.display();   // [my_counter] value = 1
    end
endmodule
```

**When `this` is necessary:**
1. Disambiguating between a constructor argument and a field of the same name (shown above).
2. Returning the current object from a method (for chaining).
3. Passing the current object to another method or function.
4. In `new this` copy constructors: `derived_obj = new this` copies all fields.

---

## Quick Reference: Common Mistakes

| Mistake | Consequence | Fix |
|---------|-------------|-----|
| Forgetting `virtual` on a method that should be polymorphic | Static dispatch -- wrong method called | Add `virtual` to base class declaration |
| Using `null` handle without checking | Runtime null dereference (fatal) | Guard all handle uses with `if (handle != null)` |
| Assuming `p1 = p2` copies the object | Both handles alias same object | Use `p1 = new p2` or `clone()` for a copy |
| Calling `super.new()` not as first statement | Compile error | Place `super.new()` as the very first line |
| Adding a constraint with same name as base | Both are active (AND'd) | Use a unique name or disable old constraint |
| Instantiating a `virtual class` | Compile error | Only instantiate concrete derived classes |
| Calling a task from a function | Compile error | Refactor: make caller a task, or factor out the time-consuming part |
| Forgetting `automatic` on tasks with local variables | Variables shared across calls in simulation | Always use `automatic` for tasks and functions with local variables |
