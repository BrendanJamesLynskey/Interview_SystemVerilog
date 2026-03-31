# Sequences and Drivers in UVM

## Overview

The sequence-sequencer-driver triad is the heart of UVM stimulus generation. Sequences generate
abstract transaction objects (sequence items); the sequencer arbitrates between competing sequences
and provides items to the driver; the driver translates items into cycle-accurate signal toggling
on the virtual interface. Understanding this handshake, virtual sequences for multi-agent
coordination, and sequencer arbitration is fundamental for every UVM interview.

---

## Fundamentals

### Q1. What is the sequence-sequencer-driver handshake? Walk through it step by step.

**Question:** Describe the complete flow of a sequence item from creation in the sequence body to
the moment the driver signals completion. Include every API call.

**Answer:**

```
Sequence                  Sequencer                  Driver
   |                          |                          |
   |-- start_item(req) -----> |                          |
   |                          |-- (arbitrate) ---------->|
   |                          |                          |
   |<- (unblocked) ---------- |                          |
   |                          |                          |
   | (randomise req here)     |                          |
   |                          |                          |
   |-- finish_item(req) ----> | -- get_next_item(req) -> |
   |                          |                          | (drive DUT)
   |                          |                          |
   |                          | <-- item_done() -------- |
   |<- (unblocked) ---------- |                          |
   |                          |                          |
```

**Detailed API flow:**

