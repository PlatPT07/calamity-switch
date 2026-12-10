`timescale 1ns / 1ps
// =============================================================
// collision_controller.v   (Calamity switch)
//
// Purely combinational. Tells the game FSM whether the player's hitbox
// overlaps an obstacle in the player's current lane.
//
// Column format (from obstacle_controller): 6 bits per column
//     [5:4] = UPPER lane   [3:2] = MIDDLE lane   [1:0] = LOWER lane
// Obstacle type code per lane:
//     00 = none
//     01 = NORMAL  : 0 .. OBS1_H (100)          melee can destroy it
//     10 = SMALL   : 0 .. OBS2_H (30)           floor level
//     11 = HANGING : OBS3_LO .. LANE_H (75..105) hangs from the ceiling
//
// Vertical coordinates are measured UP from the lane floor (the feet).
// The hitbox spans 0 .. hit_h (80 normal, 40 shrunk), so:
//     SMALL   always hits   (it starts at the floor)
//     HANGING hits a standing player (80 > 75) but not a shrunk one (40 < 75)
//
// NUM_COLS, COL_W and OBS_W must match obstacle_controller.
// =============================================================
module collision_controller #(
    parameter NUM_COLS = 11,       // columns on screen
    parameter COL_W    = 64,       // column width in pixels
    parameter OBS_W    = 40,       // obstacle width in pixels
    parameter LANE_H   = 105,      // usable lane height above the floor (110 - 5 px floor)
    parameter OBS1_H   = 100,      // normal obstacle height
    parameter OBS2_H   = 30,       // small obstacle height
    parameter OBS3_H   = 30        // hanging obstacle height (from the ceiling)
)(
    // From player_controller (hitbox)
    input  wire [1:0]              player_lane,
    input  wire [9:0]              hit_x,
    input  wire [9:0]              hit_w,
    input  wire [9:0]              hit_h,

    // From obstacle_controller
    input  wire [NUM_COLS*6-1:0]   obs_cols,
    input  wire [5:0]              scroll_px,

    // To game FSM
    output reg                     collision
);

    localparam OBS3_LO = LANE_H - OBS3_H;     // 75
    localparam OBS3_HI = LANE_H;              // 105

    // lane -> position inside the 6-bit column (UPPER=4, MIDDLE=2, LOWER=0)
    wire [1:0] lane_inv = 2'd2 - player_lane;
    wire [2:0] lane_sh  = {lane_inv, 1'b0};
    wire       lane_ok  = (player_lane != 2'b11);

    integer ci, cox, chx, chw, chh, olo, ohi;
    reg [1:0] ctype;

    always @(*) begin
        collision = 1'b0;
        chx = hit_x;
        chw = hit_w;
        chh = hit_h;
        olo = 0;
        ohi = 0;
        ctype = 2'd0;
        if (lane_ok) begin
            for (ci = 0; ci < NUM_COLS; ci = ci + 1) begin
                cox   = ci*COL_W - scroll_px;                 // obstacle left edge in pixels
                ctype = obs_cols[ci*6 + lane_sh +: 2];

                // vertical extent of this obstacle type (from the lane floor)
                case (ctype)
                    2'd1:    begin olo = 0;       ohi = OBS1_H;  end   // normal
                    2'd2:    begin olo = 0;       ohi = OBS2_H;  end   // small, at the feet
                    2'd3:    begin olo = OBS3_LO; ohi = OBS3_HI; end   // hanging
                    default: begin olo = 0;       ohi = 0;       end   // none
                endcase

                // hit if overlapping horizontally AND vertically (hitbox spans 0 .. chh)
                if ((ctype != 2'd0)
                    && (cox < chx + chw) && (cox + OBS_W > chx)
                    && (olo < chh) && (ohi > 0))
                    collision = 1'b1;
            end
        end
    end

endmodule