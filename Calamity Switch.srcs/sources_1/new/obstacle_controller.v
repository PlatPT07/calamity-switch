`timescale 1ns / 1ps
// =============================================================
// obstacle_controller.v   (Calamity switch)
//
// Builds, scrolls and (via melee) clears the obstacle map.
// Collision checking is NOT done here: see collision_detector.v
//
// Each column holds 3 lanes x 2 bits = 6 bits:
//     [5:4] = UPPER lane   [3:2] = MIDDLE lane   [1:0] = LOWER lane
// Obstacle type code per lane:
//     00 = none
//     01 = NORMAL  : melee CAN destroy it
//     10 = SMALL   : melee can NOT destroy it (switch lane to get past)
//     11 = HANGING : melee can NOT destroy it (switch lane, or use Shrink)
//
// The chunk ROM stores only WHERE obstacles are (3-bit mask).
// The TYPE of each obstacle is picked randomly when its column loads.
// A FULL column (111) is always all NORMAL, so melee can always clear it.
// =============================================================
module obstacle_controller(
    input  wire        clk,
    input  wire        rst_n,
    input  wire        game_tick,      // 1-clk pulse, ~60 Hz
    input  wire        run,            // 1 = game running
    input  wire        clear,          // new_game pulse: empty the map

    input  wire        speed_active,   // Speed ability
    input  wire [7:0]  time_left,      // seconds left (180..0), sets the difficulty level

    // From player_controller (hitbox, used for the melee zone)
    input  wire [1:0]  player_lane,
    input  wire [9:0]  hit_x,
    input  wire [9:0]  hit_w,
    input  wire        attacking,

    // To collision_detector and the renderer
    output wire [65:0] obs_cols,       // 11 columns x 6 bits, column g = bits [g*6 +: 6]
    output reg  [5:0]  scroll_px,      // column i is drawn at x = i*COL_W - scroll_px
    output wire        obstacle_destroyed  // 1-clk pulse when melee breaks something
);

    // ---------------- parameters (adjust after testing) ----------------
    localparam NUM_COLS    = 11;       // columns on screen (11 * 64 = 704 > 640)
    localparam COL_W       = 64;       // column width in pixels
    localparam OBS_W       = 40;       // obstacle width in pixels
    localparam MELEE_RANGE = 60;       // melee reach in pixels
    // Scroll speed ("2-2.5-3 & 1.5speed"), counted in QUARTER pixels per tick.
    // The game gets faster every minute, Speed ability multiplies it by 1.5:
    //                               normal (px)   with Speed (px)
    //   minute 1 (3:00 .. 2:01)        2              3
    //   minute 2 (2:00 .. 1:01)        2.5            3.75
    //   minute 3 (1:00 .. 0:00)        3              4.5
    // The whole-pixel part moves the screen, the leftover quarters carry over.
    localparam SPEED_LVL1  = 8;        // quarter pixels per tick (normal)
    localparam SPEED_LVL2  = 10;
    localparam SPEED_LVL3  = 12;
    localparam FAST_LVL1   = 12;       // quarter pixels per tick (Speed on)
    localparam FAST_LVL2   = 15;
    localparam FAST_LVL3   = 18;
    localparam LVL2_AT     = 120;      // time_left when level 2 starts
    localparam LVL3_AT     = 60;       // time_left when level 3 starts
    localparam CHUNK_LEN   = 6;        // columns per chunk

    // ---------------- chunk ROM (WHERE obstacles are) ----------------
    // mask = {UPPER, MIDDLE, LOWER}, 1 = obstacle in that lane, 111 = FULL column
    function [2:0] chunk_rom;
      input [4:0] sel;   // chunk number 0..19
      input [2:0] idx;   // column inside the chunk 0..5
      begin
        case (sel)
          // Chunk 0 : ALL | 010 | ALL | 010 | ALL | ALL      (obs 2, was 5)
          // path    : M   | U   | M   | U   | M   | M
          5'd0: case (idx)
            3'd0: chunk_rom = 3'b000;
            3'd1: chunk_rom = 3'b010;
            3'd2: chunk_rom = 3'b000;
            3'd3: chunk_rom = 3'b010;
            3'd4: chunk_rom = 3'b000;
            3'd5: chunk_rom = 3'b000;
            default: chunk_rom = 3'b000;
          endcase
          // Chunk 1 : ALL | 010 | 010 | ALL | 010 | ALL      (obs 3, was 6)
          // path    : M   | U   | U   | M   | U   | M
          5'd1: case (idx)
            3'd0: chunk_rom = 3'b000;
            3'd1: chunk_rom = 3'b010;
            3'd2: chunk_rom = 3'b010;
            3'd3: chunk_rom = 3'b000;
            3'd4: chunk_rom = 3'b010;
            3'd5: chunk_rom = 3'b000;
            default: chunk_rom = 3'b000;
          endcase
          // Chunk 2 : ALL | 010 | 010 | ALL | ALL | ALL      (obs 2, was 5)
          // path    : M   | U   | U   | M   | M   | M
          5'd2: case (idx)
            3'd0: chunk_rom = 3'b000;
            3'd1: chunk_rom = 3'b010;
            3'd2: chunk_rom = 3'b010;
            3'd3: chunk_rom = 3'b000;
            3'd4: chunk_rom = 3'b000;
            3'd5: chunk_rom = 3'b000;
            default: chunk_rom = 3'b000;
          endcase
          // Chunk 3 : FULL | 010 | ALL | ALL | 010 | ALL     (obs 5, was 8)
          // path    : M*   | U   | M   | M   | U   | M
          5'd3: case (idx)
            3'd0: chunk_rom = 3'b111;
            3'd1: chunk_rom = 3'b010;
            3'd2: chunk_rom = 3'b000;
            3'd3: chunk_rom = 3'b000;
            3'd4: chunk_rom = 3'b010;
            3'd5: chunk_rom = 3'b000;
            default: chunk_rom = 3'b000;
          endcase
          // Chunk 4 : ALL | FULL | ALL | ALL | 010 | 100     (obs 5, was 8)
          // path    : M   | M*   | M   | M   | L   | M
          5'd4: case (idx)
            3'd0: chunk_rom = 3'b000;
            3'd1: chunk_rom = 3'b111;
            3'd2: chunk_rom = 3'b000;
            3'd3: chunk_rom = 3'b000;
            3'd4: chunk_rom = 3'b010;
            3'd5: chunk_rom = 3'b100;
            default: chunk_rom = 3'b000;
          endcase
          // Chunk 5 : ALL | ALL | ALL | FULL | 010 | ALL    (obs 4, was 7)
          // path    : M   | M   | M   | M*   | U   | M
          5'd5: case (idx)
            3'd0: chunk_rom = 3'b000;
            3'd1: chunk_rom = 3'b000;
            3'd2: chunk_rom = 3'b000;
            3'd3: chunk_rom = 3'b111;
            3'd4: chunk_rom = 3'b010;
            3'd5: chunk_rom = 3'b000;
            default: chunk_rom = 3'b000;
          endcase
          // Chunk 6 : ALL | 010 | ALL | ALL | 011 | ALL      (obs 3, was 6)
          // path    : M   | U   | M   | M   | U   | M
          5'd6: case (idx)
            3'd0: chunk_rom = 3'b000;
            3'd1: chunk_rom = 3'b010;
            3'd2: chunk_rom = 3'b000;
            3'd3: chunk_rom = 3'b000;
            3'd4: chunk_rom = 3'b011;
            3'd5: chunk_rom = 3'b000;
            default: chunk_rom = 3'b000;
          endcase
          // Chunk 7 : ALL | ALL | ALL | FULL | ALL | ALL     (obs 3, was 6)
          // path    : M   | M   | M   | M*   | M   | M
          5'd7: case (idx)
            3'd0: chunk_rom = 3'b000;
            3'd1: chunk_rom = 3'b000;
            3'd2: chunk_rom = 3'b000;
            3'd3: chunk_rom = 3'b111;
            3'd4: chunk_rom = 3'b000;
            3'd5: chunk_rom = 3'b000;
            default: chunk_rom = 3'b000;
          endcase
          // Chunk 8 : ALL | ALL | 010 | 010 | ALL | ALL      (obs 2, was 5)
          // path    : M   | M   | U   | U   | M   | M
          5'd8: case (idx)
            3'd0: chunk_rom = 3'b000;
            3'd1: chunk_rom = 3'b000;
            3'd2: chunk_rom = 3'b010;
            3'd3: chunk_rom = 3'b010;
            3'd4: chunk_rom = 3'b000;
            3'd5: chunk_rom = 3'b000;
            default: chunk_rom = 3'b000;
          endcase
          // Chunk 9 : ALL | 010 | 011 | ALL | 010 | ALL      (obs 4, was 7)
          // path    : M   | U   | U   | M   | U   | M
          5'd9: case (idx)
            3'd0: chunk_rom = 3'b000;
            3'd1: chunk_rom = 3'b010;
            3'd2: chunk_rom = 3'b011;
            3'd3: chunk_rom = 3'b000;
            3'd4: chunk_rom = 3'b010;
            3'd5: chunk_rom = 3'b000;
            default: chunk_rom = 3'b000;
          endcase
          // Chunk 10 : ALL | ALL | FULL | 010 | ALL | ALL    (obs 4, was 7)
          // path     : M   | M   | M*   | U   | M   | M
          5'd10: case (idx)
            3'd0: chunk_rom = 3'b000;
            3'd1: chunk_rom = 3'b000;
            3'd2: chunk_rom = 3'b111;
            3'd3: chunk_rom = 3'b010;
            3'd4: chunk_rom = 3'b000;
            3'd5: chunk_rom = 3'b000;
            default: chunk_rom = 3'b000;
          endcase
          // Chunk 11 (HARD, 2 melee) : M | FULL | U,M | FULL | M,L | M   (unchanged)
          5'd11: case (idx)
            3'd0: chunk_rom = 3'b101;
            3'd1: chunk_rom = 3'b111;
            3'd2: chunk_rom = 3'b001;
            3'd3: chunk_rom = 3'b111;
            3'd4: chunk_rom = 3'b100;
            3'd5: chunk_rom = 3'b101;
            default: chunk_rom = 3'b000;
          endcase
          // Chunk 12 : ALL | 010 | 010 | ALL | 110 | ALL     (obs 4, was 7)
          // path     : M   | U   | U   | M   | L   | M
          5'd12: case (idx)
            3'd0: chunk_rom = 3'b000;
            3'd1: chunk_rom = 3'b010;
            3'd2: chunk_rom = 3'b010;
            3'd3: chunk_rom = 3'b000;
            3'd4: chunk_rom = 3'b110;
            3'd5: chunk_rom = 3'b000;
            default: chunk_rom = 3'b000;
          endcase
          // Chunk 13 : ALL | 010 | ALL | FULL | ALL | ALL    (obs 4, was 7)
          // path     : M   | U   | M   | M*   | M   | M
          5'd13: case (idx)
            3'd0: chunk_rom = 3'b000;
            3'd1: chunk_rom = 3'b010;
            3'd2: chunk_rom = 3'b000;
            3'd3: chunk_rom = 3'b111;
            3'd4: chunk_rom = 3'b000;
            3'd5: chunk_rom = 3'b000;
            default: chunk_rom = 3'b000;
          endcase
          // Chunk 14 : ALL | ALL | 010 | FULL | ALL | ALL    (obs 4, was 7)
          // path     : M   | M   | U   | U*   | M   | M
          5'd14: case (idx)
            3'd0: chunk_rom = 3'b000;
            3'd1: chunk_rom = 3'b000;
            3'd2: chunk_rom = 3'b010;
            3'd3: chunk_rom = 3'b111;
            3'd4: chunk_rom = 3'b000;
            3'd5: chunk_rom = 3'b000;
            default: chunk_rom = 3'b000;
          endcase
          // Chunk 15 : free M | FULL | M | U,M | U | U,M
          5'd15: case (idx)
            3'd0: chunk_rom = 3'b101;
            3'd1: chunk_rom = 3'b111;
            3'd2: chunk_rom = 3'b101;
            3'd3: chunk_rom = 3'b001;
            3'd4: chunk_rom = 3'b011;
            3'd5: chunk_rom = 3'b001;
            default: chunk_rom = 3'b000;
          endcase
          // Chunk 16 (BREATHER) : free M | M,L | ALL | U,M | M | M
          5'd16: case (idx)
            3'd0: chunk_rom = 3'b101;
            3'd1: chunk_rom = 3'b100;
            3'd2: chunk_rom = 3'b000;
            3'd3: chunk_rom = 3'b001;
            3'd4: chunk_rom = 3'b101;
            3'd5: chunk_rom = 3'b101;
            default: chunk_rom = 3'b000;
          endcase
          // Chunk 17 : free M,L | L | M,L | M | U,M | M
          5'd17: case (idx)
            3'd0: chunk_rom = 3'b100;
            3'd1: chunk_rom = 3'b110;
            3'd2: chunk_rom = 3'b100;
            3'd3: chunk_rom = 3'b101;
            3'd4: chunk_rom = 3'b001;
            3'd5: chunk_rom = 3'b101;
            default: chunk_rom = 3'b000;
          endcase
          // Chunk 18 : free U,M | U | U,M | M | M,L | M
          5'd18: case (idx)
            3'd0: chunk_rom = 3'b001;
            3'd1: chunk_rom = 3'b011;
            3'd2: chunk_rom = 3'b001;
            3'd3: chunk_rom = 3'b101;
            3'd4: chunk_rom = 3'b100;
            3'd5: chunk_rom = 3'b101;
            default: chunk_rom = 3'b000;
          endcase
          // Chunk 19 (HARD, 2 melee) : M | FULL | M,L | L | FULL | M,L
          // outer default, so any unused sel value still returns a valid chunk
          default: case (idx)
            3'd0: chunk_rom = 3'b101;
            3'd1: chunk_rom = 3'b111;
            3'd2: chunk_rom = 3'b100;
            3'd3: chunk_rom = 3'b110;
            3'd4: chunk_rom = 3'b111;
            3'd5: chunk_rom = 3'b100;
            default: chunk_rom = 3'b000;
          endcase
        endcase
      end
    endfunction

    // ---------------- random number (free-running LFSR) ----------------
    reg [15:0] lfsr;
    always @(posedge clk or negedge rst_n)
        if (!rst_n) lfsr <= 16'hACE1;
        else        lfsr <= {lfsr[14:0], lfsr[15] ^ lfsr[13] ^ lfsr[12] ^ lfsr[10]};

    // random chunk 0..19 (20..31 folded back onto 8..19)
    wire [4:0] rnd_sel = (lfsr[4:0] < 5'd20) ? lfsr[4:0] : (lfsr[4:0] - 5'd12);

    // random obstacle type: NORMAL 50 %, SMALL 25 %, HANGING 25 %
    function [1:0] pick_type;
        input [1:0] r;
        pick_type = (r == 2'b00) ? 2'b01 : r;
    endfunction

    // ---------------- column storage ----------------
    // column g = obs_reg[g*6 +: 6], column 0 is the left-most one on screen
    reg [NUM_COLS*6-1:0] obs_reg;
    assign obs_cols = obs_reg;

    reg [4:0] chunk_sel;
    reg [2:0] chunk_idx;

    wire [2:0] new_mask = chunk_rom(chunk_sel, chunk_idx);
    wire [5:0] new_col  = (new_mask == 3'b111) ? 6'b01_01_01 :      // FULL = all NORMAL
                          { new_mask[2] ? pick_type(lfsr[7:6])   : 2'b00,   // UPPER
                            new_mask[1] ? pick_type(lfsr[9:8])   : 2'b00,   // MIDDLE
                            new_mask[0] ? pick_type(lfsr[11:10]) : 2'b00 }; // LOWER

    wire [1:0] level   = (time_left > LVL2_AT) ? 2'd0 :
                         (time_left > LVL3_AT) ? 2'd1 : 2'd2;
    wire [4:0] step_q  = speed_active ? ((level == 2'd0) ? FAST_LVL1  :
                                         (level == 2'd1) ? FAST_LVL2  : FAST_LVL3)
                                      : ((level == 2'd0) ? SPEED_LVL1 :
                                         (level == 2'd1) ? SPEED_LVL2 : SPEED_LVL3);
    reg  [1:0] frac_q;                                 // leftover quarter pixels
    wire [5:0] total_q = step_q + frac_q;              // max 18 + 3 = 21
    wire [3:0] step    = total_q[5:2];                 // whole pixels this tick (2..5)
    wire [6:0] next_sc = scroll_px + step;

    // ---------------- melee zone ----------------
    // A NORMAL obstacle in the player's lane is destroyed while attacking if it
    // overlaps [hit_x, hit_x + hit_w + MELEE_RANGE).
    wire [1:0] lane_inv = 2'd2 - player_lane;        // UPPER=2, MIDDLE=1, LOWER=0
    wire       lane_ok  = (player_lane != 2'b11);

    reg [NUM_COLS-1:0] melee_mask;
    integer k, cox, zone_l, zone_r;
    always @(*) begin
        zone_l = hit_x;
        zone_r = hit_x + hit_w + MELEE_RANGE;
        for (k = 0; k < NUM_COLS; k = k + 1) begin
            cox = k*COL_W - $signed({1'b0, scroll_px});
            melee_mask[k] = attacking && lane_ok
                         && (cox < zone_r) && (cox + OBS_W > zone_l)
                         && (obs_reg[k*6 + lane_inv*2 +: 2] == 2'b01);
        end
    end

    // pulse when something was destroyed (score bonus)
    reg destroyed_r;
    assign obstacle_destroyed = destroyed_r;

    // ---------------- scroll / shift / melee ----------------
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            obs_reg     <= 0;
            scroll_px   <= 6'd0;
            frac_q      <= 2'd0;
            chunk_sel   <= 5'd0;
            chunk_idx   <= 3'd0;
            destroyed_r <= 1'b0;
        end
        else if (clear) begin                       // new game: empty screen
            obs_reg     <= 0;
            scroll_px   <= 6'd0;
            frac_q      <= 2'd0;
            chunk_sel   <= rnd_sel;
            chunk_idx   <= 3'd0;
            destroyed_r <= 1'b0;
        end
        else begin
            destroyed_r <= 1'b0;
            if (run && game_tick) begin
                frac_q <= total_q[1:0];
                if (next_sc >= COL_W) begin
                    // left column leaves the screen, new column enters on the right
                    scroll_px <= next_sc - COL_W;
                    obs_reg   <= {new_col, obs_reg[NUM_COLS*6-1:6]};
                    if (chunk_idx == CHUNK_LEN-1) begin
                        chunk_idx <= 3'd0;
                        chunk_sel <= rnd_sel;
                    end
                    else
                        chunk_idx <= chunk_idx + 3'd1;
                end
                else
                    scroll_px <= next_sc[5:0];
            end
            else if (run && (melee_mask != 0)) begin
                for (k = 0; k < NUM_COLS; k = k + 1)
                    if (melee_mask[k])
                        obs_reg[k*6 + lane_inv*2 +: 2] <= 2'b00;
                destroyed_r <= 1'b1;
            end
        end
    end

endmodule