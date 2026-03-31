// =============================================================================
// Challenge 3: Comprehensive Functional Coverage Model
// =============================================================================
//
// Objective:
//   Build a production-quality functional coverage model for a packet-based
//   interconnect.  Demonstrates:
//     - Coverpoints with named bins (ranges, exact values, wildcards)
//     - Transition bins for protocol sequences
//     - Cross coverage with explicit bin filtering
//     - illegal_bins and ignore_bins
//     - Per-instance and merged coverage
//     - Class-based coverage wrapper with explicit sample() function
//     - Integration with a UVM-style monitor write() method
//
// Scenario:
//   A network-on-chip (NoC) router routes packets between agents.
//   Each packet has:
//     address   [31:0] -- destination node address
//     data_width [2:0] -- transfer width: 0=8b, 1=16b, 2=32b, 3=64b, 4=128b
//     burst_len  [3:0] -- burst beats (0=1 beat, 15=16 beats)
//     priority   [1:0] -- 0=LOW, 1=MED, 2=HIGH, 3=CRITICAL
//     packet_type[1:0] -- 0=READ, 1=WRITE, 2=SNOOP, 3=CONTROL
//     response   [1:0] -- 0=OK, 1=ERROR, 2=RETRY, 3=ABORT
//     last       [0:0] -- final packet in a transaction
//
// =============================================================================

