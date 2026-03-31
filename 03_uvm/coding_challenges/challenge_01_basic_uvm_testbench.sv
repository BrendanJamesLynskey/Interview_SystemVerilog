// Challenge 1: Basic UVM Testbench Structure
//
// Objective:
// Create the fundamental structure of a UVM testbench for a simple interface.
// This exercise covers component hierarchy, build phase, connect phase, and
// basic signal connectivity.
//
// Scenario:
// Design a testbench for a simple 8-bit counter with:
//   - Input: clk, rst_n, enable
//   - Output: count[7:0]
//
// Requirements:
// 1. Define transaction class 'counter_item':
//    - Fields: enable (bit), expected_count (8-bit)
//
// 2. Create 'counter_agent' (uvm_agent):
//    - Contains driver, sequencer, monitor
//    - Active agent (has driver and sequencer)
//
// 3. Create 'counter_driver' (uvm_driver):
//    - Gets items from sequencer
//    - Drives interface signals
//    - Uses virtual interface for signal access
//
// 4. Create 'counter_monitor' (uvm_monitor):
//    - Observes counter output
//    - Collects transactions
//    - Outputs via analysis port
//
// 5. Create 'counter_sequencer' (uvm_sequencer):
//    - Standard sequencer with no additional functionality
//
// 6. Create 'counter_env' (uvm_env):
//    - Instantiates agent
//    - Passes virtual interface via config DB
//
// 7. Create 'counter_test' (uvm_test):
//    - Creates environment
//    - Sets virtual interface in config DB
//    - Runs sequences
//
// Key Points:
// - Use uvm_component_utils for factory registration
// - Use virtual interface passing via config DB
// - Implement build_phase and connect_phase properly
// - Use analysis port in monitor for transaction broadcasting

// Transaction class
class counter_item extends uvm_sequence_item;
  rand bit enable;
  rand bit [7:0] expected_count;

  `uvm_object_utils(counter_item)

  function new(string name = "counter_item");
    super.new(name);
  endfunction
endclass

// Virtual interface definition (reference)
// interface counter_if;
//   logic clk;
//   logic rst_n;
//   logic enable;
//   logic [7:0] count;
// endinterface

// Add 'counter_driver' class here

// Add 'counter_monitor' class here

// Add 'counter_sequencer' class here

// Add 'counter_agent' class here

// Add 'counter_env' class here

// Add 'counter_test' class here
