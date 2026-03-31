// Challenge 3: UVM Register Model
//
// Objective:
// Create a basic register model using UVM's register abstraction layer (RAL).
// Register models enable abstract register access without low-level protocol
// knowledge, improving testbench reusability.
//
// Scenario:
// Design a register model for a simple IP with 4 registers:
//   - STATUS (0x0): Read-only status register
//     - Bits [7:0]: state_value (read-only)
//     - Bits [15:8]: error_flags (read-only)
//   - CONTROL (0x4): Control register
//     - Bit 0: enable (read-write)
//     - Bit 1: interrupt_en (read-write)
//     - Bits [7:2]: reserved
//   - DATA (0x8): Data register (read-write)
//     - Bits [31:0]: payload (read-write)
//   - INTERRUPT_MASK (0xC): Interrupt mask (read-write)
//     - Bits [31:0]: mask_bits (read-write)
//
// Requirements:
// 1. Define register fields:
//    - Use uvm_reg_field::new() and configure()
//    - Specify access types (RO, RW, RC, RS, etc.)
//    - Set field width and reset values
//
// 2. Define registers:
//    - Use uvm_reg::new() and add_field()
//    - Specify register address and size
//
// 3. Define register block:
//    - Use uvm_reg_block::new() and add_reg()
//    - Specify register address map
//    - Set register addresses
//
// 4. Create register predictor (optional):
//    - Implement a simple predictor that predicts register values
//    - Used by scoreboard for verification
//
// 5. Implement register access functions:
//    - Read register via sequencer
//    - Write register via sequencer
//    - Demonstrate abstract register access
//
// Key Concepts to Implement:
// - Register inheritance hierarchy
// - Field definition and access types
// - Address mapping
// - Automatic vs. manual prediction
// - Register value caching

// Note: This challenge requires the UVM register package.
// If unavailable, provide a simplified implementation using
// standard UVM components.

class status_reg extends uvm_reg;
  `uvm_object_utils(status_reg)

  uvm_reg_field state_value;
  uvm_reg_field error_flags;

  function new(string name = "status_reg");
    super.new(name, 32, UVM_NO_COVERAGE);
  endfunction

  virtual function void build();
    // Add field definitions here
  endfunction
endclass

class control_reg extends uvm_reg;
  `uvm_object_utils(control_reg)

  uvm_reg_field enable;
  uvm_reg_field interrupt_en;

  function new(string name = "control_reg");
    super.new(name, 32, UVM_NO_COVERAGE);
  endfunction

  virtual function void build();
    // Add field definitions here
  endfunction
endclass

class data_reg extends uvm_reg;
  `uvm_object_utils(data_reg)

  uvm_reg_field payload;

  function new(string name = "data_reg");
    super.new(name, 32, UVM_NO_COVERAGE);
  endfunction

  virtual function void build();
    // Add field definitions here
  endfunction
endclass

class interrupt_mask_reg extends uvm_reg;
  `uvm_object_utils(interrupt_mask_reg)

  uvm_reg_field mask_bits;

  function new(string name = "interrupt_mask_reg");
    super.new(name, 32, UVM_NO_COVERAGE);
  endfunction

  virtual function void build();
    // Add field definitions here
  endfunction
endclass

class ip_reg_block extends uvm_reg_block;
  `uvm_object_utils(ip_reg_block)

  status_reg status;
  control_reg control;
  data_reg data;
  interrupt_mask_reg interrupt_mask;

  function new(string name = "ip_reg_block");
    super.new(name, UVM_NO_COVERAGE);
  endfunction

  virtual function void build();
    // Create and add register definitions here
  endfunction
endclass

// Optional: Register predictor and testcase
