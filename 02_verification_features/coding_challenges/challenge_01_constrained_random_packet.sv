// =============================================================================
// Challenge 1: Constrained Random Packet Class
// =============================================================================
//
// Objective:
//   Implement a fully-featured network packet class with constrained random
//   fields, multiple constraint blocks, post_randomize callbacks, and utility
//   methods.  This demonstrates the key CRV patterns used in every professional
//   SystemVerilog testbench.
//
// Packet structure:
//   +------------------+-----------+------------------+-----------+
//   | Header (8 bytes) | CRC (4B)  | Payload (N bytes)| CRC (4B)  |
//   +------------------+-----------+------------------+-----------+
//
// Fields:
//   src_addr    [47:0]  -- source MAC address (randomisable)
//   dst_addr    [47:0]  -- destination MAC address (randomisable)
//   ether_type  [15:0]  -- Ethernet type (randomisable, from valid set)
//   payload_len  [7:0]  -- payload byte count (randomisable, 46..1500)
//   payload     []      -- dynamic byte array, sized by post_randomize
//   header_crc  [31:0]  -- CRC over header fields (computed, not randomised)
//   payload_crc [31:0]  -- CRC over payload (computed, not randomised)
//   priority    [2:0]   -- QoS priority (randomisable, with distribution)
//   is_broadcast        -- destination is FF:FF:FF:FF:FF:FF (derived)
//   vlan_tagged         -- frame has 802.1Q VLAN tag (randomisable, 20% chance)
//   vlan_id     [11:0]  -- VLAN ID when vlan_tagged (randomisable)
//
// =============================================================================

// Shared type definitions in a package
package packet_types_pkg;

    // Ethernet type values
    typedef enum logic [15:0] {
        ETH_IPv4   = 16'h0800,
        ETH_ARP    = 16'h0806,
        ETH_IPv6   = 16'h86DD,
        ETH_VLAN   = 16'h8100,
        ETH_MPLS   = 16'h8847,
        ETH_PAUSE  = 16'h8808
    } ether_type_t;

    // QoS priority levels (802.1p)
    typedef enum logic [2:0] {
        PRIO_BACKGROUND = 3'd0,
        PRIO_BEST_EFFORT = 3'd1,
        PRIO_EXCELLENT   = 3'd2,
        PRIO_CRITICAL    = 3'd3,
        PRIO_VIDEO       = 3'd4,
        PRIO_VOICE       = 3'd5,
        PRIO_INTERNETWORK_CTRL = 3'd6,
        PRIO_NETWORK_CTRL     = 3'd7
    } qos_prio_t;

endpackage : packet_types_pkg


