`timescale 1ns / 1ps

// =============================================================
// game_top.v   (Calamity switch)  -  Nexys A7-100T
//
// Controls:
//   BTNC       : start / pause / resume / restart after game over
//                (start/restart only with SW0..SW3 all down; every new game
//                 begins with no abilities, in the middle lane)
//   BTNU/BTND  : change lane (needs Lane Switch ability, SW3)
//   BTNR       : melee attack (needs Melee ability, SW1)
//   SW0..SW3   : Speed, Melee, Shrink, Lane Switch (max 2 active, oldest replaced)
//                (switch flips are ignored while PAUSED)
//   CPU_RESETN : full reset (also clears the high score)
//
// Outputs:
//   LED0..3    : active abilities; before a start, blinking = that switch is still up
//   7-seg      : left 4 digits = score, right 4 digits = high score
//   VGA        : 640x480 @ 60 Hz game screen
// =============================================================
module game_top #(
    // Defaults = real hardware. The testbench overrides them to make simulation fast.
    parameter CLK_HZ          = 100_000_000,  // used for the 10 Hz / 1 kHz ticks
    parameter DEBOUNCE_COUNT  = 1_000_000,    // 10 ms
    parameter ATTACK_DURATION = 50_000_000    // 0.5 s
)(
    input wire CLK100MHZ,
    input wire [3:0] SW,
    input wire BTNC, BTNU, BTND, BTNR,
    input wire CPU_RESETN,
    output wire [3:0] LED,
    output wire [7:0] AN,
    output wire [6:0] SEG,
    output wire DP,

    // VGA outputs
    output wire [3:0] VGA_R, VGA_G, VGA_B,
    output wire VGA_HS, VGA_VS
);

    // ---------------- shared layout parameters ----------------
    localparam NUM_COLS   = 11;
    localparam COL_W      = 64;
    localparam OBS_W      = 40;
    localparam LANE_TOP   = 0;     // lanes at the top (y 0..329), HUD below
    localparam LANE_PITCH = 110;   // lane height incl. 5 px floor
    localparam LANE_H     = 105;   // air above the floor
    localparam [9:0] HIT_W = 10'd40;    // player hitbox width

    // Ability status signals
    wire speed_active;
    wire melee_active;
    wire shrink_active;
    wire lane_switch_active;
    wire [3:0] abilities = {lane_switch_active, shrink_active, melee_active, speed_active};

    // VGA signals
    wire pix_en;
    wire signed [10:0] px, py;
    wire video_on;
    wire hsync, vsync;
    wire frame_tick;
    wire [11:0] rgb;

    // Player signals
    wire [1:0] player_lane;
    wire [9:0] player_x;
    wire [9:0] player_size;
    wire attacking;
    wire [1:0] attack_frame;

    // Game Controller signals
    wire [1:0] game_state;
    wire playing;
    wire new_game;      // START screen -> PLAYING
    wire to_start;      // GAME OVER -> fresh START screen
    wire round_clear;   // new_game or to_start: clear score/timer/obstacles/abilities/lane
    wire end_game;
    wire won;           // last game ended by time running out (green GAME OVER)

    // Score Controller signals
    wire tick_10hz;
    wire tick_1khz;
    wire time_up;
    wire [7:0] time_left;
    wire [13:0] score;
    wire [13:0] high_score;

    // Obstacle / collision signals
    wire [NUM_COLS*6-1:0] obs_cols;
    wire [5:0] scroll_px;
    wire obstacle_destroyed;
    wire collision_now;
    reg  collision;

    // Sprite pixel
    wire [12:0] sprite_px;

    // Processed input signals
    wire start_pause;
    wire move_up, move_down, melee_attack;
    wire [3:0] switch_change;
    wire [3:0] switch_level;       // debounced switch positions (1 = up)
    wire [3:0] ability_led;
    wire [1:0] first_ability, second_ability, ability_count;   // activation order for the HUD

    // Input Controller
    input_controller #(.DEBOUNCE_COUNT(DEBOUNCE_COUNT)) input_unit (
        .clk(CLK100MHZ),
        .rst_n(CPU_RESETN),
        .btnC(BTNC),
        .btnU(BTNU),
        .btnD(BTND),
        .btnR(BTNR),
        .switches(SW),
        .start_pause(start_pause),
        .move_up(move_up),
        .move_down(move_down),
        .melee_attack(melee_attack),
        .switch_change(switch_change),
        .switch_level(switch_level)
    );

    // Ability Controller
    ability_controller ability_unit (
        .clk(CLK100MHZ),
        .rst_n(CPU_RESETN),
        .clear(round_clear),                                           // new game: all abilities off
        .switch_change(switch_change & {4{playing}}),              // only while PLAYING (locked on START / PAUSED / GAME OVER)
        .speed_active(speed_active),
        .melee_active(melee_active),
        .shrink_active(shrink_active),
        .lane_switch_active(lane_switch_active),
        .led(ability_led),
        .first_ability(first_ability),
        .second_ability(second_ability),
        .ability_count(ability_count)
    );

    // A game can only start with all 4 ability switches down.
    // On the START screen (IDLE) with a switch still up,
    // that switch's LED blinks (2.5 Hz) to show which one to flip down.
    wire start_ok = (switch_level == 4'b0000);
    reg [1:0] blink_cnt;
    always @(posedge CLK100MHZ or negedge CPU_RESETN)
        if (!CPU_RESETN)    blink_cnt <= 2'd0;
        else if (tick_10hz) blink_cnt <= blink_cnt + 2'd1;
    wire waiting   = (game_state == 2'd0);
    wire sw_warn   = waiting && !start_ok;
    assign LED     = sw_warn ? (switch_level & {4{blink_cnt[1]}}) : ability_led;

    // Player Controller
    player_controller #(.ATTACK_DURATION(ATTACK_DURATION)) player_unit (
        .clk(CLK100MHZ),
        .rst_n(CPU_RESETN),
        .clear(round_clear),                   // new game: back to the middle lane
        .move_up(move_up & playing),        // no moving while paused / game over
        .move_down(move_down & playing),
        .shrink_active(shrink_active),
        .lane_switch_active(lane_switch_active),
        .melee_active(melee_active),
        .melee_attack(melee_attack & playing),
        .player_lane(player_lane),
        .player_x(player_x),
        .player_size(player_size),
        .attacking(attacking),
        .attack_frame(attack_frame)
    );

    // Obstacle Controller
    obstacle_controller obstacle_unit (
        .clk(CLK100MHZ),
        .rst_n(CPU_RESETN),
        .game_tick(frame_tick),
        .run(playing),
        .clear(round_clear),
        .speed_active(speed_active),
        .time_left(time_left),         // faster every minute
        .player_lane(player_lane),
        .hit_x(player_x),
        .hit_w(HIT_W),
        .attacking(attacking),
        .obs_cols(obs_cols),
        .scroll_px(scroll_px),
        .obstacle_destroyed(obstacle_destroyed)
    );

    // Collision Controller (combinational, registered here to keep timing easy)
    collision_controller #(
        .NUM_COLS(NUM_COLS), .COL_W(COL_W), .OBS_W(OBS_W), .LANE_H(LANE_H)
    ) collision_unit (
        .player_lane(player_lane),
        .hit_x(player_x),
        .hit_w(HIT_W),
        .hit_h(player_size),
        .obs_cols(obs_cols),
        .scroll_px(scroll_px),
        .collision(collision_now)
    );

    always @(posedge CLK100MHZ or negedge CPU_RESETN)
        if (!CPU_RESETN) collision <= 1'b0;
        else             collision <= collision_now & ~round_clear;

    // Game Controller
    game_controller game_unit (
        .clk(CLK100MHZ),
        .rst_n(CPU_RESETN),
        .btn_start(start_pause),
        .start_ok(start_ok),
        .collision(collision),
        .time_up(time_up),
        .state(game_state),
        .playing(playing),
        .new_game(new_game),
        .to_start(to_start),
        .round_clear(round_clear),
        .end_game(end_game),
        .won(won)
    );

    // Tick Generator
    tick_gen #(.CLK_HZ(CLK_HZ)) tick_unit (
        .clk(CLK100MHZ),
        .rst(~CPU_RESETN),
        .tick_10hz(tick_10hz),
        .tick_1khz(tick_1khz)
    );

    // Game Timer
    game_timer timer_unit (
        .clk(CLK100MHZ),
        .rst(~CPU_RESETN),
        .clear(round_clear),
        .playing(playing),
        .tick_10hz(tick_10hz),
        .time_left(time_left),
        .time_up(time_up)
    );

    // Score Counter
    score_counter score_unit (
        .clk(CLK100MHZ),
        .rst(~CPU_RESETN),
        .clear(round_clear),
        .playing(playing),
        .tick_10hz(tick_10hz),
        .speed_active(speed_active),
        .bonus_pulse(obstacle_destroyed),   // +50 per obstacle broken with melee (+100 with Speed)
        .score(score)
    );

    // High Score
    hi_score high_score_unit (
        .clk(CLK100MHZ),
        .rst(~CPU_RESETN),
        .game_over(game_state == 2'd3),
        .score(score),
        .hi(high_score)
    );

    // VGA Synchronization
    vga_sync vga_sync_unit (
        .clk(CLK100MHZ),
        .rst_n(CPU_RESETN),
        .pix_en(pix_en),
        .px(px),
        .py(py),
        .video_on(video_on),
        .hsync(hsync),
        .vsync(vsync),
        .frame_tick(frame_tick)
    );

    // Player sprite
    // feet (floor row) of the current lane: 105 / 215 / 325
    wire [9:0] feet_y = LANE_TOP + LANE_H
                      + ((player_lane == 2'd0) ? 10'd0 :
                         (player_lane == 2'd1) ? LANE_PITCH : 2*LANE_PITCH);

    running_animation player_anim (
        .clk(CLK100MHZ),
        .rst_n(CPU_RESETN),
        .frame_tick(frame_tick),
        .game_status(playing),
        .abilities(abilities),
        .px(px),
        .py(py),
        .player_x({1'b0, player_x}),
        .feet_y({1'b0, feet_y}),
        .attacking(attacking),
        .attack_frame(attack_frame),
        .pixel_out(sprite_px)
    );

    // Renderer
    game_renderer #(
        .NUM_COLS(NUM_COLS), .COL_W(COL_W), .OBS_W(OBS_W),
        .LANE_TOP(LANE_TOP), .LANE_PITCH(LANE_PITCH), .LANE_H(LANE_H)
    ) renderer_unit (
        .clk(CLK100MHZ),
        .px(px),
        .py(py),
        .game_state(game_state),
        .time_left(time_left),
        .abilities(abilities),
        .first_ability(first_ability),
        .second_ability(second_ability),
        .ability_count(ability_count),
        .won(won),
        .obs_cols(obs_cols),
        .scroll_px(scroll_px),
        .player_lane(player_lane),
        .hit_x(player_x),
        .hit_w(HIT_W),
        .attacking(attacking),
        .sprite_px(sprite_px),
        .rgb(rgb)
    );

    // VGA Output
    vga_out vga_out_unit (
        .clk(CLK100MHZ),
        .pix_en(pix_en),
        .video_on(video_on),
        .hsync(hsync),
        .vsync(vsync),
        .rgb(rgb),
        .vga_r(VGA_R),
        .vga_g(VGA_G),
        .vga_b(VGA_B),
        .vga_hs(VGA_HS),
        .vga_vs(VGA_VS)
    );

    // Seven-Segment Display
    sevenseg_controller display_unit (
        .clk(CLK100MHZ),
        .rst(~CPU_RESETN),
        .tick_1khz(tick_1khz),
        .left_val(score),
        .right_val(high_score),
        .an(AN),
        .seg(SEG),
        .dp(DP)
    );

endmodule