```systemverilog
// ---- SEQUENCE SIDE ----
class my_sequence extends uvm_sequence #(my_item);
    `uvm_object_utils(my_sequence)

    task body();
        my_item req;

        repeat (5) begin
            req = my_item::type_id::create("req");  // Create item via factory

            // Step 1: start_item() -- requests a slot from the sequencer.
            //   Blocks until the sequencer grants access (arbitration).
            //   After unblocking, the sequence can randomise req.
            start_item(req);

            // Step 2: randomise between start_item and finish_item
            //   This is the CORRECT place to randomise -- after arbitration
            //   but before sending to driver.
            if (!req.randomize() with { addr[1:0] == 2'b00; })
                `uvm_fatal("RAND", "Randomisation failed")

            // Step 3: finish_item() -- sends req to the driver.
            //   Blocks until driver calls item_done().
            //   Once unblocked, the driver has consumed req.
            finish_item(req);

            // Step 4 (optional): retrieve response
            // get_response(rsp);  // If driver sends back a response item
        end
    endtask
endclass

// ---- DRIVER SIDE ----
class my_driver extends uvm_driver #(my_item);
    `uvm_component_utils(my_driver)

    virtual my_bus_if vif;

    task run_phase(uvm_phase phase);
        // Initialise interface to idle state
        vif.valid <= 1'b0;
        @(posedge vif.clk);

        forever begin
            // Step A: get_next_item() -- blocks until sequence calls finish_item().
            //   Returns the next item from the sequencer.
            seq_item_port.get_next_item(req);

            // Step B: drive the DUT interface
            drive_transaction(req);

            // Step C: item_done() -- signals completion back to sequencer,
            //   which unblocks the sequence's finish_item() call.
            //   Optionally put a response: item_done(rsp)
            seq_item_port.item_done();
        end
    endtask

    task drive_transaction(my_item item);
        @(posedge vif.clk);
        vif.valid <= 1'b1;
        vif.addr  <= item.addr;
        vif.data  <= item.data;
        vif.write <= item.write;
        // Wait for acknowledgement
        while (!vif.ready) @(posedge vif.clk);
        vif.valid <= 1'b0;
        @(posedge vif.clk);
    endtask
endclass
```

---

### Q2. What is the difference between `uvm_do`, `uvm_do_with`, and `start_item/finish_item`?

**Question:** Compare the macro-based and explicit API approaches to generating sequence items.

**Answer:**

```systemverilog
// --- Explicit API (preferred for clarity and control) ---
task body_explicit();
    my_item req;
    req = my_item::type_id::create("req");  // Create item
    start_item(req);                         // Request slot
    assert (req.randomize() with { addr < 32'h1000; });  // Randomise
    finish_item(req);                        // Send to driver
endtask

// --- `uvm_do macro (equivalent shorthand) ---
// Equivalent to: create + start_item + randomize + finish_item
task body_do();
    my_item req;
    `uvm_do(req)  // Creates, starts, randomises (no constraints), sends
endtask

// --- `uvm_do_with (with inline constraints) ---
task body_do_with();
    my_item req;
    `uvm_do_with(req, { addr < 32'h1000; write == 1'b1; })
endtask

// --- `uvm_create + `uvm_send (split for explicit randomisation) ---
task body_create_send();
    my_item req;
    `uvm_create(req)                   // Create item, start_item
    assert (req.randomize() with { addr inside {[0:255]}; });
    `uvm_send(req)                     // finish_item
endtask
```

**Recommendation:** Prefer the explicit `start_item/finish_item` API for production code.
The `uvm_do*` macros are convenient but can obscure the sequencer handshake, making debugging
harder. The explicit API also makes it obvious where randomisation occurs (between `start_item`
and `finish_item`).

---

### Q3. How does the sequencer arbitrate between multiple sequences?

**Question:** Describe sequencer arbitration modes. What happens when two sequences call
`start_item` simultaneously?

**Answer:**

The sequencer manages a queue of pending sequence items. When multiple sequences are active
simultaneously (e.g., running on the same sequencer via a virtual sequence), the sequencer must
decide which item to grant to the driver next.

```systemverilog
// Arbitration modes (set via set_arbitration()):
// SEQ_ARB_FIFO     -- First-In-First-Out (default): sequences granted in request order
// SEQ_ARB_WEIGHTED -- Weighted random based on seq.get_priority()
// SEQ_ARB_RANDOM   -- Uniformly random among waiting sequences
// SEQ_ARB_STRICT_FIFO  -- Strict priority + FIFO within same priority
// SEQ_ARB_STRICT_RANDOM -- Strict priority + random within same priority
// SEQ_ARB_USER     -- User-defined arbitration function

class my_sequencer extends uvm_sequencer #(my_item);
    `uvm_component_utils(my_sequencer)

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        set_arbitration(SEQ_ARB_WEIGHTED);  // Use weighted random
    endfunction
endclass

// Running multiple sequences on the same sequencer:
class parallel_test extends uvm_test;
    task run_phase(uvm_phase phase);
        my_sequence   seq_a, seq_b;
        phase.raise_objection(this);

        seq_a = my_sequence::type_id::create("seq_a");
        seq_b = my_sequence::type_id::create("seq_b");
        seq_a.set_priority(200);  // Higher priority than seq_b (default=100)

        fork
            seq_a.start(env.agent.sequencer);  // Both start simultaneously
            seq_b.start(env.agent.sequencer);
        join

        phase.drop_objection(this);
    endtask
endclass
```

**How arbitration works:**
1. Sequence A calls `start_item(item_a)` -- adds item_a to the sequencer's pending queue.
2. Sequence B calls `start_item(item_b)` at the same time.
3. The sequencer applies its arbitration policy:
   - FIFO: item_a is granted first (it arrived first).
   - WEIGHTED: seq_a has priority 200, seq_b has 100 -- seq_a is granted with 2x probability.
4. The granted sequence's `start_item` unblocks; the sequence randomises its item.
5. The sequence calls `finish_item`; the item is sent to the driver.

---

### Q4. What is a `virtual sequence` and when is it used?

**Question:** Explain the virtual sequence pattern. Show how a virtual sequence coordinates
stimulus across multiple agents.

**Answer:**

A virtual sequence runs on a virtual sequencer (a sequencer with handles to other sequencers).
It coordinates stimulus generation across multiple agents by starting sub-sequences on each
agent's real sequencer. This is essential for multi-agent scenarios where operations must be
synchronized.

```systemverilog
// Virtual sequencer: holds handles to real sequencers
class chip_virtual_sequencer extends uvm_sequencer;
    `uvm_component_utils(chip_virtual_sequencer)

    // Handles to real protocol sequencers
    axi_sequencer  axi_seqr;
    apb_sequencer  apb_seqr;
    uart_sequencer uart_seqr;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction
endclass

// Virtual sequence: coordinates all protocols
class chip_init_sequence extends uvm_sequence;
    `uvm_object_utils(chip_init_sequence)
    `uvm_declare_p_sequencer(chip_virtual_sequencer)

    function new(string name = "chip_init_sequence");
        super.new(name);
    endfunction

    task body();
        // Sub-sequences for each protocol
        axi_reset_sequence  axi_rst;
        apb_config_sequence apb_cfg;
        uart_test_sequence  uart_test;

        // Phase 1: Reset all interfaces simultaneously
        axi_rst = axi_reset_sequence::type_id::create("axi_rst");
        fork
            axi_rst.start(p_sequencer.axi_seqr);    // Reset AXI
            apb_cfg.start(p_sequencer.apb_seqr);    // Reset APB
        join
        `uvm_info("VSEQ", "Reset phase complete", UVM_LOW)

        // Phase 2: Configure via APB first, then verify via AXI
        apb_cfg = apb_config_sequence::type_id::create("apb_cfg");
        apb_cfg.start(p_sequencer.apb_seqr);  // Serial: APB config completes first
        `uvm_info("VSEQ", "APB configuration complete", UVM_LOW)

        // Phase 3: Run AXI and UART simultaneously
        uart_test = uart_test_sequence::type_id::create("uart_test");
        fork
            begin
                axi_rw_sequence rw = axi_rw_sequence::type_id::create("axi_rw");
                rw.start(p_sequencer.axi_seqr);
            end
            uart_test.start(p_sequencer.uart_seqr);
        join

        `uvm_info("VSEQ", "Chip init sequence complete", UVM_LOW)
    endtask

endclass

// In the environment: connect virtual sequencer handles
class chip_env extends uvm_env;
    chip_virtual_sequencer vseqr;
    axi_agent  axi_agt;
    apb_agent  apb_agt;
    uart_agent uart_agt;

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        vseqr    = chip_virtual_sequencer::type_id::create("vseqr",    this);
        axi_agt  = axi_agent::type_id::create("axi_agt",               this);
        apb_agt  = apb_agent::type_id::create("apb_agt",               this);
        uart_agt = uart_agent::type_id::create("uart_agt",             this);
    endfunction

    function void connect_phase(uvm_phase phase);
        // Wire the virtual sequencer's handles to the real sequencers
        vseqr.axi_seqr  = axi_agt.sequencer;
        vseqr.apb_seqr  = apb_agt.sequencer;
        vseqr.uart_seqr = uart_agt.sequencer;
    endfunction

endclass

// In the test: start the virtual sequence on the virtual sequencer
class chip_test extends uvm_test;
    chip_env env;

    task run_phase(uvm_phase phase);
        chip_init_sequence vseq;
        phase.raise_objection(this);
        vseq = chip_init_sequence::type_id::create("vseq");
        vseq.start(env.vseqr);  // Start on virtual sequencer
        phase.drop_objection(this);
    endtask
endclass
```

---

## Intermediate

### Q5. What is the sequence library and how do you build a reusable sequence hierarchy?

**Question:** Explain `uvm_sequence_library`. Show how to build a hierarchy of base and derived
sequences for a specific protocol.

**Answer:**

```systemverilog
// Base sequence: common functionality for all APB sequences
class apb_base_sequence extends uvm_sequence #(apb_item);
    `uvm_object_utils(apb_base_sequence)
    `uvm_declare_p_sequencer(apb_sequencer)

    // Configuration
    int unsigned num_xfers = 10;

    function new(string name = "apb_base_sequence");
        super.new(name);
    endfunction

    // Helper task: write a single APB register
    task write_reg(logic [11:0] addr, logic [31:0] data);
        apb_item req;
        `uvm_do_with(req, {
            req.addr  == addr;
            req.data  == data;
            req.write == 1'b1;
        })
    endtask

    // Helper task: read a single APB register
    task read_reg(logic [11:0] addr, output logic [31:0] data);
        apb_item req;
        `uvm_do_with(req, { req.addr == addr; req.write == 1'b0; })
        data = req.data;  // Response available after finish_item returns
    endtask

endclass

// Derived sequence 1: register initialisation
class apb_init_sequence extends apb_base_sequence;
    `uvm_object_utils(apb_init_sequence)

    function new(string name = "apb_init_sequence");
        super.new(name);
    endfunction

    task body();
        write_reg(12'h000, 32'hDEAD_BEEF);  // CTRL register
        write_reg(12'h004, 32'h0000_0001);  // ENABLE bit
        write_reg(12'h008, 32'h0000_00FF);  // Interrupt mask
        `uvm_info("APB_INIT", "Registers initialised", UVM_LOW)
    endtask
endclass

// Derived sequence 2: random read-write stress
class apb_stress_sequence extends apb_base_sequence;
    `uvm_object_utils(apb_stress_sequence)

    function new(string name = "apb_stress_sequence");
        super.new(name);
        num_xfers = 100;  // Override default
    endfunction

    task body();
        repeat (num_xfers) begin
            apb_item req;
            `uvm_do_with(req, {
                req.addr inside {[12'h000:12'hFFF]};
                req.addr[1:0] == 2'b00;   // Word-aligned
                req.write dist { 1'b1 :/ 60, 1'b0 :/ 40 };
            })
        end
    endtask
endclass

// Sequence library: randomly selects from registered sequences
class apb_sequence_lib extends uvm_sequence_library #(apb_item);
    `uvm_object_utils(apb_sequence_lib)
    `uvm_sequence_library_utils(apb_sequence_lib)

    function new(string name = "apb_sequence_lib");
        super.new(name);
        init_sequence_library();
    endfunction

    // Register all sequences that should be randomly selected
    function void init_sequence_library();
        add_typewide_sequence(apb_init_sequence::get_type());
        add_typewide_sequence(apb_stress_sequence::get_type());
    endfunction
endclass
```

---

### Q6. How do you send response items back from driver to sequence?

**Question:** Show the complete flow for a bidirectional driver that returns response data to
the sequence (e.g., the read data from a memory read operation).

**Answer:**

```systemverilog
class mem_item extends uvm_sequence_item;
    `uvm_object_utils(mem_item)

    rand logic [31:0] addr;
    rand logic [31:0] wdata;
    rand logic        write;
    logic [31:0]      rdata;   // Filled by driver (response)
    logic             error;   // Response status

    function new(string name = "mem_item");
        super.new(name);
    endfunction
endclass

class mem_driver extends uvm_driver #(mem_item);
    `uvm_component_utils(mem_driver)

    virtual mem_if vif;

    task run_phase(uvm_phase phase);
        mem_item req, rsp;
        forever begin
            seq_item_port.get_next_item(req);

            // Drive transaction
            drive(req);

            // Create and populate response
            rsp = mem_item::type_id::create("rsp");
            rsp.set_id_info(req);       // MUST: copy id from req so sequence knows which req
            rsp.addr  = req.addr;
            rsp.rdata = vif.rdata;      // Read data from DUT
            rsp.error = vif.error;

            // Send response back AND signal item done
            seq_item_port.item_done(rsp);
            // OR: separate calls:
            // seq_item_port.put_response(rsp);
            // seq_item_port.item_done();
        end
    endtask

    task drive(mem_item item);
        @(posedge vif.clk);
        vif.addr  <= item.addr;
        vif.wdata <= item.wdata;
        vif.we    <= item.write;
        vif.req   <= 1'b1;
        while (!vif.ack) @(posedge vif.clk);
        vif.req   <= 1'b0;
        @(posedge vif.clk);
    endtask
endclass

class mem_read_sequence extends uvm_sequence #(mem_item);
    `uvm_object_utils(mem_read_sequence)

    logic [31:0] last_read_data;

    task body();
        mem_item req;

        req = mem_item::type_id::create("req");
        start_item(req);
        assert (req.randomize() with { write == 1'b0; });  // Read
        finish_item(req);

        // get_response() waits for the driver to return the response
        get_response(req);
        last_read_data = req.rdata;

        `uvm_info("MEM_SEQ", $sformatf("Read addr=%08h data=%08h err=%b",
                  req.addr, req.rdata, req.error), UVM_LOW)
    endtask
endclass
```

**Important:** `set_id_info(req)` on the response is mandatory. The sequencer uses the sequence
ID embedded in the item to route the response back to the correct sequence's `get_response()` call.
Forgetting this causes the response to be lost or routed to the wrong sequence.

---

### Q7. What is `p_sequencer` and `m_sequencer`? When do you use each?

**Question:** Explain the two sequencer handle types in a UVM sequence. When must you use
`uvm_declare_p_sequencer`?

**Answer:**

Every sequence automatically has `m_sequencer` -- a base-class `uvm_sequencer_base` handle that
is set when the sequence is started on a sequencer. It provides the generic sequencer interface.

`p_sequencer` is a typed handle (the actual class of the sequencer) that is only available after
using the `uvm_declare_p_sequencer` macro. It gives access to sequencer-specific members (e.g.,
configuration objects, virtual interface handles stored on the sequencer).

```systemverilog
class my_sequencer extends uvm_sequencer #(my_item);
    `uvm_component_utils(my_sequencer)

    // Custom field on the sequencer -- accessible via p_sequencer
    my_config cfg;
    virtual my_if vif;  // Sometimes stored here for access from sequences

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction
endclass

// Sequence that needs access to sequencer-specific fields
class my_advanced_sequence extends uvm_sequence #(my_item);
    `uvm_object_utils(my_advanced_sequence)

    // Declare the typed sequencer handle 'p_sequencer'
    `uvm_declare_p_sequencer(my_sequencer)

    task body();
        my_item req;
        logic [31:0] base_addr;

        // Access sequencer-specific field via p_sequencer
        base_addr = p_sequencer.cfg.base_address;

        `uvm_do_with(req, {
            req.addr inside {[base_addr : base_addr + 32'hFF]};
        })
    endtask
endclass

// m_sequencer (always available, no macro needed):
class generic_sequence extends uvm_sequence #(my_item);
    task body();
        // m_sequencer is the base class handle -- always available
        // Can only access uvm_sequencer_base methods (start, set_priority, etc.)
        `uvm_info("SEQ", $sformatf("Running on sequencer: %s",
                  m_sequencer.get_full_name()), UVM_LOW)

        // Cannot access my_sequencer::cfg via m_sequencer (wrong type)
        // Need p_sequencer for that
    endtask
endclass
```

**Rule:** Use `m_sequencer` for generic sequences that work with any sequencer. Use
`p_sequencer` (via `uvm_declare_p_sequencer`) when the sequence needs to access
sequencer-specific members. `p_sequencer` is cast from `m_sequencer` at runtime and will
cause a fatal error if the actual sequencer type doesn't match.

---

## Advanced

### Q8. How do you use sequences in a layered architecture to generate protocol-level stimulus from abstract commands?

**Question:** Show a two-layer sequence architecture where an abstract "command" sequence is
translated into protocol-level APB transactions.

**Answer:**

```systemverilog
// Layer 1: Abstract command (user-facing)
class reg_write_cmd;
    logic [11:0] reg_addr;
    logic [31:0] reg_data;
endclass

// Layer 1 sequence: user writes register commands
class reg_access_sequence extends uvm_sequence #(apb_item);
    `uvm_object_utils(reg_access_sequence)

    reg_write_cmd commands[$];  // Queue of abstract commands

    function new(string name = "reg_access_sequence");
        super.new(name);
    endfunction

    task body();
        foreach (commands[i]) begin
            // Translate abstract command into protocol items
            apb_item req;
            `uvm_do_with(req, {
                req.addr  == 32'(commands[i].reg_addr);
                req.data  == commands[i].reg_data;
                req.write == 1'b1;
                req.prot  == 3'b000;  // Unprivileged, secure, data
            })
        end
    endtask
endclass

// Layer 2: Protocol-level sequence (e.g., handles wait states, PREADY)
class apb_reliable_sequence extends uvm_sequence #(apb_item);
    `uvm_object_utils(apb_reliable_sequence)

    // Maximum retries on error response
    int max_retries = 3;

    function new(string name = "apb_reliable_sequence");
        super.new(name);
    endfunction

    // Override to add retry logic at the protocol level
    task body();
        // This sequence itself generates items -- or calls start on sub-sequences
    endtask

    // Helper: write with retry
    task reliable_write(logic [31:0] addr, logic [31:0] data);
        apb_item req;
        int retries = 0;
        bit success = 0;

        while (!success && retries < max_retries) begin
            `uvm_do_with(req, {
                req.addr  == addr;
                req.data  == data;
                req.write == 1'b1;
            })
            // Check response (driver fills req.pslverr)
            if (!req.pslverr) begin
                success = 1;
            end else begin
                retries++;
                `uvm_warning("APB", $sformatf("Retry %0d for addr %08h", retries, addr))
            end
        end

        if (!success)
            `uvm_error("APB", $sformatf("Write failed after %0d retries: addr=%08h",
                       max_retries, addr))
    endtask

endclass
```

---

### Q9. What is the `starting_phase` sequence field and how is it used with objections?

**Question:** Explain when a sequence should manage phase objections itself versus leaving it to
the test.

**Answer:**

The `starting_phase` field of a sequence is automatically set to the `run_phase` phase object
when the sequence is started with a phase argument. This allows the sequence to raise and drop
objections without needing a direct reference to the test's phase.

```systemverilog
// Method 1: Test manages objections (most common)
class simple_test extends uvm_test;
    task run_phase(uvm_phase phase);
        my_sequence seq = my_sequence::type_id::create("seq");
        phase.raise_objection(this, "Running sequence");
        seq.start(env.agent.sequencer);
        phase.drop_objection(this, "Sequence done");
    endtask
endclass

// Method 2: Sequence manages its own objections
// Use when a sequence library needs to control its own lifetime
class self_timed_sequence extends uvm_sequence #(my_item);
    `uvm_object_utils(self_timed_sequence)

    task pre_body();
        // Automatically called before body()
        // starting_phase is set when started with set_starting_phase()
        if (starting_phase != null)
            starting_phase.raise_objection(this, "Self-timed sequence start");
    endtask

    task post_body();
        // Automatically called after body() completes
        if (starting_phase != null)
            starting_phase.drop_objection(this, "Self-timed sequence done");
    endtask

    task body();
        // ... generate items ...
    endtask
endclass

// Starting with phase:
class sequence_test extends uvm_test;
    task run_phase(uvm_phase phase);
        self_timed_sequence seq = self_timed_sequence::type_id::create("seq");
        seq.starting_phase = phase;  // Set so sequence can raise/drop objection
        seq.start(env.agent.sequencer);
        // No explicit raise/drop needed -- sequence handles it
    endtask
endclass
```

**Best practice:** For simple tests, let the test manage objections. Use `starting_phase` when
building reusable sequence libraries where each sequence should control its own simulation time
independently.

---

### Q10. How do you debug a hanging simulation caused by a sequence-driver deadlock?

**Question:** Describe the symptoms of a sequence-driver deadlock and the steps to diagnose and
fix it.

**Answer:**

**Symptoms:**
- Simulation runs indefinitely with no activity.
- UVM timeout fires: `UVM_ERROR: uvm_phase run_phase -- phase timeout`.
- The last `uvm_info` messages show items were created but no further progress.
- Waveform shows the driver stuck waiting for a signal that never arrives.

**Common causes:**

| Cause | Symptom |
|-------|---------|
| Driver never calls `item_done()` | Sequence's `finish_item()` blocks forever |
| Driver waiting for DUT signal that never arrives | Driver task hangs in `while (!vif.ack)` |
| Sequencer grant never given (arbitration bug) | Sequence's `start_item()` blocks forever |
| Response expected but never sent | Sequence's `get_response()` blocks forever |
| Missing `raise_objection` | Simulation ends too early (opposite problem) |

**Debugging steps:**

```systemverilog
// Step 1: Add UVM_HIGH verbosity to see driver handshake
// In simulation: +UVM_VERBOSITY=UVM_HIGH or set_report_verbosity_level_hier(UVM_HIGH)

// Step 2: Add trace points in sequence and driver
class debug_driver extends my_driver;
    task run_phase(uvm_phase phase);
        forever begin
            `uvm_info("DRV", "Waiting for get_next_item", UVM_HIGH)
            seq_item_port.get_next_item(req);
            `uvm_info("DRV", $sformatf("Got item: addr=%08h", req.addr), UVM_HIGH)
            drive(req);
            `uvm_info("DRV", "Calling item_done", UVM_HIGH)
            seq_item_port.item_done();
            `uvm_info("DRV", "item_done returned", UVM_HIGH)
        end
    endtask
endclass

// Step 3: Check the virtual interface for X/Z that prevents protocol completion
// In waveform: look for vif.ack or vif.ready -- is it ever asserted?

// Step 4: Set a UVM timeout to get a stack trace at deadlock point
// In end_of_elaboration_phase:
// uvm_top.set_timeout(10ms, 1);  // Fatal after 10ms

// Step 5: Check for missing item_done():
task drive(my_item item);
    // BAD: forgot to check success before returning
    if (!some_condition) return;  // Returns without item_done being called!
    // FIX: item_done must ALWAYS be called, even on error paths
endtask
```

---

## Quick Reference: Common Mistakes

| Mistake | Consequence | Fix |
|---------|-------------|-----|
| Calling `item_done()` before `get_next_item()` returns | Undefined behaviour; may cause crash | Always pair `get_next_item` with `item_done` |
| Randomising the item before `start_item()` | Item randomised without arbitration context | Randomise BETWEEN `start_item` and `finish_item` |
| Not calling `set_id_info(req)` on response | Response lost; `get_response()` blocks forever | Call `rsp.set_id_info(req)` before `item_done(rsp)` |
| Using `p_sequencer` without `uvm_declare_p_sequencer` | Compile error or null handle | Add macro before using `p_sequencer` |
| Starting a sequence on the wrong sequencer type | Factory type mismatch; possible fatal | Verify sequencer type matches sequence type parameter |
| Forgetting to wire virtual sequencer handles | `p_sequencer.sub_seqr` is null; null dereference | Wire in `connect_phase` of the environment |
| Missing `phase.raise_objection` | Simulation ends before sequences complete | Raise objection in `run_phase` before starting sequences |