// =============================================================================
// Packet class
// =============================================================================
class ethernet_packet;

    import packet_types_pkg::*;

    // -------------------------------------------------------------------------
    // Randomisable fields
    // -------------------------------------------------------------------------
    rand logic [47:0]  src_addr;       // Source MAC address
    rand logic [47:0]  dst_addr;       // Destination MAC address
    rand ether_type_t  ether_type;     // Ethernet type field
    rand logic [15:0]  payload_len;    // Payload byte count
    rand qos_prio_t    priority;       // QoS priority
    rand bit           vlan_tagged;    // Has VLAN tag?
    rand logic [11:0]  vlan_id;        // VLAN ID (valid only when vlan_tagged)
    rand logic [2:0]   vlan_pcp;       // VLAN priority code point

    // -------------------------------------------------------------------------
    // Computed/derived fields (NOT randomised)
    // -------------------------------------------------------------------------
    byte unsigned  payload[];          // Sized in post_randomize
    logic [31:0]   header_crc;         // CRC-32 over header (computed)
    logic [31:0]   payload_crc;        // CRC-32 over payload (computed)
    bit            is_broadcast;       // Derived: dst is broadcast address
    bit            is_multicast;       // Derived: dst[40] is set

    // -------------------------------------------------------------------------
    // Static transaction counter
    // -------------------------------------------------------------------------
    static int pkt_count = 0;
    int         pkt_id;

    // -------------------------------------------------------------------------
    // Constraints
    // -------------------------------------------------------------------------

    // Address: source address must not be broadcast or multicast
    constraint src_not_special {
        src_addr[47:40] != 8'hFF;   // Not broadcast prefix
        src_addr[40]    == 1'b0;    // Not multicast (bit 40 of src = 0)
        src_addr        != 48'h0;   // Not null address
    }

    // Payload length: Ethernet minimum 46 bytes, maximum 1500 bytes (standard frames)
    constraint valid_payload_len {
        payload_len inside {[16'd46 : 16'd1500]};
    }

    // Ethernet type: only use defined values from the enum
    constraint valid_ether_type {
        ether_type inside {ETH_IPv4, ETH_ARP, ETH_IPv6, ETH_MPLS, ETH_PAUSE};
        // Note: ETH_VLAN excluded here (VLAN tagged frames use vlan_tagged flag)
    }

    // QoS distribution: heavy bias toward lower priorities
    constraint priority_dist {
        priority dist {
            PRIO_BACKGROUND     := 30,
            PRIO_BEST_EFFORT    := 25,
            PRIO_EXCELLENT      := 15,
            PRIO_CRITICAL       := 10,
            PRIO_VIDEO          := 10,
            PRIO_VOICE          := 7,
            PRIO_INTERNETWORK_CTRL := 2,
            PRIO_NETWORK_CTRL   := 1
        };
    }

    // VLAN: 20% of frames are tagged; if tagged, VLAN ID is 1..4094
    constraint vlan_cfg {
        vlan_tagged dist { 1'b1 :/ 20, 1'b0 :/ 80 };
        if (vlan_tagged) {
            vlan_id inside {[12'd1 : 12'd4094]};  // 0 = native, 4095 = reserved
        } else {
            vlan_id == 12'd0;
        }
    }

    // Solve priority so solver picks it before determining VLAN config
    // (Ensures uniform distribution across priority values regardless of vlan combos)
    solve priority before vlan_tagged;
    solve vlan_tagged before vlan_id;

    // -------------------------------------------------------------------------
    // Constructor
    // -------------------------------------------------------------------------
    function new();
        pkt_id = pkt_count++;
    endfunction

    // -------------------------------------------------------------------------
    // post_randomize: derive computed fields from randomised values
    // -------------------------------------------------------------------------
    function void post_randomize();

        // Allocate and fill payload with random bytes
        payload = new[payload_len];
        foreach (payload[i]) payload[i] = $urandom_range(0, 255);

        // Derive broadcast and multicast flags
        is_broadcast = (dst_addr == 48'hFFFF_FFFF_FFFF);
        is_multicast = (dst_addr[40] == 1'b1) && !is_broadcast;

        // Compute header CRC (simple XOR accumulation for illustration;
        // real CRC-32 would use a lookup table or LFSR)
        header_crc = crc32_header();

        // Compute payload CRC
        payload_crc = crc32_payload();

    endfunction

    // -------------------------------------------------------------------------
    // CRC computation (simplified 32-bit XOR accumulation)
    // A real implementation would use the standard CRC-32 polynomial 0x04C11DB7
    // -------------------------------------------------------------------------
    function logic [31:0] crc32_header();
        logic [31:0] crc = 32'hFFFF_FFFF;
        logic [47:0] fields[3] = {src_addr, dst_addr, 48'(ether_type)};

        foreach (fields[f]) begin
            for (int b = 0; b < 6; b++) begin
                crc ^= {24'h0, fields[f][b*8 +: 8]};
                // Simplified: XOR-based accumulation
                crc = (crc >> 8) ^ (crc << 24);
            end
        end

        // Include payload length
        crc ^= {16'h0, payload_len};
        return crc ^ 32'hFFFF_FFFF;
    endfunction

    function logic [31:0] crc32_payload();
        logic [31:0] crc = 32'hFFFF_FFFF;
        foreach (payload[i]) begin
            crc ^= {24'h0, payload[i]};
            crc = (crc >> 8) ^ (crc << 24);
        end
        return crc ^ 32'hFFFF_FFFF;
    endfunction

    // -------------------------------------------------------------------------
    // display(): human-readable packet dump
    // -------------------------------------------------------------------------
    function void display(string prefix = "");
        string s = (prefix == "") ? "" : $sformatf("[%s] ", prefix);
        $display("%s=== Packet #%0d ===", s, pkt_id);
        $display("%s  SRC: %02h:%02h:%02h:%02h:%02h:%02h", s,
                 src_addr[47:40], src_addr[39:32], src_addr[31:24],
                 src_addr[23:16], src_addr[15:8],  src_addr[7:0]);
        $display("%s  DST: %02h:%02h:%02h:%02h:%02h:%02h%s", s,
                 dst_addr[47:40], dst_addr[39:32], dst_addr[31:24],
                 dst_addr[23:16], dst_addr[15:8],  dst_addr[7:0],
                 is_broadcast ? " [BROADCAST]" : is_multicast ? " [MULTICAST]" : "");
        $display("%s  EtherType: %04h (%s)", s, ether_type, ether_type.name());
        if (vlan_tagged)
            $display("%s  VLAN: %0d (pcp=%0d)", s, vlan_id, vlan_pcp);
        $display("%s  Priority: %s (%0d)", s, priority.name(), priority);
        $display("%s  Payload: %0d bytes", s, payload_len);
        $display("%s  Header CRC: %08h  Payload CRC: %08h", s, header_crc, payload_crc);

        // Dump first 8 payload bytes
        if (payload_len >= 8) begin
            $write("%s  Payload[0:7]:", s);
            for (int i = 0; i < 8; i++) $write(" %02h", payload[i]);
            $display("");
        end
    endfunction

    // -------------------------------------------------------------------------
    // to_string(): compact one-line representation
    // -------------------------------------------------------------------------
    function string to_string();
        return $sformatf("PKT#%0d src=%012h dst=%012h type=%s len=%0d prio=%s",
                         pkt_id, src_addr, dst_addr,
                         ether_type.name(), payload_len, priority.name());
    endfunction

    // -------------------------------------------------------------------------
    // compare(): field-by-field comparison for scoreboard use
    // -------------------------------------------------------------------------
    function bit compare(ethernet_packet rhs);
        bit match = 1'b1;
        if (src_addr   !== rhs.src_addr)    begin match = 0; $display("  MISMATCH: src_addr %012h vs %012h", src_addr, rhs.src_addr); end
        if (dst_addr   !== rhs.dst_addr)    begin match = 0; $display("  MISMATCH: dst_addr %012h vs %012h", dst_addr, rhs.dst_addr); end
        if (ether_type !== rhs.ether_type)  begin match = 0; $display("  MISMATCH: ether_type %s vs %s", ether_type.name(), rhs.ether_type.name()); end
        if (payload_len !== rhs.payload_len) begin match = 0; $display("  MISMATCH: payload_len %0d vs %0d", payload_len, rhs.payload_len); end
        if (priority   !== rhs.priority)    begin match = 0; $display("  MISMATCH: priority %s vs %s", priority.name(), rhs.priority.name()); end
        if (payload_len == rhs.payload_len) begin
            for (int i = 0; i < payload_len; i++) begin
                if (payload[i] !== rhs.payload[i]) begin
                    match = 0;
                    $display("  MISMATCH: payload[%0d] %02h vs %02h", i, payload[i], rhs.payload[i]);
                    break;
                end
            end
        end
        return match;
    endfunction

    // -------------------------------------------------------------------------
    // clone(): deep copy of this packet
    // -------------------------------------------------------------------------
    function ethernet_packet clone();
        ethernet_packet c = new();

        // Copy all scalar fields
        c.src_addr    = src_addr;
        c.dst_addr    = dst_addr;
        c.ether_type  = ether_type;
        c.payload_len = payload_len;
        c.priority    = priority;
        c.vlan_tagged = vlan_tagged;
        c.vlan_id     = vlan_id;
        c.vlan_pcp    = vlan_pcp;
        c.header_crc  = header_crc;
        c.payload_crc = payload_crc;
        c.is_broadcast = is_broadcast;
        c.is_multicast = is_multicast;

        // Deep copy the payload array
        c.payload = new[payload.size()];
        foreach (payload[i]) c.payload[i] = payload[i];

        return c;
    endfunction

endclass : ethernet_packet


// =============================================================================
// Test / driver stimulus generator
// =============================================================================
program automatic tb_packet_stimulus;

    import packet_types_pkg::*;

    // Coverage model for the packet class
    ethernet_packet sample_pkt;

    covergroup packet_cg;
        cp_type : coverpoint sample_pkt.ether_type {
            bins ipv4  = {ETH_IPv4};
            bins arp   = {ETH_ARP};
            bins ipv6  = {ETH_IPv6};
            bins mpls  = {ETH_MPLS};
            bins pause = {ETH_PAUSE};
        }
        cp_prio : coverpoint sample_pkt.priority {
            bins bg    = {PRIO_BACKGROUND};
            bins be    = {PRIO_BEST_EFFORT};
            bins ex    = {PRIO_EXCELLENT};
            bins crit  = {PRIO_CRITICAL};
            bins vid   = {PRIO_VIDEO};
            bins voice = {PRIO_VOICE};
            bins ic    = {PRIO_INTERNETWORK_CTRL};
            bins nc    = {PRIO_NETWORK_CTRL};
        }
        cp_vlan : coverpoint sample_pkt.vlan_tagged {
            bins tagged     = {1'b1};
            bins not_tagged = {1'b0};
        }
        cp_len : coverpoint sample_pkt.payload_len {
            bins min_frame  = {[16'd46  : 16'd63]};
            bins small      = {[16'd64  : 16'd255]};
            bins medium     = {[16'd256 : 16'd767]};
            bins large      = {[16'd768 : 16'd1499]};
            bins max_frame  = {16'd1500};
        }
        cp_broadcast : coverpoint sample_pkt.is_broadcast {
            bins bcast  = {1'b1};
            bins unicast = {1'b0};
        }
        cx_type_prio : cross cp_type, cp_prio;
    endgroup

    initial begin
        ethernet_packet pkt = new();
        ethernet_packet saved;
        int errors = 0;

        sample_pkt = pkt;
        packet_cg cg = new();

        $display("=== Ethernet Packet CRV Demonstration ===\n");

        // Generate and display 10 random packets
        repeat (10) begin
            assert (pkt.randomize()) else begin
                $error("randomize() failed");
                errors++;
            end
            pkt.display("GEN");
            $display("");

            // Sample coverage
            cg.sample();

            // Test clone()
            saved = pkt.clone();
            assert (saved.compare(pkt)) else begin
                $error("clone() comparison failed");
                errors++;
            end
        end

        // Force a broadcast packet
        $display("\n=== Forced broadcast packet ===");
        assert (pkt.randomize() with {
            dst_addr == 48'hFFFF_FFFF_FFFF;
            priority == PRIO_NETWORK_CTRL;
            ether_type == ETH_ARP;
        });
        pkt.display("BCAST");
        cg.sample();

        // Force a small minimum-size frame
        $display("\n=== Forced minimum frame ===");
        assert (pkt.randomize() with {
            payload_len == 16'd46;
            vlan_tagged == 1'b0;
        });
        pkt.display("MIN");
        cg.sample();

        // Force a VLAN-tagged high-priority packet
        $display("\n=== Forced VLAN tagged, voice priority ===");
        assert (pkt.randomize() with {
            vlan_tagged == 1'b1;
            priority    == PRIO_VOICE;
            vlan_id inside {[12'd100 : 12'd199]};
        });
        pkt.display("VLAN");
        cg.sample();

        $display("\n=== Statistics ===");
        $display("Total packets created: %0d", ethernet_packet::pkt_count);
        $display("Coverage: %.1f%%", cg.get_inst_coverage());
        $display("Errors: %0d", errors);
        if (errors == 0)
            $display("PASS");
        else
            $display("FAIL");
    end

endprogram : tb_packet_stimulus

// =============================================================================
// Expected output (abbreviated):
//
//   === Ethernet Packet CRV Demonstration ===
//
//   [GEN] === Packet #0 ===
//   [GEN]   SRC: a4:3b:...:xx
//   [GEN]   DST: 12:ab:...:yy
//   [GEN]   EtherType: 0800 (ETH_IPv4)
//   [GEN]   Priority: PRIO_BEST_EFFORT (1)
//   [GEN]   Payload: 347 bytes
//   [GEN]   Header CRC: xxxxxxxx  Payload CRC: yyyyyyyy
//   ...
//   === Forced broadcast packet ===
//   [BCAST] === Packet #10 ===
//   [BCAST]   DST: ff:ff:ff:ff:ff:ff [BROADCAST]
//   ...
//   === Statistics ===
//   Total packets created: 13
//   Coverage: 78.3%
//   Errors: 0
//   PASS
// =============================================================================
