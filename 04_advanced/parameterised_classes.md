# Parameterised Classes

## Overview

Parameterised classes enable generic, reusable verification components by allowing specialisation of transaction types, data widths, and other parameters at instantiation time. They are central to building flexible UVM environments.

## Core Concepts

### Class Parameters

Parameters can be declared as class attributes and used in type declarations.

```systemverilog
class queue_t #(type T = int);
  protected T queue[$];

  function void push(T item);
    queue.push_back(item);
  endfunction

  function T pop();
    return queue.pop_front();
  endfunction
endclass

module test;
  queue_t #(bit [31:0]) addr_queue = new();
  queue_t #(string) name_queue = new();
endmodule
```

### Type Parameters

Type parameters allow specialisation of transaction types for drivers and monitors.

```systemverilog
class driver #(type T = uvm_object) extends uvm_driver #(T);
  `uvm_component_param_utils(driver #(T))

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
  endfunction

  task run_phase(uvm_phase phase);
    forever begin
      seq_item_port.get_next_item(req);
      drive_item(req);
      seq_item_port.item_done();
    end
  endtask

  virtual task drive_item(T item);
    // Implement in derived classes
  endtask
endclass
```

### Integral Parameters

Integral parameters allow configuration of data widths and array sizes.

```systemverilog
class fifo #(int DATA_WIDTH = 32, int DEPTH = 16);
  `uvm_object_utils_begin(fifo #(DATA_WIDTH, DEPTH))
    `uvm_field_int(DATA_WIDTH, UVM_DEFAULT)
    `uvm_field_int(DEPTH, UVM_DEFAULT)
  `uvm_object_utils_end

  protected bit [DATA_WIDTH-1:0] memory [DEPTH];
  protected int wr_ptr = 0;
  protected int rd_ptr = 0;

  function void write(bit [DATA_WIDTH-1:0] data);
    memory[wr_ptr] = data;
    wr_ptr = (wr_ptr + 1) % DEPTH;
  endfunction

  function bit [DATA_WIDTH-1:0] read();
    bit [DATA_WIDTH-1:0] data = memory[rd_ptr];
    rd_ptr = (rd_ptr + 1) % DEPTH;
    return data;
  endfunction
endclass
```

### Factory Registration of Parameterised Classes

Parameterised classes require special factory registration using `uvm_component_param_utils`.

```systemverilog
class axi_driver #(type ITEM = axi_item) extends uvm_driver #(ITEM);
  `uvm_component_param_utils(axi_driver #(ITEM))

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
endclass
```

### Constraints on Type Parameters

Constraints can restrict type parameters to specific classes or interfaces.

```systemverilog
class monitor #(type T extends uvm_object) extends uvm_monitor;
  // T must be derived from uvm_object
  T monitored_item;
endclass

class parameterised_sequencer #(type ITEM extends uvm_sequence_item);
  // ITEM must be derived from uvm_sequence_item
  // ...
endclass
```

## Common Patterns

### Generic Transaction Queue

```systemverilog
class transaction_queue #(type T);
  protected T items[$];

  function void add(T item);
    items.push_back(item);
  endfunction

  function int size();
    return items.size();
  endfunction

  function T get(int index);
    return items[index];
  endfunction
endclass
```

### Parameterised Configuration

```systemverilog
class config_obj #(int ADDR_WIDTH = 32, int DATA_WIDTH = 32);
  int addr_width = ADDR_WIDTH;
  int data_width = DATA_WIDTH;
endclass
```

## Key Interview Topics

1. Type parameters and specialisation
2. Integral parameters and constraints
3. Factory registration with parameters
4. Constraint syntax for type parameters
5. Default parameter values
6. Parameter overrides in instantiation
7. Nested parameterised classes
8. Parameterised testcase creation

## Further Reading

- IEEE 1800-2017 Section 8.24: Parameterised Classes
- UVM Class Reference (parameterised components)
- Professional SystemVerilog design patterns
