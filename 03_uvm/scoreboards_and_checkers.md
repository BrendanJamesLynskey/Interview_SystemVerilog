# Scoreboards and Checkers in UVM

## Overview

The scoreboard is the functional correctness engine of a UVM testbench. It receives transactions
from monitors, compares actual DUT behaviour against expected values (from a reference model or
predicted from stimulus), and reports mismatches. Understanding TLM connection patterns,
in-order vs. out-of-order checking, reference model integration, and `check_phase` behaviour
is essential for senior verification roles.

---

## Fundamentals

### Q1. What is the architecture of a UVM scoreboard and how does data flow into it?

**Question:** Describe the role of the scoreboard in the testbench, how it connects to monitors,
and what its internal structure looks like.

**Answer:**

A scoreboard is a `uvm_scoreboard` component (which extends `uvm_component`). It subscribes to
one or more `uvm_analysis_port` outputs from monitors using `uvm_analysis_imp` imports. Each time
a monitor observes a transaction, it calls `ap.write(txn)`, which triggers the scoreboard's
`write()` function.

```systemverilog
// Transaction type
class mem_txn extends uvm_sequence_item;
    `uvm_object_utils(mem_txn)
    logic [31:0] addr;
    logic [31:0] data;
    logic        write;
    function new(string n="mem_txn"); super.new(n); endfunction
endclass

// Scoreboard with a single analysis import
class mem_scoreboard extends uvm_scoreboard;
    `uvm_component_utils(mem_scoreboard)

    // The analysis import: monitors connect their ap to this export
    uvm_analysis_imp #(mem_txn, mem_scoreboard) analysis_export;

    // Internal state: a memory model (address -> expected data)
    logic [31:0] shadow_mem [logic [31:0]];

    int writes_seen  = 0;
    int reads_seen   = 0;
    int mismatches   = 0;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        analysis_export = new("analysis_export", this);
    endfunction

    // Called by the analysis port whenever a monitor observes a transaction
    function void write(mem_txn txn);
        if (txn.write) begin
            // Write: update the shadow model
            shadow_mem[txn.addr] = txn.data;
            writes_seen++;
            `uvm_info("SB", $sformatf("Write: addr=%08h data=%08h", txn.addr, txn.data), UVM_HIGH)
        end else begin
            // Read: check against shadow model
            reads_seen++;
            if (!shadow_mem.exists(txn.addr)) begin
                `uvm_warning("SB", $sformatf("Read from uninitialised addr %08h", txn.addr))
            end else if (txn.data !== shadow_mem[txn.addr]) begin
                `uvm_error("SB", $sformatf(
                    "READ MISMATCH at addr=%08h: expected=%08h actual=%08h",
                    txn.addr, shadow_mem[txn.addr], txn.data))
                mismatches++;
            end
        end
    endfunction

    function void report_phase(uvm_phase phase);
        super.report_phase(phase);
        `uvm_info("SB", $sformatf(
            "Scoreboard: %0d writes, %0d reads, %0d mismatches",
            writes_seen, reads_seen, mismatches), UVM_LOW)
        if (mismatches == 0)
            `uvm_info("SB", "*** SCOREBOARD PASS ***", UVM_LOW)
        else
            `uvm_error("SB", $sformatf("*** SCOREBOARD FAIL: %0d errors ***", mismatches))
    endfunction

endclass
```

---

### Q2. How do you connect a scoreboard to two monitors (e.g., a write monitor and a read monitor)?

**Question:** When a scoreboard needs to receive transactions from two independent monitors, how
do you define two separate analysis imports?

**Answer:**

When a component needs two analysis imports of the *same* type, you must use the
`uvm_analysis_imp_decl` macro to create distinct implementation classes.

