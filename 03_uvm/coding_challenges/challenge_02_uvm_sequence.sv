// Challenge 2: UVM Sequences and Stimulus Generation
//
// Objective:
// Create a hierarchy of sequences demonstrating stimulus generation patterns.
// This covers sequence creation, randomisation, item generation, and
// layered stimulus design.
//
// Scenario:
// Create sequences for a UART transmitter with:
//   - Data width: 8 bits
//   - Baud rates: 9600, 19200, 115200 (configurable)
//   - Parity: None, Even, Odd (configurable)
//
// Requirements:
// 1. Define transaction class 'uart_item':
//    - Fields: data (8-bit), baud_rate (16-bit), parity_type (enum)
//    - Constraints: Valid baud rates, valid parity types
//
// 2. Create base sequence 'uart_base_sequence':
//    - Derived from uvm_sequence#(uart_item)
//    - Registered with factory
//    - Provides common functionality
//
// 3. Create 'uart_simple_sequence':
//    - Generates 10 random UART items
//    - No specific constraints
//
// 4. Create 'uart_baud_sequence':
//    - Parameterised: fixed baud rate
//    - Generates items with specific baud rate
//    - Tests baud rate switching
//
// 5. Create 'uart_stress_sequence':
//    - Back-to-back transmissions
//    - High data randomisation
//    - Repeated over 100 items
//
// 6. Create 'uart_scenario_sequence':
//    - Layered sequence combining others
//    - Executes simple sequence, then stress sequence
//    - Demonstrates nested sequence execution
//
// Sequence Features to Implement:
// - `uvm_create_on() and finish_item()
// - Constraints and randomisation
// - Objection handling (phase.raise_objection())
// - Conditional execution and loops

class uart_item extends uvm_sequence_item;
  typedef enum {NONE, EVEN, ODD} parity_t;

  rand bit [7:0] data;
  rand bit [15:0] baud_rate;
  rand parity_t parity;

  constraint baud_valid {
    baud_rate inside {9600, 19200, 115200};
  }

  `uvm_object_utils(uart_item)

  function new(string name = "uart_item");
    super.new(name);
  endfunction
endclass

// Add uart_base_sequence here

// Add uart_simple_sequence here

// Add uart_baud_sequence here (with parameterisation for baud_rate)

// Add uart_stress_sequence here

// Add uart_scenario_sequence here
