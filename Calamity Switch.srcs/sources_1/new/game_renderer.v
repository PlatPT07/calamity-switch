`timescale 1ns / 1ps
// =============================================================
// game_renderer.v   (Calamity switch)
//
// Picks the colour of the current VGA pixel (px, py).
//
// Screen layout (640 x 480):
//   y   0..329 : 3 lanes, 110 px each (105 px air + 5 px floor)
//                 UPPER 0..109, MIDDLE 110..219, LOWER 220..329
//   y 330..479 : HUD
//                 - ability icons (y 375..438) Lane | Shrink | Melee | Speed
//                   64x64 boxes at x 40/128/216/304, 48x48 icon from
//                   ability_icons.mem; coloured border + bright icon when on
//                 - game state strip (x 480..599, y 360..371)
//                   blue=IDLE green=PLAYING yellow=PAUSED red=GAME OVER
//                 - time left as M:SS (x 494..585, y 395..422), 5x7 font x4
//                   green > 60 s, yellow > 30 s, red otherwise
//                 - "1" / "2" above an active ability box = order it was turned on
//                   (1 = first, replaced next)
//   centre of the play area: START (IDLE), PAUSE (PAUSED), GAME OVER
//
// Obstacle heights match collision_controller:
//   NORMAL  : floor .. 100 px up   (Normal_Obstacle.mem, melee can break)
//   SMALL   : floor ..  30 px up   (Small_Obstacle.mem, turtle)
//   HANGING : 75 .. 105 px up      (Ceiling_Enemy.mem, hangs from the ceiling)
//
// Output is registered (1 clock). px/py are held for 4 clocks per pixel.
// =============================================================
module game_renderer #(
    parameter NUM_COLS    = 11,
    parameter COL_W       = 64,
    parameter OBS_W       = 40,
    parameter LANE_TOP    = 0,
    parameter LANE_PITCH  = 110,
    parameter LANE_H      = 105,
    parameter OBS1_H      = 100,
    parameter OBS2_H      = 30,
    parameter OBS3_H      = 30,
    parameter MELEE_RANGE = 60,
    parameter BG_FILE     = "background.mem",   // 160 x 90 picture, drawn 4x (640 x 360)
    parameter BG_W        = 160,
    parameter BG_H        = 90,
    parameter ICON_FILE   = "ability_icons.mem"  // 4 icons of 48 x 48, stacked
)(
    input  wire                   clk,
    input  wire signed [10:0]     px, py,
    input  wire [1:0]             game_state,    // 0 IDLE, 1 PLAYING, 2 PAUSED, 3 GAME OVER
    input  wire [7:0]             time_left,
    input  wire [3:0]             abilities,     // {lane, shrink, melee, speed}
    input  wire [1:0]             first_ability, // turned on first  -> "1" above its box
    input  wire [1:0]             second_ability,// turned on second -> "2" above its box
    input  wire [1:0]             ability_count, // 0, 1 or 2 abilities on
    input  wire                   won,           // GAME OVER by time running out -> green
    input  wire [NUM_COLS*6-1:0]  obs_cols,
    input  wire [5:0]             scroll_px,
    input  wire [1:0]             player_lane,
    input  wire [9:0]             hit_x,
    input  wire [9:0]             hit_w,
    input  wire                   attacking,
    input  wire [12:0]            sprite_px,     // {opaque, R, G, B} from running_animation
    output reg  [11:0]            rgb
);

    wire [9:0] x = px[9:0];
    wire [9:0] y = py[9:0];

    // ---------------- lane of this pixel ----------------
    localparam HUD_TOP = LANE_TOP + 3*LANE_PITCH;     // 330
    wire       in_play = (y >= LANE_TOP) && (y < HUD_TOP);
    reg  [1:0] lane;
    reg  [9:0] ly;                       // 0 = top of the lane, 105 = floor line
    always @(*) begin
        if (y < LANE_TOP + LANE_PITCH) begin
            lane = 2'd0; ly = y - LANE_TOP;
        end else if (y < LANE_TOP + 2*LANE_PITCH) begin
            lane = 2'd1; ly = y - (LANE_TOP + LANE_PITCH);
        end else begin
            lane = 2'd2; ly = y - (LANE_TOP + 2*LANE_PITCH);
        end
    end
    wire on_floor = (ly >= LANE_H);

    // ---------------- background picture ----------------
    // 160x90 image, each source pixel = 4x4 screen pixels, top-left at (0, LANE_TOP).
    // 360 rows tall, so the bottom 30 rows (behind the HUD) are never drawn.
    // Same 2-clock latency as the sprite ROMs (address register + ROM).
    wire [9:0]  by      = y - LANE_TOP;
    wire [14:0] bg_addr = by[9:2] * BG_W + x[9:2];
    reg  [13:0] bg_addr_q;
    always @(posedge clk)
        bg_addr_q <= (in_play && x < 640) ? bg_addr[13:0] : 14'd0;   // stay inside the ROM

    wire [12:0] bg_p;
    sprite_rom #(.W(BG_W), .H(BG_H), .FILE(BG_FILE)) bg_rom (
        .clk(clk), .addr(bg_addr_q), .data(bg_p)
    );

    // ---------------- obstacle at this pixel ----------------
    wire [10:0] sx  = x + scroll_px;     // world x inside the column window
    wire [4:0]  col = sx[10:6];          // COL_W = 64
    wire [5:0]  off = sx[5:0];
    wire [1:0]  lane_inv = 2'd2 - lane;

    // Each obstacle type has its own sprite. Sprites wider than the 40 px
    // hitbox are centred on it (shifted left by D), so each type does its own
    // column lookup with x moved right by D. Sprites stay inside one 64 px column.
    //   NORMAL  : Normal_Obstacle.mem 40 x 100, D = 0,  rows ly 5..104
    //   SMALL   : Small_Obstacle.mem  50 x  30, D = 5,  rows ly 75..104
    //   HANGING : Ceiling_Enemy.mem   60 x  30, D = 10, rows ly 0..29
    localparam N_W = 40, N_H = OBS1_H, N_D = 0;
    localparam S_W = 50, S_H = OBS2_H, S_D = 5;
    localparam C_W = 60, C_H = OBS3_H, C_D = 10;

    wire [10:0] sx_n = sx + N_D;  wire [4:0] col_n = sx_n[10:6];  wire [5:0] off_n = sx_n[5:0];
    wire [10:0] sx_s = sx + S_D;  wire [4:0] col_s = sx_s[10:6];  wire [5:0] off_s = sx_s[5:0];
    wire [10:0] sx_c = sx + C_D;  wire [4:0] col_c = sx_c[10:6];  wire [5:0] off_c = sx_c[5:0];

    wire [1:0] t_n = (col_n < NUM_COLS) ? obs_cols[col_n*6 + lane_inv*2 +: 2] : 2'd0;
    wire [1:0] t_s = (col_s < NUM_COLS) ? obs_cols[col_s*6 + lane_inv*2 +: 2] : 2'd0;
    wire [1:0] t_c = (col_c < NUM_COLS) ? obs_cols[col_c*6 + lane_inv*2 +: 2] : 2'd0;

    wire obs_normal  = in_play && (t_n == 2'd1) && (off_n < N_W) && (ly >= LANE_H - N_H) && !on_floor;
    wire obs_small   = in_play && (t_s == 2'd2) && (off_s < S_W) && (ly >= LANE_H - S_H) && !on_floor;
    wire obs_hanging = in_play && (t_c == 2'd3) && (off_c < C_W) && (ly <  C_H);

    wire [9:0] row_n = ly - (LANE_H - N_H);
    wire [9:0] row_s = ly - (LANE_H - S_H);
    wire [9:0] row_c = ly;

    // address register (1 clock) + block ROM (1 clock), same as the background
    reg [11:0] n_addr_q;  reg [10:0] s_addr_q;  reg [10:0] c_addr_q;
    always @(posedge clk) begin
        n_addr_q <= obs_normal  ? row_n * N_W + off_n : 12'd0;
        s_addr_q <= obs_small   ? row_s * S_W + off_s : 11'd0;
        c_addr_q <= obs_hanging ? row_c * C_W + off_c : 11'd0;
    end

    wire [12:0] n_pix, s_pix, c_pix;     // {opaque, R, G, B}
    sprite_rom #(.W(N_W), .H(N_H), .FILE("Normal_Obstacle.mem")) normal_rom  (.clk(clk), .addr(n_addr_q), .data(n_pix));
    sprite_rom #(.W(S_W), .H(S_H), .FILE("Small_Obstacle.mem"))  small_rom   (.clk(clk), .addr(s_addr_q), .data(s_pix));
    sprite_rom #(.W(C_W), .H(C_H), .FILE("Ceiling_Enemy.mem"))   ceiling_rom (.clk(clk), .addr(c_addr_q), .data(c_pix));

    // ---------------- melee slash ----------------
    wire [9:0] slash_x0 = hit_x + hit_w;
    wire [9:0] sdx      = x - slash_x0;
    wire slash = attacking && in_play && (lane == player_lane)
              && (x >= slash_x0) && (x < slash_x0 + MELEE_RANGE)
              && (ly >= 20) && (ly < LANE_H - 5)
              && (((sdx + ly) & 10'd15) < 3);   // diagonal stripes

    // ---------------- HUD: ability icons ----------------
    // 4 boxes of 64x64 (3 px border + 48x48 icon in the middle), 88 px apart.
    localparam AB_X0 = 40, AB_PITCH = 88, AB_SIZE = 64, AB_Y0 = 375;
    localparam ICON  = 48, ICON_PAD = 8;

    wire in_ab_row = (y >= AB_Y0) && (y < AB_Y0 + AB_SIZE);
    reg  [1:0] box_i;
    reg  [9:0] box_x0;
    always @(*) begin
        if      (x < AB_X0 + 1*AB_PITCH) begin box_i = 2'd0; box_x0 = AB_X0;              end
        else if (x < AB_X0 + 2*AB_PITCH) begin box_i = 2'd1; box_x0 = AB_X0 + AB_PITCH;   end
        else if (x < AB_X0 + 3*AB_PITCH) begin box_i = 2'd2; box_x0 = AB_X0 + 2*AB_PITCH; end
        else                             begin box_i = 2'd3; box_x0 = AB_X0 + 3*AB_PITCH; end
    end
    wire [9:0] bdx = x - box_x0;                  // 0.. inside the box
    wire [9:0] bdy = y - AB_Y0;
    wire in_abox   = in_ab_row && (x >= AB_X0) && (bdx < AB_SIZE);
    wire ab_border = in_abox && ((bdx < 3) || (bdx >= AB_SIZE - 3) || (bdy < 3) || (bdy >= AB_SIZE - 3));
    wire [9:0] idx = bdx - ICON_PAD;
    wire [9:0] idy = bdy - ICON_PAD;
    wire in_icon   = in_abox && (bdx >= ICON_PAD) && (idx < ICON) && (bdy >= ICON_PAD) && (idy < ICON);
    // screen order left -> right = Lane | Shrink | Melee | Speed (matches SW3..SW0 on the board)
    wire [1:0] ab_k = 2'd3 - box_i;               // ability shown in this box
    wire ab_on     = abilities[ab_k];

    // on-strip under each box shows the ability colour when it is active
    wire in_ab_led = (y >= AB_Y0 + AB_SIZE + 6) && (y < AB_Y0 + AB_SIZE + 12)
                  && (x >= AB_X0) && (bdx < AB_SIZE);

    reg  [11:0] ab_col;                           // colour of each ability
    always @(*) begin
        case (ab_k)
            2'd0:    ab_col = 12'h0EF;            // Speed  : cyan
            2'd1:    ab_col = 12'hF44;            // Melee  : red
            2'd2:    ab_col = 12'hFE3;            // Shrink : yellow
            default: ab_col = 12'hE4F;            // Lane   : magenta
        endcase
    end

    // icon ROM: icon k, row r, column c at (k*48 + r)*48 + c ; same 2-clock pipeline
    wire [7:0]  icon_row = ab_k * 8'd48 + idy[5:0];          // 0..191
    reg  [13:0] icon_addr_q;
    always @(posedge clk)
        icon_addr_q <= in_icon ? icon_row * 14'd48 + idx[5:0] : 14'd0;
    wire [12:0] icon_p;
    sprite_rom #(.W(ICON), .H(4*ICON), .FILE(ICON_FILE)) icon_rom (
        .clk(clk), .addr(icon_addr_q), .data(icon_p)
    );

    // ---------------- HUD: time left as M:SS ----------------
    // digits are registered (time_left changes once a second)
    reg [3:0] t_min, t_ten, t_one;
    reg [7:0] t_sec;
    always @(*) begin
        if      (time_left >= 8'd180) begin t_min = 4'd3; t_sec = time_left - 8'd180; end
        else if (time_left >= 8'd120) begin t_min = 4'd2; t_sec = time_left - 8'd120; end
        else if (time_left >= 8'd60)  begin t_min = 4'd1; t_sec = time_left - 8'd60;  end
        else                          begin t_min = 4'd0; t_sec = time_left;          end
    end
    reg [3:0] d_min, d_ten, d_one;
    always @(posedge clk) begin
        d_min <= t_min;
        d_ten <= t_sec / 10;
        d_one <= t_sec % 10;
    end

    // 5x7 font, bit 4 = left column. ch 10 = ':'
    function [4:0] font_row(input [3:0] ch, input [2:0] r);
        reg [34:0] g;
        begin
            case (ch)
                4'd0:  g = 35'b01110_10001_10011_10101_11001_10001_01110;
                4'd1:  g = 35'b00100_01100_00100_00100_00100_00100_01110;
                4'd2:  g = 35'b01110_10001_00001_00010_00100_01000_11111;
                4'd3:  g = 35'b11111_00010_00100_00010_00001_10001_01110;
                4'd4:  g = 35'b00010_00110_01010_10010_11111_00010_00010;
                4'd5:  g = 35'b11111_10000_11110_00001_00001_10001_01110;
                4'd6:  g = 35'b00110_01000_10000_11110_10001_10001_01110;
                4'd7:  g = 35'b11111_00001_00010_00100_01000_01000_01000;
                4'd8:  g = 35'b01110_10001_10001_01110_10001_10001_01110;
                4'd9:  g = 35'b01110_10001_10001_01111_00001_00010_01100;
                4'd10: g = 35'b00000_01100_01100_00000_01100_01100_00000;
                default: g = 35'd0;
            endcase
            font_row = g[34 - 5*r -: 5];
        end
    endfunction

    localparam TX0 = 494, TY0 = 395, CH_PITCH = 24;   // each char 20 x 28 (font x4)
    wire [9:0] tdx = x - TX0;
    wire [9:0] tdy = y - TY0;
    wire in_time_box = (x >= TX0) && (tdx < 4*CH_PITCH) && (y >= TY0) && (tdy < 28);
    reg  [1:0] ci;
    reg  [9:0] cdx;
    always @(*) begin
        if      (tdx < 1*CH_PITCH) begin ci = 2'd0; cdx = tdx;              end
        else if (tdx < 2*CH_PITCH) begin ci = 2'd1; cdx = tdx - CH_PITCH;   end
        else if (tdx < 3*CH_PITCH) begin ci = 2'd2; cdx = tdx - 2*CH_PITCH; end
        else                       begin ci = 2'd3; cdx = tdx - 3*CH_PITCH; end
    end
    wire [3:0] t_ch = (ci == 2'd0) ? d_min : (ci == 2'd1) ? 4'd10 : (ci == 2'd2) ? d_ten : d_one;
    wire [4:0] t_row = font_row(t_ch, tdy[4:2]);
    wire in_time = in_time_box && (cdx < 20) && t_row[3'd4 - cdx[4:2]];
    wire [11:0] time_col = (time_left > 8'd60) ? 12'h3D3 :
                           (time_left > 8'd30) ? 12'hFC2 : 12'hF22;

    // ---------------- HUD: game state strip ----------------
    wire in_sbox = (x >= 480) && (x < 600) && (y >= 360) && (y < 372);
    reg  [11:0] state_col;
    always @(*) begin
        case (game_state)
            2'd0: state_col = 12'h36F;   // IDLE
            2'd1: state_col = 12'h3C3;   // PLAYING
            2'd2: state_col = 12'hFC3;   // PAUSED
            default: state_col = won ? 12'h2E2 : 12'hF22;  // GAME OVER: green = survived, red = crashed
        endcase
    end

    // ---------------- HUD: activation order 1 / 2 above the ability boxes ----------------
    // "1" = turned on first (replaced next), "2" = turned on second.
    // Digit 20 x 28 (5x7 font x4), centred above the box, in the ability colour.
    localparam ORD_Y0 = AB_Y0 - 32;               // 343 .. 370
    localparam ORD_DX = (AB_SIZE - 20) / 2;       // 22
    wire [3:0] ord_num = (ability_count != 2'd0 && ab_k == first_ability)  ? 4'd1 :
                         (ability_count == 2'd2 && ab_k == second_ability) ? 4'd2 : 4'd0;
    wire [9:0] odx = bdx - ORD_DX;
    wire [9:0] ody = y - ORD_Y0;
    wire in_ord_box = (x >= AB_X0) && (bdx >= ORD_DX) && (odx < 20)
                   && (y >= ORD_Y0) && (ody < 28) && (ord_num != 4'd0);
    wire [4:0] ord_row = font_row(ord_num, ody[4:2]);
    wire in_ord = in_ord_box && ord_row[3'd4 - odx[4:2]];

    // ---------------- centre text: START / PAUSE / GAME OVER ----------------
    // 5x7 letters drawn x8 (40 x 56), 48 px apart, white with a 4 px black drop shadow.
    localparam L_SP = 4'd0, L_S = 4'd1, L_T = 4'd2, L_A = 4'd3, L_R = 4'd4, L_P = 4'd5,
               L_U = 4'd6, L_E = 4'd7, L_G = 4'd8, L_M = 4'd9, L_O = 4'd10, L_V = 4'd11;

    function [4:0] letter_row(input [3:0] ch, input [2:0] r);
        reg [34:0] g;
        begin
            case (ch)
                L_S: g = 35'b01111_10000_10000_01110_00001_00001_11110;
                L_T: g = 35'b11111_00100_00100_00100_00100_00100_00100;
                L_A: g = 35'b01110_10001_10001_11111_10001_10001_10001;
                L_R: g = 35'b11110_10001_10001_11110_10100_10010_10001;
                L_P: g = 35'b11110_10001_10001_11110_10000_10000_10000;
                L_U: g = 35'b10001_10001_10001_10001_10001_10001_01110;
                L_E: g = 35'b11111_10000_10000_11110_10000_10000_11111;
                L_G: g = 35'b01110_10001_10000_10111_10001_10001_01111;
                L_M: g = 35'b10001_11011_10101_10101_10001_10001_10001;
                L_O: g = 35'b01110_10001_10001_10001_10001_10001_01110;
                L_V: g = 35'b10001_10001_10001_10001_10001_01010_00100;
                default: g = 35'd0;
            endcase
            letter_row = g[34 - 5*r -: 5];
        end
    endfunction

    // character k of each message (msg 0 = START, 1 = PAUSE, 2 = GAME OVER)
    function [3:0] msg_char(input [1:0] m, input [3:0] k);
        begin
            msg_char = L_SP;
            case (m)
                2'd0: case (k)                    // START
                    4'd0: msg_char = L_S; 4'd1: msg_char = L_T; 4'd2: msg_char = L_A;
                    4'd3: msg_char = L_R; 4'd4: msg_char = L_T; default: msg_char = L_SP;
                endcase
                2'd1: case (k)                    // PAUSE
                    4'd0: msg_char = L_P; 4'd1: msg_char = L_A; 4'd2: msg_char = L_U;
                    4'd3: msg_char = L_S; 4'd4: msg_char = L_E; default: msg_char = L_SP;
                endcase
                default: case (k)                 // GAME OVER
                    4'd0: msg_char = L_G; 4'd1: msg_char = L_A; 4'd2: msg_char = L_M;
                    4'd3: msg_char = L_E; 4'd4: msg_char = L_SP; 4'd5: msg_char = L_O;
                    4'd6: msg_char = L_V; 4'd7: msg_char = L_E; 4'd8: msg_char = L_R;
                    default: msg_char = L_SP;
                endcase
            endcase
        end
    endfunction

    localparam MSG_PITCH = 48, MSG_Y0 = (LANE_TOP + HUD_TOP) / 2 - 28;   // 137 .. 192
    localparam X0_SHORT = 204, X0_LONG = 108;      // (640 - (len*48 - 8)) / 2 for 5 / 9 letters

    // is pixel (qx, qy) lit in message m (fixed position x0, len letters)?
    // Depends only on the pixel position, so it gets the 3-clock VGA timing.
    function msg_pixel(input [9:0] qx, input [9:0] qy, input [9:0] x0,
                       input [3:0] len, input [1:0] m);
        reg [9:0] dx, dy, cx;
        reg [4:0] k;                              // up to 1023/48 = 21
        reg [4:0] row;
        begin
            dx = qx - x0;
            dy = qy - MSG_Y0;
            k  = dx / MSG_PITCH;
            cx = dx - k * MSG_PITCH;
            row = letter_row(msg_char(m, k[3:0]), dy[5:3]);
            msg_pixel = (qx >= x0) && (k < {1'b0, len}) && (cx < 40)
                     && (qy >= MSG_Y0) && (dy < 56) && row[3'd4 - cx[5:3]];
        end
    endfunction

    wire [9:0] xs = x - 10'd4, ys = y - 10'd4;    // shadow = text moved 4 px right/down
    wire start_t  = msg_pixel(x,  y,  X0_SHORT, 4'd5, 2'd0);
    wire start_s  = msg_pixel(xs, ys, X0_SHORT, 4'd5, 2'd0);
    wire pause_t  = msg_pixel(x,  y,  X0_SHORT, 4'd5, 2'd1);
    wire pause_s  = msg_pixel(xs, ys, X0_SHORT, 4'd5, 2'd1);
    wire over_t   = msg_pixel(x,  y,  X0_LONG,  4'd9, 2'd2);
    wire over_s   = msg_pixel(xs, ys, X0_LONG,  4'd9, 2'd2);

    // the game state only picks one of the three at the very end (short path)
    wire msg_text   = in_play && ((game_state == 2'd0) ? start_t :
                                  (game_state == 2'd2) ? pause_t :
                                  (game_state == 2'd3) ? over_t  : 1'b0);
    wire msg_shadow = in_play && ((game_state == 2'd0) ? start_s :
                                  (game_state == 2'd2) ? pause_s :
                                  (game_state == 2'd3) ? over_s  : 1'b0);

    // ---------------- compose ----------------
    reg [11:0] c;
    always @(*) begin
        if (!in_play) begin
            // HUD
            c = 12'h113;
            if (in_abox)   c = 12'h223;                              // box inside
            if (ab_border) c = ab_on ? ab_col : 12'h444;             // border
            if (in_icon && icon_p[12])                               // icon (dim when off)
                c = ab_on ? icon_p[11:0]
                          : {1'b0, icon_p[11:9], 1'b0, icon_p[7:5], 1'b0, icon_p[3:1]};
            if (in_ab_led) c = ab_on ? ab_col : 12'h333;             // on-strip
            if (in_sbox)   c = state_col;
            if (in_time)   c = time_col;
            if (in_ord)    c = ab_col;                               // order number 1 / 2
            if (y < HUD_TOP + 4) c = 12'h666;                        // separator
        end
        else begin
            // lane background = landscape picture
            c = bg_p[11:0];
            // scrolling dashed floor
            if (on_floor) c = sx[4] ? 12'h999 : 12'h555;

            // obstacles (sprite pixels, transparent where bit 12 = 0)
            if (obs_normal  && n_pix[12]) c = n_pix[11:0];
            if (obs_small   && s_pix[12]) c = s_pix[11:0];
            if (obs_hanging && c_pix[12]) c = c_pix[11:0];

            // player on top
            if (sprite_px[12]) c = sprite_px[11:0];

            // melee slash on top of everything
            if (slash) c = 12'hFFA;

            // dim the play field when not playing;
            // game over: red tint (crashed) or green tint (survived until time ran out)
            if (game_state == 2'd2 || game_state == 2'd0)
                c = {1'b0, c[11:9], 1'b0, c[7:5], 1'b0, c[3:1]};
            else if (game_state == 2'd3 && won)
                c = {1'b0, c[11:9], 1'b1, c[7:5], 1'b0, c[3:1]};
            else if (game_state == 2'd3)
                c = {1'b1, c[11:9], 1'b0, c[7:5], 1'b0, c[3:1]};

            // START / PAUSE / GAME OVER text on top (not dimmed)
            if (msg_shadow) c = 12'h000;
            if (msg_text)   c = 12'hFFF;
        end
    end

    always @(posedge clk) rgb <= c;

endmodule