```systemverilog
// Declare two differently-named analysis import implementations
`uvm_analysis_imp_decl(_write_mon)   // Creates uvm_analysis_imp_write_mon
`uvm_analysis_imp_decl(_read_mon)    // Creates uvm_analysis_imp_read_mon

class split_scoreboard extends uvm_scoreboard;
    `uvm_component_utils(split_scoreboard)

    // Two separate analysis imports
    uvm_analysis_imp_write_mon #(mem_txn, split_scoreboard) write_mon_export;
    uvm_analysis_imp_read_mon  #(mem_txn, split_scoreboard) read_mon_export;

    logic [31:0] shadow [logic [31:0]];
    int errors = 0;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        write_mon_export = new("write_mon_export", this);
        read_mon_export  = new("read_mon_export",  this);
    endfunction

    // Distinct write() functions -- one per import
    // (names are write + suffix from uvm_analysis_imp_decl)
    function void write_write_mon(mem_txn txn);
        shadow[txn.addr] = txn.data;
        `uvm_info("SB", $sformatf("Write observed: %08h -> %08h", txn.addr, txn.data), UVM_HIGH)
    endfunction

    function void write_read_mon(mem_txn txn);
        if (shadow.exists(txn.addr)) begin
            if (txn.data !== shadow[txn.addr]) begin
                `uvm_error("SB", $sformatf("Read mismatch addr=%08h exp=%08h got=%08h",
                           txn.addr, shadow[txn.addr], txn.data))
                errors++;
            end
        end
    endfunction

endclass

// In the environment:
class mem_env extends uvm_env;
    write_agent  wr_agt;
    read_agent   rd_agt;
    split_scoreboard sb;

    function void connect_phase(uvm_phase phase);
        wr_agt.monitor.ap.connect(sb.write_mon_export);
        rd_agt.monitor.ap.connect(sb.read_mon_export);
    endfunction
endclass
```

---

### Q3. What is an `uvm_tlm_analysis_fifo` and when should you use it?

**Question:** Describe `uvm_tlm_analysis_fifo`. In what scenario is it better than a direct
`uvm_analysis_imp`?

**Answer:**

`uvm_tlm_analysis_fifo` is a buffer that sits between a monitor's analysis port and a scoreboard.
It implements the analysis export, stores received transactions in a FIFO, and allows the
scoreboard (or any consumer) to read them at a later time using blocking `get()`.

This is useful when the scoreboard needs to process transactions in a different thread or at a
different rate than the monitor produces them -- for example, in an out-of-order checker where
the scoreboard must wait for a response before it can compare.

```systemverilog
class pipeline_scoreboard extends uvm_scoreboard;
    `uvm_component_utils(pipeline_scoreboard)

    // Analysis FIFOs: buffer transactions between monitor and checker
    uvm_tlm_analysis_fifo #(mem_txn) wr_fifo;  // Incoming write transactions
    uvm_tlm_analysis_fifo #(mem_txn) rd_fifo;  // Incoming read transactions

    logic [31:0] shadow [logic [31:0]];

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        // TLM FIFOs must be constructed with parent = this
        wr_fifo = new("wr_fifo", this);
        rd_fifo = new("rd_fifo", this);
    endfunction

    // In connect_phase, connect monitor ap -> FIFO's analysis_export
    // monitor.ap.connect(wr_fifo.analysis_export);

    // The checking logic runs as a task (can block waiting for items)
    task run_phase(uvm_phase phase);
        mem_txn wr_txn, rd_txn;
        fork
            // Thread 1: process all writes
            forever begin
                wr_fifo.get(wr_txn);   // Blocks until a write arrives
                shadow[wr_txn.addr] = wr_txn.data;
            end

            // Thread 2: process all reads and check
            forever begin
                rd_fifo.get(rd_txn);   // Blocks until a read arrives
                if (shadow.exists(rd_txn.addr)) begin
                    if (rd_txn.data !== shadow[rd_txn.addr])
                        `uvm_error("SB", $sformatf("Mismatch: addr=%08h", rd_txn.addr))
                end
            end
        join
    endtask

