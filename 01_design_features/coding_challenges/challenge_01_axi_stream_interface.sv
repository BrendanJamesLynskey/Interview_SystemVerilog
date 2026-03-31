// =============================================================================
// Challenge 1: AXI-Stream Interface with Modports
// =============================================================================
//
// Objective:
//   Define a fully parameterised AXI-Stream interface with proper modports for
//   master (producer) and slave (consumer) roles, a clocking block for
//   testbench synchronisation, and a monitor modport for passive observation.
//
// AXI-Stream signal summary:
//   TDATA  - payload data
//   TVALID - master signals data is valid
//   TREADY - slave signals it can accept data
//   TLAST  - marks the last transfer in a packet
//   TKEEP  - which bytes of TDATA are data (not null) bytes
//   TSTRB  - which bytes of TDATA are data (not position) bytes
//   TUSER  - sideband user data (optional, parameterised)
//   TID    - stream identifier (optional, parameterised)
//   TDEST  - stream routing destination (optional, parameterised)
//
// Handshake rule: a transfer occurs when TVALID && TREADY on a rising clock edge.
//
// =============================================================================

interface axi_stream_if #(
    parameter int DATA_WIDTH = 32,              // Must be a multiple of 8
    parameter int USER_WIDTH = 1,               // TUSER sideband width
    parameter int ID_WIDTH   = 1,               // TID width
    parameter int DEST_WIDTH = 1                // TDEST width
) (
    input logic clk,
    input logic rst_n
);

    // -------------------------------------------------------------------------
    // Derived localparams
    // -------------------------------------------------------------------------
    localparam int STRB_WIDTH = DATA_WIDTH / 8;  // One strobe bit per data byte

    // -------------------------------------------------------------------------
    // Signal declarations
    // -------------------------------------------------------------------------

    // Master-driven signals
    logic [DATA_WIDTH-1:0]  tdata;      // Payload
    logic                   tvalid;     // Transfer valid
    logic                   tlast;      // End of packet marker
    logic [STRB_WIDTH-1:0]  tkeep;      // Byte qualifier (data vs. null)
    logic [STRB_WIDTH-1:0]  tstrb;      // Byte qualifier (data vs. position)
    logic [USER_WIDTH-1:0]  tuser;      // Sideband user signal
    logic [ID_WIDTH-1:0]    tid;        // Stream identifier
    logic [DEST_WIDTH-1:0]  tdest;      // Routing destination

    // Slave-driven signals
    logic                   tready;     // Slave ready to accept

    // -------------------------------------------------------------------------
    // Clocking block for testbench synchronisation
    // Input skew  #1ns: sample the DUT outputs 1 ns before the active edge
    //   (avoids setup-time races when the driver and DUT share the same clock)
    // Output skew #2ns: drive DUT inputs 2 ns after the active edge
    //   (gives the DUT combinational logic time to settle before the next edge)
    // -------------------------------------------------------------------------
    clocking master_cb @(posedge clk);
        default input  #1ns output #2ns;
        output tdata, tvalid, tlast, tkeep, tstrb, tuser, tid, tdest;
        input  tready;
    endclocking

    clocking slave_cb @(posedge clk);
        default input  #1ns output #2ns;
        input  tdata, tvalid, tlast, tkeep, tstrb, tuser, tid, tdest;
        output tready;
    endclocking

    clocking monitor_cb @(posedge clk);
        default input #1ns;
        input  tdata, tvalid, tlast, tkeep, tstrb, tuser, tid, tdest, tready;
    endclocking

    // -------------------------------------------------------------------------
    // Modports
    // A modport restricts which signals are visible and in what direction from
    // a given module's perspective.  Each module port declaration references a
    // modport, and the compiler enforces direction discipline.
    // -------------------------------------------------------------------------

    // Master (producer) modport -- used by the DUT source or sequence driver
    modport master (
        input  clk, rst_n, tready,
        output tdata, tvalid, tlast, tkeep, tstrb, tuser, tid, tdest,
        clocking master_cb
    );

    // Slave (consumer) modport -- used by the DUT sink or sequence monitor
    modport slave (
        input  clk, rst_n, tdata, tvalid, tlast, tkeep, tstrb, tuser, tid, tdest,
        output tready,
        clocking slave_cb
    );

    // Passive monitor modport -- read-only, used by UVM monitors
    modport monitor (
        input  clk, rst_n,
        input  tdata, tvalid, tready, tlast, tkeep, tstrb, tuser, tid, tdest,
        clocking monitor_cb
    );

    // -------------------------------------------------------------------------
    // Interface-level assertions (bound to both master and slave views)
    // These fire on every clock edge regardless of which modport is used.
    // -------------------------------------------------------------------------

    // Once TVALID is asserted, the master must NOT de-assert it before TREADY
    // (AXI-Stream rule: a master cannot withdraw a transaction).
    property valid_stable_until_ready;
        @(posedge clk) disable iff (!rst_n)
        (tvalid && !tready) |=> tvalid;
    endproperty
    assert property (valid_stable_until_ready)
        else $error("[AXI-S] TVALID de-asserted before TREADY (protocol violation)");

    // TDATA, TLAST, TKEEP, TSTRB must be stable while TVALID is high
    property data_stable_while_valid;
        @(posedge clk) disable iff (!rst_n)
        (tvalid && !tready) |=>
            ($stable(tdata) && $stable(tlast) && $stable(tkeep) && $stable(tstrb));
    endproperty
    assert property (data_stable_while_valid)
        else $error("[AXI-S] Data signals changed while TVALID high and TREADY low");

    // No X propagation on control signals during normal operation
    property no_x_on_valid;
        @(posedge clk) disable iff (!rst_n)
        !$isunknown(tvalid);
    endproperty
    assert property (no_x_on_valid)
        else $error("[AXI-S] TVALID is X/Z");

    // Cover the end-of-packet transfer (TVALID && TREADY && TLAST)
    cover property (@(posedge clk) disable iff (!rst_n)
        (tvalid && tready && tlast));

    // Cover back-to-back transfers (useful for stress testing)
    cover property (@(posedge clk) disable iff (!rst_n)
        (tvalid && tready) ##1 (tvalid && tready));

endinterface : axi_stream_if


// =============================================================================
// Example DUT: Simple AXI-Stream pass-through (one-cycle registered pipeline)
// Demonstrates correct modport usage.
// =============================================================================
module axi_stream_pipeline #(
    parameter int DATA_WIDTH = 32
) (
    axi_stream_if.slave  s_axis,   // input side -- slave modport
    axi_stream_if.master m_axis    // output side -- master modport
);

    // One-cycle registered pipeline stage
    always_ff @(posedge s_axis.clk or negedge s_axis.rst_n) begin
        if (!s_axis.rst_n) begin
            m_axis.tvalid <= 1'b0;
            m_axis.tdata  <= '0;
            m_axis.tlast  <= 1'b0;
            m_axis.tkeep  <= '1;
            m_axis.tstrb  <= '1;
        end else if (!m_axis.tvalid || m_axis.tready) begin
            // Accept input when output is ready or output register is empty
            m_axis.tvalid <= s_axis.tvalid;
            m_axis.tdata  <= s_axis.tdata;
            m_axis.tlast  <= s_axis.tlast;
            m_axis.tkeep  <= s_axis.tkeep;
            m_axis.tstrb  <= s_axis.tstrb;
        end
    end

    // Ready when output register is empty or being consumed this cycle
    assign s_axis.tready = !m_axis.tvalid || m_axis.tready;