// -------------------------------------------------------------------------
// Transaction type with enumerations
// -------------------------------------------------------------------------
package noc_types_pkg;

    typedef enum logic [1:0] {
        PRIO_LOW      = 2'd0,
        PRIO_MED      = 2'd1,
        PRIO_HIGH     = 2'd2,
        PRIO_CRITICAL = 2'd3
    } priority_t;

    typedef enum logic [1:0] {
        PKT_READ    = 2'd0,
        PKT_WRITE   = 2'd1,
        PKT_SNOOP   = 2'd2,
        PKT_CONTROL = 2'd3
    } pkt_type_t;

    typedef enum logic [2:0] {
        WIDTH_8B   = 3'd0,
        WIDTH_16B  = 3'd1,
        WIDTH_32B  = 3'd2,
        WIDTH_64B  = 3'd3,
        WIDTH_128B = 3'd4
    } data_width_t;

    typedef enum logic [1:0] {
        RESP_OK    = 2'd0,
        RESP_ERROR = 2'd1,
        RESP_RETRY = 2'd2,
        RESP_ABORT = 2'd3
    } response_t;

    // Transaction class with constrained random fields
    class noc_packet;

        rand logic [31:0] address;
        rand data_width_t data_width;
        rand logic [3:0]  burst_len;
        rand priority_t   priority;
        rand pkt_type_t   packet_type;
        rand response_t   response;
        rand logic        last;
        rand logic [3:0]  src_node;   // Source node ID 0..15
        rand logic [3:0]  dst_node;   // Destination node ID 0..15

        `ifndef UVM_MACROS_DEFINED
        static int id_ctr = 0;
        int pkt_id;
        function new();
            pkt_id = id_ctr++;
        endfunction
        `endif

        // ---- Constraints ----

        constraint addr_regions_c {
            address inside {
                [32'h0000_0000 : 32'h0FFF_FFFF],  // Region 0: local DRAM
                [32'h1000_0000 : 32'h1FFF_FFFF],  // Region 1: shared cache
                [32'h2000_0000 : 32'h3FFF_FFFF],  // Region 2: peripherals
                [32'h4000_0000 : 32'hFFFF_FFFF]   // Region 3: extended
            };
        }

        constraint valid_data_width_c {
            data_width inside {WIDTH_8B, WIDTH_16B, WIDTH_32B, WIDTH_64B, WIDTH_128B};
        }

        constraint burst_len_c { burst_len inside {[4'd0 : 4'd15]}; }

        constraint priority_dist_c {
            priority dist {
                PRIO_LOW      :/ 40,
                PRIO_MED      :/ 30,
                PRIO_HIGH     :/ 20,
                PRIO_CRITICAL :/ 10
            };
        }

        constraint packet_type_c {
            packet_type inside {PKT_READ, PKT_WRITE, PKT_SNOOP, PKT_CONTROL};
        }

        // Most transactions succeed; errors are rare
        constraint response_dist_c {
            response dist {
                RESP_OK    :/ 80,
                RESP_ERROR :/ 10,
                RESP_RETRY :/  8,
                RESP_ABORT :/  2
            };
        }

        // Source and destination must be different nodes
        constraint diff_nodes_c { src_node != dst_node; }

        // Control packets always have length 0 (single beat)
        constraint control_single_beat_c {
            (packet_type == PKT_CONTROL) -> (burst_len == 4'd0);
        }

        // High-priority and critical packets prefer narrow widths for low latency
        constraint prio_width_c {
            (priority inside {PRIO_HIGH, PRIO_CRITICAL}) ->
                (data_width inside {WIDTH_32B, WIDTH_64B});
        }

        solve priority before data_width;
        solve packet_type before burst_len;

        function void display();
            $display("[NOC_PKT] type=%-7s prio=%-8s width=%-7s burst=%0d addr=%08h resp=%s",
                     packet_type.name(), priority.name(), data_width.name(),
                     burst_len+1, address, response.name());
        endfunction

    endclass : noc_packet

endpackage : noc_types_pkg


// =============================================================================
// Coverage Model Class
// Using 'with function sample()' for class-based, explicit argument sampling.
// This is the preferred pattern for UVM-based testbenches.
// =============================================================================
class noc_coverage_model;

    import noc_types_pkg::*;

    // -------------------------------------------------------------------------
    // Covergroup: packet-level attributes
    // Sampled once per packet with explicit arguments.
    // -------------------------------------------------------------------------
    covergroup packet_cg with function sample(
        logic [31:0] address,
        data_width_t data_width,
        logic [3:0]  burst_len,
        priority_t   priority,
        pkt_type_t   packet_type,
        response_t   response,
        logic        last,
        logic [3:0]  src_node,
        logic [3:0]  dst_node
    );

        // -- Address region coverage --
        cp_addr : coverpoint address {
            bins region_local  = {[32'h0000_0000 : 32'h0FFF_FFFF]};
            bins region_cache  = {[32'h1000_0000 : 32'h1FFF_FFFF]};
            bins region_periph = {[32'h2000_0000 : 32'h3FFF_FFFF]};
            bins region_ext    = {[32'h4000_0000 : 32'hFFFF_FFFF]};
        }

        // -- Data width coverage: one bin per width value --
        cp_width : coverpoint data_width {
            bins w8   = {WIDTH_8B};
            bins w16  = {WIDTH_16B};
            bins w32  = {WIDTH_32B};
            bins w64  = {WIDTH_64B};
            bins w128 = {WIDTH_128B};
            illegal_bins reserved = default;  // Any value > 4 is illegal
        }

        // -- Burst length coverage --
        cp_burst : coverpoint burst_len {
            bins single       = {4'd0};           // 1 beat
            bins short_burst  = {[4'd1  : 4'd3]}; // 2-4 beats
            bins medium_burst = {[4'd4  : 4'd7]}; // 5-8 beats
            bins long_burst   = {[4'd8  : 4'd15]}; // 9-16 beats
        }

        // -- Priority coverage --
        cp_prio : coverpoint priority {
            bins low      = {PRIO_LOW};
            bins med      = {PRIO_MED};
            bins high     = {PRIO_HIGH};
            bins critical = {PRIO_CRITICAL};
        }

        // -- Packet type coverage --
        cp_type : coverpoint packet_type {
            bins read    = {PKT_READ};
            bins write   = {PKT_WRITE};
            bins snoop   = {PKT_SNOOP};
            bins control = {PKT_CONTROL};
        }

        // -- Response coverage --
        cp_resp : coverpoint response {
            bins ok    = {RESP_OK};
            bins error = {RESP_ERROR};
            bins retry = {RESP_RETRY};
            bins abort = {RESP_ABORT};
        }

        // -- Last packet in transaction --
        cp_last : coverpoint last {
            bins is_last  = {1'b1};
            bins mid_txn  = {1'b0};
        }

        // -- Node coverage: ensure all src/dst nodes are exercised --
        cp_src : coverpoint src_node {
            bins node_0_3  = {[4'd0  : 4'd3]};
            bins node_4_7  = {[4'd4  : 4'd7]};
            bins node_8_11 = {[4'd8  : 4'd11]};
            bins node_12_15 = {[4'd12 : 4'd15]};
        }

        cp_dst : coverpoint dst_node {
            bins node_0_3  = {[4'd0  : 4'd3]};
            bins node_4_7  = {[4'd4  : 4'd7]};
            bins node_8_11 = {[4'd8  : 4'd11]};
            bins node_12_15 = {[4'd12 : 4'd15]};
        }

        // ============================================================
        // Cross coverage
        // ============================================================

        // Cross 1: packet type vs priority -- all 16 combinations required
        cx_type_prio : cross cp_type, cp_prio;

        // Cross 2: address region vs burst length -- focus on long bursts
        cx_addr_burst : cross cp_addr, cp_burst {
            // We specifically care about long bursts to peripheral space (unusual)
            bins long_to_periph = binsof(cp_addr.region_periph) &&
                                  binsof(cp_burst.long_burst);
            // And long bursts to extended address space
            bins long_to_ext    = binsof(cp_addr.region_ext) &&
                                  binsof(cp_burst.long_burst);
            // Ignore short single-beat cross bins (already covered by cp_burst)
            ignore_bins single_to_any = binsof(cp_burst.single);
        }

        // Cross 3: data width vs burst length
        cx_width_burst : cross cp_width, cp_burst {
            // Narrow + long burst = unusual -- highlight it
            bins narrow_long  = binsof(cp_width.w8) && binsof(cp_burst.long_burst);
            bins narrow_med   = binsof(cp_width.w8) && binsof(cp_burst.medium_burst);
            // Wide + single beat -- all widths, single beat
            bins wide_single  = binsof(cp_width.w128) && binsof(cp_burst.single);
        }

        // Cross 4: response type vs packet type
        cx_resp_type : cross cp_resp, cp_type {
            // Errors on control packets are critical
            bins ctrl_error = binsof(cp_type.control) && binsof(cp_resp.error);
            bins ctrl_abort = binsof(cp_type.control) && binsof(cp_resp.abort);
            // Ignore OK responses for cross (already in cp_resp)
            ignore_bins ok_cross = binsof(cp_resp.ok);
        }

    endgroup : packet_cg

    // -------------------------------------------------------------------------
    // Covergroup: transaction-level sequences (sampled at last packet of a txn)
    // -------------------------------------------------------------------------
    covergroup transaction_seq_cg with function sample(
        pkt_type_t  pkt_type,
        pkt_type_t  prev_type,
        priority_t  priority,
        response_t  response,
        logic [3:0] burst_len
    );

        // Transaction sequence: what came before
        cp_seq : coverpoint pkt_type {
            bins read_after_write   = (PKT_WRITE  => PKT_READ);
            bins write_after_read   = (PKT_READ   => PKT_WRITE);
            bins snoop_after_write  = (PKT_WRITE  => PKT_SNOOP);
            bins ctrl_then_data     = (PKT_CONTROL => PKT_READ, PKT_WRITE);
            bins write_write        = (PKT_WRITE  => PKT_WRITE);  // Back-to-back writes
        }

        // Error followed by retry
        cp_resp_seq : coverpoint response {
            bins error_then_retry = (RESP_ERROR => RESP_RETRY);
            bins retry_then_ok    = (RESP_RETRY => RESP_OK);
            bins error_then_abort = (RESP_ERROR => RESP_ABORT);
        }

    endgroup : transaction_seq_cg

    // -------------------------------------------------------------------------
    // Covergroup instances and state
    // -------------------------------------------------------------------------
    packet_cg      pkt_cg;
    transaction_seq_cg seq_cg;

    // Track previous transaction state for transition coverage
    noc_packet     prev_pkt;

    function new();
        pkt_cg = new();
        seq_cg = new();
    endfunction

    // -------------------------------------------------------------------------
    // collect(): called by monitor for each observed packet
    // -------------------------------------------------------------------------
    function void collect(noc_packet pkt);

        // Sample packet-level coverage
        pkt_cg.sample(
            pkt.address,
            pkt.data_width,
            pkt.burst_len,
            pkt.priority,
            pkt.packet_type,
            pkt.response,
            pkt.last,
            pkt.src_node,
            pkt.dst_node
        );

        // Sample sequence coverage at the end of each transaction
        if (pkt.last && prev_pkt != null) begin
            seq_cg.sample(
                pkt.packet_type,
                prev_pkt.packet_type,
                pkt.priority,
                pkt.response,
                pkt.burst_len
            );
        end

        // Update previous packet state
        prev_pkt = pkt;

    endfunction

    // -------------------------------------------------------------------------
    // report(): print coverage summary
    // -------------------------------------------------------------------------
    function void report();
        $display("=================================================");
        $display("  Functional Coverage Report");
        $display("=================================================");
        $display("  Packet coverage:     %.2f%%", pkt_cg.get_inst_coverage());
        $display("  Sequence coverage:   %.2f%%", seq_cg.get_inst_coverage());
        $display("  Combined (average):  %.2f%%",
                 (pkt_cg.get_inst_coverage() + seq_cg.get_inst_coverage()) / 2.0);
        $display("=================================================");
    endfunction

    function real get_coverage();
        return (pkt_cg.get_inst_coverage() + seq_cg.get_inst_coverage()) / 2.0;
    endfunction

endclass : noc_coverage_model


// =============================================================================
// Testbench: drives constrained random packets through the coverage model
// =============================================================================
program automatic tb_coverage_model;

    import noc_types_pkg::*;

    initial begin
        noc_packet          pkt  = new();
        noc_coverage_model  cov  = new();
        int                 errors = 0;
        int                 iterations = 0;

        $display("=== NoC Coverage Model Demonstration ===\n");

        // Phase 1: Unconstrained random stimulus to seed initial coverage
        $display("[TB] Phase 1: Unconstrained random (200 packets)");
        repeat (200) begin
            assert (pkt.randomize()) else begin
                $error("randomize() failed");
                errors++;
            end
            cov.collect(pkt);
            iterations++;
        end
        cov.report();

        // Phase 2: Coverage-directed stimulus -- target specific gaps
        // Force cross coverage: all packet types with CRITICAL priority
        $display("\n[TB] Phase 2: Directed -- all types with CRITICAL priority");
        foreach ({PKT_READ, PKT_WRITE, PKT_SNOOP, PKT_CONTROL}[i]) begin
            automatic pkt_type_t t = pkt_type_t'(i);
            assert (pkt.randomize() with {
                packet_type == t;
                priority    == PRIO_CRITICAL;
            }) else errors++;
            cov.collect(pkt);
            iterations++;
        end

        // Force address region + long burst combinations
        $display("\n[TB] Phase 3: Directed -- long bursts to all address regions");
        for (int r = 0; r < 4; r++) begin
            logic [31:0] base_addr;
            case (r)
                0: begin assert(pkt.randomize() with {
                    address inside {[32'h0000_0000:32'h0FFF_FFFF]};
                    burst_len inside {[4'd8:4'd15]};
                }) else errors++; end
                1: begin assert(pkt.randomize() with {
                    address inside {[32'h1000_0000:32'h1FFF_FFFF]};
                    burst_len inside {[4'd8:4'd15]};
                }) else errors++; end
                2: begin assert(pkt.randomize() with {
                    address inside {[32'h2000_0000:32'h3FFF_FFFF]};
                    burst_len inside {[4'd8:4'd15]};
                }) else errors++; end
                3: begin assert(pkt.randomize() with {
                    address inside {[32'h4000_0000:32'hFFFF_FFFF]};
                    burst_len inside {[4'd8:4'd15]};
                }) else errors++; end
            endcase
            cov.collect(pkt);
            iterations++;
        end

        // Force error/retry/abort scenarios
        $display("\n[TB] Phase 4: Directed -- error response sequences");
        begin
            // ERROR -> RETRY -> OK sequence
            assert(pkt.randomize() with {
                response    == RESP_ERROR;
                last        == 1'b1;
                packet_type == PKT_WRITE;
            }) else errors++;
            cov.collect(pkt);

            assert(pkt.randomize() with {
                response    == RESP_RETRY;
                last        == 1'b1;
                packet_type == PKT_WRITE;
            }) else errors++;
            cov.collect(pkt);

            assert(pkt.randomize() with {
                response    == RESP_OK;
                last        == 1'b1;
                packet_type == PKT_WRITE;
            }) else errors++;
            cov.collect(pkt);
        end

        // Force narrow bus + long burst (unusual combination)
        $display("\n[TB] Phase 5: Directed -- narrow bus, long burst");
        assert(pkt.randomize() with {
            data_width == WIDTH_8B;
            burst_len  inside {[4'd8:4'd15]};
        }) else errors++;
        cov.collect(pkt);

        // Phase 6: Continue random until coverage is stable
        $display("\n[TB] Phase 6: Random until 90%% coverage or 2000 total iterations");
        while (cov.get_coverage() < 90.0 && iterations < 2000) begin
            assert (pkt.randomize()) else errors++;
            cov.collect(pkt);
            iterations++;
        end

        // Final report
        $display("\n[TB] === Final Results ===");
        $display("[TB] Total packets: %0d", iterations);
        $display("[TB] Errors: %0d", errors);
        cov.report();

        if (cov.get_coverage() >= 90.0)
            $display("[TB] Coverage target (90%%) MET: PASS");
        else
            $display("[TB] Coverage target (90%%) NOT MET: %.1f%% -- needs more stimulus",
                     cov.get_coverage());

    end

endprogram : tb_coverage_model

// =============================================================================
// Expected output (abbreviated):
//
//   === NoC Coverage Model Demonstration ===
//
//   [TB] Phase 1: Unconstrained random (200 packets)
//   =================================================
//     Functional Coverage Report
//   =================================================
//     Packet coverage:     65.40%
//     Sequence coverage:   42.10%
//     Combined (average):  53.75%
//   =================================================
//
//   [TB] Phase 2-5: Directed stimulus...
//
//   [TB] Phase 6: Random until 90% coverage or 2000 total iterations
//
//   [TB] === Final Results ===
//   [TB] Total packets: ~600-800
//   [TB] Errors: 0
//   =================================================
//     Packet coverage:     92.10%
//     Sequence coverage:   88.50%
//     Combined (average):  90.30%
//   =================================================
//   [TB] Coverage target (90%) MET: PASS
//
// Note: actual coverage depends on the simulator's random seed.
// =============================================================================