endclass
```

**When to use TLM FIFO vs. direct analysis_imp:**
- **Direct analysis_imp:** Scoreboard processes each transaction synchronously in `write()`.
  Simpler; works for in-order checking.
- **TLM FIFO:** Decouples production (monitor) from consumption (scoreboard). Necessary when
  checking requires waiting (e.g., out-of-order completion, correlating req/rsp pairs).

---

### Q4. What are in-order vs. out-of-order scoreboards? Implement both.

**Question:** Implement an in-order scoreboard and explain how you would extend it to handle
out-of-order completions.

**Answer:**

```systemverilog
// IN-ORDER SCOREBOARD: transactions must arrive in FIFO order
// Use for: simple pipelines, APB, synchronous memories
class inorder_scoreboard extends uvm_scoreboard;
    `uvm_component_utils(inorder_scoreboard)
    `uvm_analysis_imp_decl(_exp)
    `uvm_analysis_imp_decl(_act)

    uvm_analysis_imp_exp #(mem_txn, inorder_scoreboard) exp_export;
    uvm_analysis_imp_act #(mem_txn, inorder_scoreboard) act_export;

    mem_txn expected_q[$];
    mem_txn actual_q[$];
    int errors = 0, checks = 0;

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        exp_export = new("exp_export", this);
        act_export = new("act_export", this);
    endfunction

    // Called when stimulus generates an expected transaction (from predictor)
    function void write_exp(mem_txn txn);
        expected_q.push_back(txn);
        try_compare();
    endfunction

    // Called when monitor observes an actual DUT transaction
    function void write_act(mem_txn txn);
        actual_q.push_back(txn);
        try_compare();
    endfunction

    local function void try_compare();
        while (expected_q.size() > 0 && actual_q.size() > 0) begin
            mem_txn exp = expected_q.pop_front();
            mem_txn act = actual_q.pop_front();
            checks++;
            if (exp.addr !== act.addr || exp.data !== act.data) begin
                `uvm_error("SB", $sformatf(
                    "In-order mismatch #%0d:\n  exp: addr=%08h data=%08h\n  act: addr=%08h data=%08h",
                    checks, exp.addr, exp.data, act.addr, act.data))
                errors++;
            end
        end
    endfunction

    function void check_phase(uvm_phase phase);
        super.check_phase(phase);
        if (expected_q.size() != 0)
            `uvm_error("SB", $sformatf("%0d expected transactions never received",
                       expected_q.size()))
        if (actual_q.size() != 0)
            `uvm_error("SB", $sformatf("%0d unexpected transactions received",
                       actual_q.size()))
    endfunction

endclass

// OUT-OF-ORDER SCOREBOARD: transactions may complete in any order
// Use for: AXI with out-of-order IDs, cache controllers, NOC routers
class ooo_scoreboard extends uvm_scoreboard;
    `uvm_component_utils(ooo_scoreboard)
    `uvm_analysis_imp_decl(_exp_ooo)
    `uvm_analysis_imp_decl(_act_ooo)

    uvm_analysis_imp_exp_ooo #(mem_txn, ooo_scoreboard) exp_export;
    uvm_analysis_imp_act_ooo #(mem_txn, ooo_scoreboard) act_export;

    // Key: transaction ID; Value: queue of expected items with that ID
    mem_txn expected_by_id [int][$];
    int errors = 0, checks = 0;

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        exp_export = new("exp_export", this);
        act_export = new("act_export", this);
    endfunction

    function void write_exp_ooo(mem_txn txn);
        expected_by_id[txn.txn_id].push_back(txn);
    endfunction

    function void write_act_ooo(mem_txn txn);
        if (!expected_by_id.exists(txn.txn_id) || expected_by_id[txn.txn_id].size() == 0) begin
            `uvm_error("SB", $sformatf("Unexpected transaction: ID=%0d addr=%08h",
                       txn.txn_id, txn.addr))
            errors++;
        end else begin
            mem_txn exp = expected_by_id[txn.txn_id].pop_front();
            checks++;
            if (exp.data !== txn.data) begin
                `uvm_error("SB", $sformatf(
                    "OOO mismatch ID=%0d: exp=%08h act=%08h", txn.txn_id, exp.data, txn.data))
                errors++;
            end
        end
    endfunction

    function void check_phase(uvm_phase phase);
        foreach (expected_by_id[id]) begin
            if (expected_by_id[id].size() > 0)
                `uvm_error("SB", $sformatf("Unreceived transactions for ID=%0d: %0d remaining",
                           id, expected_by_id[id].size()))
        end
    endfunction