endmodule : axi_stream_pipeline


// =============================================================================
// Testbench: drives transactions via master clocking block, observes via slave
// =============================================================================
module tb_axi_stream_if;

    parameter int DATA_WIDTH = 32;

    // Clock and reset generation
    logic clk  = 1'b0;
    logic rst_n = 1'b0;

    always #5ns clk = ~clk;  // 100 MHz

    // Interface instantiation
    axi_stream_if #(.DATA_WIDTH(DATA_WIDTH)) s_if (.clk(clk), .rst_n(rst_n));
    axi_stream_if #(.DATA_WIDTH(DATA_WIDTH)) m_if (.clk(clk), .rst_n(rst_n));

    // DUT instantiation
    axi_stream_pipeline #(.DATA_WIDTH(DATA_WIDTH)) dut (
        .s_axis (s_if.slave),
        .m_axis (m_if.master)
    );

    // Reset sequence
    initial begin
        s_if.tvalid = 1'b0;
        s_if.tdata  = '0;
        s_if.tlast  = 1'b0;
        s_if.tkeep  = '1;
        s_if.tstrb  = '1;
        m_if.tready = 1'b1;  // Consumer always ready

        repeat (4) @(posedge clk);
        rst_n = 1'b1;
        @(posedge clk);
    end

    // Master driver task -- sends one AXI-S transfer
    task automatic send_word (
        input logic [DATA_WIDTH-1:0] data,
        input logic                  last
    );
        // Use the clocking block to drive outputs synchronously
        s_if.master_cb.tdata  <= data;
        s_if.master_cb.tlast  <= last;
        s_if.master_cb.tkeep  <= '1;
        s_if.master_cb.tstrb  <= '1;
        s_if.master_cb.tvalid <= 1'b1;

        // Wait for handshake
        do @(s_if.master_cb);
        while (!s_if.master_cb.tready);

        // De-assert valid after acceptance
        s_if.master_cb.tvalid <= 1'b0;
        @(s_if.master_cb);
    endtask

    // Stimulus
    initial begin
        @(posedge rst_n);           // Wait until out of reset
        @(posedge clk);

        // Send a 4-word packet
        send_word(32'hDEAD_0001, 1'b0);
        send_word(32'hDEAD_0002, 1'b0);
        send_word(32'hDEAD_0003, 1'b0);
        send_word(32'hDEAD_0004, 1'b1);  // TLAST on final word

        repeat (10) @(posedge clk);
        $display("[TB] Simulation complete");
        $finish;
    end

    // Monitor: print received words
    always @(posedge clk) begin
        if (m_if.tvalid && m_if.tready) begin
            $display("[MON] Received: data=%08h last=%b",
                     m_if.tdata, m_if.tlast);
        end
    end

    // Timeout watchdog
    initial begin
        #10us;
        $error("[TB] Timeout -- simulation did not complete");
        $finish;
    end

endmodule : tb_axi_stream_if

// =============================================================================
// Expected output (approximate):
//   [MON] Received: data=dead0001 last=0
//   [MON] Received: data=dead0002 last=0
//   [MON] Received: data=dead0003 last=0
//   [MON] Received: data=dead0004 last=1
//   [TB] Simulation complete
// =============================================================================