endclass
```

---

## Intermediate

### Q5. What is the predictor pattern and how does it separate the scoreboard from the reference model?

**Question:** Explain the predictor component in a UVM testbench. How does it differ from
embedding prediction inside the scoreboard?

**Answer:**

The predictor observes stimulus (from the driver monitor or a request monitor), runs it through
a reference model, and outputs predicted responses. The scoreboard then only needs to compare
predicted vs. actual -- it does not need to understand the stimulus protocol.

```systemverilog
// Predictor: converts observed inputs to predicted outputs
class mem_predictor extends uvm_component;
    `uvm_component_utils(mem_predictor)

    // Input: observe incoming requests from the request monitor
    uvm_analysis_imp #(mem_txn, mem_predictor) req_analysis_export;

    // Output: broadcast predicted responses to the scoreboard
    uvm_analysis_port #(mem_txn) pred_analysis_port;

    // The reference model: a simple associative array
    logic [31:0] ref_model [logic [31:0]];

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        req_analysis_export = new("req_analysis_export", this);
        pred_analysis_port  = new("pred_analysis_port",  this);
    endfunction

    // Process each incoming request and predict the response
    function void write(mem_txn req);
        mem_txn pred = mem_txn::type_id::create("pred");

        if (req.write) begin
            // Write: update reference model
            ref_model[req.addr] = req.data;
            // No predicted response for writes (or write ack)
        end else begin
            // Read: predict the response from the reference model
            pred.addr  = req.addr;
            pred.write = 1'b0;
            pred.data  = ref_model.exists(req.addr) ? ref_model[req.addr] : '0;

            // Broadcast the prediction to whoever is subscribed
            pred_analysis_port.write(pred);
        end
    endfunction

endclass

// Simple scoreboard: just compares actual vs. predicted
class simple_scoreboard extends uvm_scoreboard;
    `uvm_component_utils(simple_scoreboard)
    `uvm_analysis_imp_decl(_pred)
    `uvm_analysis_imp_decl(_actual)

    uvm_analysis_imp_pred   #(mem_txn, simple_scoreboard) pred_export;
    uvm_analysis_imp_actual #(mem_txn, simple_scoreboard) actual_export;

    mem_txn pred_q[$];
    int errors = 0;

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        pred_export   = new("pred_export",   this);
        actual_export = new("actual_export", this);
    endfunction

    function void write_pred(mem_txn t)   ; pred_q.push_back(t); try_compare(); endfunction
    function void write_actual(mem_txn t) ; pred_q.push_back(t); try_compare(); endfunction

    local function void try_compare();
        // Simplified: proper implementation needs two separate queues
    endfunction

endclass

// Environment: wire predictor between request monitor and scoreboard
class mem_env extends uvm_env;
    mem_agent       req_agent;   // Observes DUT inputs
    mem_agent       rsp_agent;   // Observes DUT outputs
    mem_predictor   predictor;
    simple_scoreboard sb;

    function void connect_phase(uvm_phase phase);
        // Monitor observes requests -> predictor
        req_agent.monitor.ap.connect(predictor.req_analysis_export);

        // Predictor generates predictions -> scoreboard
        predictor.pred_analysis_port.connect(sb.pred_export);

        // Response monitor observes actual DUT outputs -> scoreboard
        rsp_agent.monitor.ap.connect(sb.actual_export);
    endfunction
endclass
```

---

### Q6. How do you handle transactions that span multiple clock cycles or have unpredictable latency?

**Question:** A DUT has a variable-latency pipeline. How does the scoreboard handle comparing
a request that was sent N cycles ago with a response that arrives now?

**Answer:**

```systemverilog
class variable_latency_sb extends uvm_scoreboard;
    `uvm_component_utils(variable_latency_sb)
    `uvm_analysis_imp_decl(_req)
    `uvm_analysis_imp_decl(_rsp)

    uvm_analysis_imp_req #(pipeline_txn, variable_latency_sb) req_export;
    uvm_analysis_imp_rsp #(pipeline_txn, variable_latency_sb) rsp_export;

    // Pending requests: key = transaction ID (tag), value = expected response
    pipeline_txn pending_map [int];   // ID -> expected result

    // Timing tracking
    realtime req_times [int];         // ID -> time when request was sent

    int latency_min_ns = 1000000;     // Track min/max observed latency
    int latency_max_ns = 0;
    int checks = 0, errors = 0;

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        req_export = new("req_export", this);
        rsp_export = new("rsp_export", this);
    endfunction

    // Called by request monitor: record the expected outcome
    function void write_req(pipeline_txn txn);
        pipeline_txn predicted = compute_expected(txn);  // Run reference model
        pending_map[txn.txn_id] = predicted;
        req_times[txn.txn_id]   = $realtime;
        `uvm_info("SB", $sformatf("REQ id=%0d addr=%08h", txn.txn_id, txn.addr), UVM_HIGH)
    endfunction

    // Called by response monitor: check against the stored prediction
    function void write_rsp(pipeline_txn rsp);
        int latency_ns;

        if (!pending_map.exists(rsp.txn_id)) begin
            `uvm_error("SB", $sformatf("Unexpected response: ID=%0d", rsp.txn_id))
            errors++;
            return;
        end

        // Track latency
        latency_ns = int'(($realtime - req_times[rsp.txn_id]) / 1ns);
        if (latency_ns < latency_min_ns) latency_min_ns = latency_ns;
        if (latency_ns > latency_max_ns) latency_max_ns = latency_ns;

        // Compare
        checks++;
        if (rsp.data !== pending_map[rsp.txn_id].data) begin
            `uvm_error("SB", $sformatf(
                "MISMATCH id=%0d latency=%0dns exp=%08h got=%08h",
                rsp.txn_id, latency_ns, pending_map[rsp.txn_id].data, rsp.data))
            errors++;
        end

        // Clean up
        pending_map.delete(rsp.txn_id);
        req_times.delete(rsp.txn_id);
    endfunction

    function pipeline_txn compute_expected(pipeline_txn req);
        // Reference model: derive expected output from input
        pipeline_txn pred = pipeline_txn::type_id::create("pred");
        pred.txn_id = req.txn_id;
        pred.data   = req.data ^ 32'hFFFF_FFFF;  // Example transform
        return pred;
    endfunction

    function void check_phase(uvm_phase phase);
        super.check_phase(phase);
        if (pending_map.size() > 0)
            `uvm_error("SB", $sformatf("%0d responses never received", pending_map.size()))
        `uvm_info("SB", $sformatf(
            "Latency: min=%0dns max=%0dns checks=%0d errors=%0d",
            latency_min_ns, latency_max_ns, checks, errors), UVM_LOW)
    endfunction

endclass
```

---

### Q7. How do you implement a protocol checker as a separate UVM component?

**Question:** What is the difference between a scoreboard and a checker? Show how to implement an
SVA-based checker as a `uvm_component` that can be bound to the DUT.

**Answer:**

A **scoreboard** checks functional correctness (data values, ordering, responses).
A **checker** verifies protocol legality (signal timing, handshake rules, forbidden states).

Checkers are best implemented as SVA modules bound to the DUT using SystemVerilog `bind`. But they
can also be implemented as UVM components that examine transactions.

```systemverilog
// Approach 1: SVA-based checker module (bind to DUT)
module axi_protocol_chk (
    input logic clk, rst_n,
    input logic awvalid, awready,
    input logic [31:0] awaddr
);
    property awvalid_stable;
        @(posedge clk) disable iff (!rst_n)
        (awvalid && !awready) |=> awvalid;
    endproperty
    assert property (awvalid_stable)
        else $error("[SVA] AWVALID dropped before AWREADY");
endmodule

// Bind the checker to the DUT (in the top-level module or a separate bind file)
bind my_axi_dut axi_protocol_chk u_chk (
    .clk     (clk),
    .rst_n   (rst_n),
    .awvalid (awvalid),
    .awready (awready),
    .awaddr  (awaddr)
);

// Approach 2: UVM transaction-level protocol checker
class axi_protocol_checker extends uvm_component;
    `uvm_component_utils(axi_protocol_checker)

    uvm_analysis_imp #(axi_txn, axi_protocol_checker) analysis_export;

    // Track in-flight transactions for protocol rule checking
    axi_txn outstanding_aw[$];  // AW transactions awaiting W data
    int protocol_errors = 0;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        analysis_export = new("analysis_export", this);
    endfunction

    function void write(axi_txn txn);
        // Rule: write address must be word-aligned
        if (txn.write && txn.addr[1:0] != 2'b00) begin
            `uvm_error("AXI_CHK", $sformatf(
                "Unaligned write address: %08h", txn.addr))
            protocol_errors++;
        end

        // Rule: burst length for WRAP must be power-of-2
        if (txn.burst_type == 2'b10) begin
            automatic int len = txn.burst_len + 1;
            if ((len & (len - 1)) != 0) begin
                `uvm_error("AXI_CHK", $sformatf(
                    "WRAP burst len not power-of-2: len=%0d", len))
                protocol_errors++;
            end
        end

        // Track for further checks
        if (txn.write) outstanding_aw.push_back(txn);
    endfunction

    function void check_phase(uvm_phase phase);
        super.check_phase(phase);
        if (protocol_errors == 0)
            `uvm_info("AXI_CHK", "Protocol checker: PASS", UVM_LOW)
        else
            `uvm_error("AXI_CHK", $sformatf("Protocol errors: %0d", protocol_errors))
    endfunction

endclass
```

---

## Advanced

### Q8. How do you implement a scoreboard for a DUT with multiple outstanding transactions and transaction IDs?

**Question:** The DUT supports 16 outstanding AXI transactions simultaneously. Each has a unique
ID. Implement a scoreboard that handles this.

**Answer:**

```systemverilog
class axi_ooo_scoreboard extends uvm_scoreboard;
    `uvm_component_utils(axi_ooo_scoreboard)
    `uvm_analysis_imp_decl(_aw)   // Write address channel (from req monitor)
    `uvm_analysis_imp_decl(_b)    // Write response channel (from resp monitor)
    `uvm_analysis_imp_decl(_ar)   // Read address channel
    `uvm_analysis_imp_decl(_r)    // Read data channel

    uvm_analysis_imp_aw #(axi_aw_txn, axi_ooo_scoreboard) aw_export;
    uvm_analysis_imp_b  #(axi_b_txn,  axi_ooo_scoreboard) b_export;
    uvm_analysis_imp_ar #(axi_ar_txn, axi_ooo_scoreboard) ar_export;
    uvm_analysis_imp_r  #(axi_r_txn,  axi_ooo_scoreboard) r_export;

    // Shadow memory: updated by writes, checked by reads
    logic [63:0] shadow_mem [logic [31:0]];

    // Outstanding write transactions indexed by AWID
    axi_aw_txn outstanding_wr [logic [3:0]];

    // Outstanding read transactions indexed by ARID
    axi_ar_txn outstanding_rd [logic [3:0]];

    // Per-ID read data accumulator (for burst reads)
    logic [63:0] burst_data [logic [3:0]][$];

    int wr_checks = 0, rd_checks = 0, errors = 0;

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        aw_export = new("aw_export", this);
        b_export  = new("b_export",  this);
        ar_export = new("ar_export", this);
        r_export  = new("r_export",  this);
    endfunction

    // Write address channel: record intent
    function void write_aw(axi_aw_txn txn);
        if (outstanding_wr.exists(txn.awid)) begin
            `uvm_error("SB", $sformatf("Duplicate AWID: %0h", txn.awid))
            errors++;
        end
        outstanding_wr[txn.awid] = txn;
        `uvm_info("SB", $sformatf("AW: id=%0h addr=%08h len=%0d",
                  txn.awid, txn.awaddr, txn.awlen), UVM_HIGH)
    endfunction

    // Write response channel: update shadow on successful write
    function void write_b(axi_b_txn txn);
        wr_checks++;
        if (!outstanding_wr.exists(txn.bid)) begin
            `uvm_error("SB", $sformatf("Unexpected write response ID=%0h", txn.bid))
            errors++;
            return;
        end

        if (txn.bresp != 2'b00) begin
            `uvm_error("SB", $sformatf("Write error response: ID=%0h bresp=%0h",
                       txn.bid, txn.bresp))
            errors++;
        end else begin
            // Update shadow memory (simplified: single beat)
            // Full implementation would track each beat's address for INCR/WRAP
            axi_aw_txn aw = outstanding_wr[txn.bid];
            shadow_mem[aw.awaddr] = aw.wdata;  // Assume driver stored wdata in aw for simplicity
        end

        outstanding_wr.delete(txn.bid);
    endfunction

    // Read address channel: record expected read
    function void write_ar(axi_ar_txn txn);
        outstanding_rd[txn.arid] = txn;
    endfunction

    // Read data channel: check each beat
    function void write_r(axi_r_txn txn);
        rd_checks++;
        if (!outstanding_rd.exists(txn.rid)) begin
            `uvm_error("SB", $sformatf("Unexpected read data ID=%0h", txn.rid))
            errors++;
            return;
        end

        axi_ar_txn ar = outstanding_rd[txn.rid];

        // Check data against shadow
        if (shadow_mem.exists(ar.araddr)) begin
            if (txn.rdata !== shadow_mem[ar.araddr]) begin
                `uvm_error("SB", $sformatf(
                    "Read mismatch: ID=%0h addr=%08h exp=%16h got=%16h",
                    txn.rid, ar.araddr, shadow_mem[ar.araddr], txn.rdata))
                errors++;
            end
        end

        // Clean up after last beat
        if (txn.rlast) outstanding_rd.delete(txn.rid);
    endfunction

    function void check_phase(uvm_phase phase);
        super.check_phase(phase);
        foreach (outstanding_wr[id])
            `uvm_error("SB", $sformatf("Write ID=%0h: no response received", id))
        foreach (outstanding_rd[id])
            `uvm_error("SB", $sformatf("Read ID=%0h: incomplete data", id))
        `uvm_info("SB", $sformatf("WR checks=%0d RD checks=%0d errors=%0d",
                  wr_checks, rd_checks, errors), UVM_LOW)
    endfunction

endclass
```

---

## Quick Reference: Common Mistakes

| Mistake | Consequence | Fix |
|---------|-------------|-----|
| `uvm_analysis_imp` without `_decl` for multiple imports | Compile error: duplicate `write()` | Use `uvm_analysis_imp_decl(_suffix)` |
| Not checking `check_phase` for residual items | Missed transactions not detected | Override `check_phase`, check queues are empty |
| Calling `write()` with mutable handle (no clone) | Scoreboard sees later modified data | Clone the transaction before queuing: `q.push_back(txn.clone())` |
| Comparing with `==` instead of `===` | X values compare as non-equal unpredictably | Use `===` for 4-state comparison in SystemVerilog |
| Deleting from associative array during iteration | Undefined behaviour | Collect keys to delete first, then delete after loop |
| Not calling `super.check_phase()` | Base class check logic skipped | Always call `super` in all phases |
| Analysis port disconnected | No error at compile time; `write()` never called | Verify connections in `connect_phase`; enable port checks |
| TLM FIFO not drained at end of simulation | Pending items silently lost | Call `get()` on FIFO in `check_phase` or check `used()` |
