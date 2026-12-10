`timescale 1ns / 1ps
// =============================================================
// game_top_tb.v   (Calamity switch) - self-checking system test
//
// game_top is built with FAST parameters so the whole test runs in ~0.3 s
// of simulated time:
//   CLK_HZ          = 1_000_000 -> 10 Hz tick every 1 ms, 1 kHz tick every 10 us
//   DEBOUNCE_COUNT  = 50        -> buttons/switches settle in 0.5 us
//   ATTACK_DURATION = 2000      -> melee attack lasts 20 us
// VGA timing is NOT scaled (it runs from the real 100 MHz clock).
//
// After the VGA tests, frame_tick is forced low so obstacles only move when
// the test calls game_tick(). Obstacles are placed by writing obs_reg directly.
//
// Every check prints PASS/FAIL; a summary is printed at the end.
// Run with "Run All" (about 300 ms of simulated time).
// =============================================================
module game_top_tb;

    localparam DB     = 50;      // debounce clocks
    localparam ATTACK = 2000;    // attack clocks

    // Lane codes
    localparam UPPER = 2'd0, MIDDLE = 2'd1, LOWER = 2'd2;
    // Game states
    localparam S_IDLE = 2'd0, S_PLAYING = 2'd1, S_PAUSED = 2'd2, S_OVER = 2'd3;
    // Column contents {UPPER, MIDDLE, LOWER}, 2 bits each
    localparam [1:0] NONE = 2'b00, NORMAL = 2'b01, SMALL = 2'b10, HANGING = 2'b11;

    // Inputs
    reg CLK100MHZ;
    reg [3:0] SW;
    reg BTNC, BTNU, BTND, BTNR;
    reg CPU_RESETN;

    // Outputs
    wire [3:0] LED;
    wire [7:0] AN;
    wire [6:0] SEG;
    wire DP;
    wire [3:0] VGA_R, VGA_G, VGA_B;
    wire VGA_HS, VGA_VS;

    game_top #(
        .CLK_HZ(1_000_000),
        .DEBOUNCE_COUNT(DB),
        .ATTACK_DURATION(ATTACK)
    ) uut (
        .CLK100MHZ(CLK100MHZ),
        .SW(SW),
        .BTNC(BTNC), .BTNU(BTNU), .BTND(BTND), .BTNR(BTNR),
        .CPU_RESETN(CPU_RESETN),
        .LED(LED), .AN(AN), .SEG(SEG), .DP(DP),
        .VGA_R(VGA_R), .VGA_G(VGA_G), .VGA_B(VGA_B),
        .VGA_HS(VGA_HS), .VGA_VS(VGA_VS)
    );

    // 100 MHz clock
    initial CLK100MHZ = 0;
    always #5 CLK100MHZ = ~CLK100MHZ;

    // Internal signals to observe
    wire [1:0]  player_lane = uut.player_lane;
    wire [9:0]  player_x    = uut.player_x;
    wire [9:0]  player_size = uut.player_size;
    wire        attacking   = uut.attacking;
    wire [1:0]  game_state  = uut.game_state;
    wire [13:0] score       = uut.score;
    wire [13:0] high_score  = uut.high_score;
    wire [7:0]  time_left   = uut.time_left;
    wire [5:0]  scroll_px   = uut.scroll_px;
    wire [65:0] obs         = uut.obs_cols;

    // =========================================================
    // Check helpers
    // =========================================================
    integer pass_count = 0;
    integer fail_count = 0;

    task check(input [8*64-1:0] name, input [31:0] got, input [31:0] exp);
        begin
            if (got === exp) begin
                pass_count = pass_count + 1;
                $display("  PASS  %0s  (= %0d / 0x%0h)", name, got, got);
            end else begin
                fail_count = fail_count + 1;
                $display("  FAIL  %0s  got %0d (0x%0h), expected %0d (0x%0h)   @ %0t",
                         name, got, got, exp, exp, $time);
            end
        end
    endtask

    task check_true(input [8*64-1:0] name, input cond);
        begin
            if (cond === 1'b1) begin
                pass_count = pass_count + 1;
                $display("  PASS  %0s", name);
            end else begin
                fail_count = fail_count + 1;
                $display("  FAIL  %0s   @ %0t", name, $time);
            end
        end
    endtask

    task section(input [8*64-1:0] name);
        $display("\n=== %0s ===", name);
    endtask

    // =========================================================
    // Stimulus helpers
    // =========================================================
    task wait_clks(input integer n);
        repeat (n) @(posedge CLK100MHZ);
    endtask

    // press and release a button through the real debouncer
    // which: 0=C 1=U 2=D 3=R
    task press(input integer which);
        begin
            @(negedge CLK100MHZ);
            case (which)
                0: BTNC = 1; 1: BTNU = 1; 2: BTND = 1; 3: BTNR = 1;
            endcase
            wait_clks(DB + 20);
            @(negedge CLK100MHZ);
            case (which)
                0: BTNC = 0; 1: BTNU = 0; 2: BTND = 0; 3: BTNR = 0;
            endcase
            wait_clks(DB + 20);
        end
    endtask

    task set_sw(input [3:0] v);
        begin
            @(negedge CLK100MHZ);
            SW = v;
            wait_clks(DB + 20);
        end
    endtask

    // one obstacle-scroll step (frame_tick is forced low after the VGA tests)
    task game_tick;
        begin
            @(negedge CLK100MHZ);
            force uut.frame_tick = 1'b1;
            @(negedge CLK100MHZ);
            force uut.frame_tick = 1'b0;
            wait_clks(2);
        end
    endtask

    // wait until just after a 10 Hz score tick (gives ~100k clocks with no tick)
    task sync_10hz;
        begin
            @(posedge uut.tick_10hz);
            wait_clks(3);
        end
    endtask

    // write the whole obstacle map / one column directly
    task clear_map;
        begin
            @(negedge CLK100MHZ);
            uut.obstacle_unit.obs_reg   = 66'd0;
            uut.obstacle_unit.scroll_px = 6'd0;
            uut.obstacle_unit.frac_q    = 2'd0;   // leftover quarter pixels
        end
    endtask

    task set_col(input integer k, input [1:0] up, input [1:0] mid, input [1:0] low);
        begin
            @(negedge CLK100MHZ);
            uut.obstacle_unit.obs_reg[k*6 +: 6] = {up, mid, low};
        end
    endtask

    function [5:0] col(input integer k);
        col = obs[k*6 +: 6];
    endfunction

    // colour on the VGA pins for screen pixel (x, y); waits up to 1 frame
    task sample_pixel(input [9:0] x, input [9:0] y, output [11:0] c);
        begin
            @(negedge CLK100MHZ);
            while (!(uut.vga_sync_unit.hc == x && uut.vga_sync_unit.vc == y && uut.pix_en))
                @(negedge CLK100MHZ);
            @(posedge CLK100MHZ); #1;
            c = {VGA_R, VGA_G, VGA_B};
        end
    endtask

    // 7-seg pattern -> digit (returns 15 for unknown)
    function [3:0] seg_to_digit(input [6:0] s);
        case (s)
            7'b1000000: seg_to_digit = 0;
            7'b1111001: seg_to_digit = 1;
            7'b0100100: seg_to_digit = 2;
            7'b0110000: seg_to_digit = 3;
            7'b0011001: seg_to_digit = 4;
            7'b0010010: seg_to_digit = 5;
            7'b0000010: seg_to_digit = 6;
            7'b1111000: seg_to_digit = 7;
            7'b0000000: seg_to_digit = 8;
            7'b0010000: seg_to_digit = 9;
            default:    seg_to_digit = 15;
        endcase
    endfunction

    // =========================================================
    // Variables used by the tests
    // =========================================================
    real    t1, t2, t3;
    integer i, n, s0, s1, tl0, hi_prev, frame_ticks;
    integer cyc, t_attack_start, t_attack_end;
    reg [11:0] pix;
    reg [12:0] bgw;
    reg [12:0] spw;                          // obstacle sprite word {opaque, RGB}
    integer    t_q;
    reg [2:0]  exp_mask;
    reg [2:0]  exp_idx;
    reg [5:0]  c10;
    reg [7:0]  seen_digits;
    integer    seg_errors;
    reg [3:0]  exp_digit [0:7];
    reg        seen_on, seen_off, led_wrong;

    // watch the LEDs for 8 x 0.1 s: they must blink between `mask` and 0
    task check_blink(input [8*64-1:0] name, input [3:0] mask);
        begin
            seen_on = 0; seen_off = 0; led_wrong = 0;
            repeat (8) begin
                @(posedge uut.tick_10hz); wait_clks(3);
                if (LED == mask)       seen_on  = 1;
                else if (LED == 4'd0)  seen_off = 1;
                else                   led_wrong = 1;
            end
            check_true(name, seen_on && seen_off && !led_wrong);
        end
    endtask

    // free-running clock counter
    initial cyc = 0;
    always @(posedge CLK100MHZ) cyc = cyc + 1;

    // =========================================================
    // Test sequence
    // =========================================================
    initial begin
        SW = 4'b0000;
        BTNC = 0; BTNU = 0; BTND = 0; BTNR = 0;
        CPU_RESETN = 0;
        #100;
        CPU_RESETN = 1;
        wait_clks(10);

        // -----------------------------------------------------
        section("1. Reset values");
        check("state = IDLE",          game_state, S_IDLE);
        check("playing = 0",           uut.playing, 0);
        check("player lane = MIDDLE",  player_lane, MIDDLE);
        check("player x = 100",        player_x, 100);
        check("player size = 80",      player_size, 80);
        check("attacking = 0",         attacking, 0);
        check("LEDs off",              LED, 4'b0000);
        check("score = 0",             score, 0);
        check("high score = 0",        high_score, 0);
        check("time left = 180 s",     time_left, 180);
        check("obstacle map empty",    obs == 66'd0, 1);
        check("scroll = 0",            scroll_px, 0);
        check("collision = 0",         uut.collision, 0);
        check("7-seg DP off",          DP, 1);

        // -----------------------------------------------------
        section("2. VGA timing 640x480 @ 60 Hz");
        @(negedge VGA_HS); t1 = $realtime;
        @(posedge VGA_HS); t2 = $realtime;
        @(negedge VGA_HS); t3 = $realtime;
        check("HSYNC pulse = 3840 ns (96 px)",  t2 - t1, 3840);
        check("HSYNC period = 32000 ns (800 px)", t3 - t1, 32000);

        @(negedge VGA_VS); t1 = $realtime;
        frame_ticks = 0;
        fork
            begin : count_ticks
                forever begin
                    @(posedge CLK100MHZ);
                    if (uut.frame_tick) frame_ticks = frame_ticks + 1;
                end
            end
            begin
                @(posedge VGA_VS); t2 = $realtime;
                @(negedge VGA_VS); t3 = $realtime;
                disable count_ticks;
            end
        join
        check("VSYNC pulse = 64000 ns (2 lines)",       t2 - t1, 64000);
        check("VSYNC period = 16800000 ns (525 lines)", t3 - t1, 16800000);
        check("exactly 1 frame_tick per frame",         frame_ticks, 1);

        sample_pixel(700, 100, pix);
        check("RGB black in horizontal blanking", pix, 12'h000);
        sample_pixel(100, 500, pix);
        check("RGB black in vertical blanking",   pix, 12'h000);
        sample_pixel(540, 365, pix);
        check("HUD state strip = blue (IDLE)",    pix, 12'h36F);
        // START text: 5 letters x 48 px from x 204, y 137, font x8 ; 'S' row 0 = 01111
        sample_pixel(204+12, 137+3, pix);
        check("IDLE: 'START' text pixel is white", pix, 12'hFFF);
        sample_pixel(204+18, 137+10, pix);   // next to the 'S' top bar: shadow (4 px)
        check("IDLE: text drop shadow is black",   pix, 12'h000);
        // HUD order left -> right: Lane (x 40) | Shrink (128) | Melee (216) | Speed (304)
        sample_pixel(305, 400, pix);
        check("HUD Speed box (right-most) border = grey (off)", pix, 12'h444);
        sample_pixel(320, 200, pix);
        check_true("play area is at the top (y 200 not HUD colour)", pix != 12'h113);
        sample_pixel(20, 331, pix);
        check("separator line at y 330..333",     pix, 12'h666);

        // from here on, obstacles only move when the test says so
        force uut.frame_tick = 1'b0;

        // -----------------------------------------------------
        section("3. Inputs while IDLE / without abilities");
        press(1);
        check("BTNU without Lane Switch: lane stays MIDDLE", player_lane, MIDDLE);
        press(3);
        check("BTNR without Melee: no attack", attacking, 0);
        // switch glitch shorter than the debounce time must be ignored
        @(negedge CLK100MHZ); SW = 4'b0001;
        wait_clks(DB / 2);
        @(negedge CLK100MHZ); SW = 4'b0000;
        wait_clks(DB * 3);
        check("short switch glitch ignored (debounce)", LED, 4'b0000);

        // -----------------------------------------------------
        section("4. Ability controller (max 2, oldest replaced)");
        // abilities only react to switches while PLAYING
        set_sw(4'b0001);
        check("START screen: SW0 flip does not turn Speed on", uut.ability_led, 4'b0000);
        set_sw(4'b0000);
        check("START screen: abilities still off",  uut.ability_led, 4'b0000);
        // test the ability logic itself with 'playing' forced on
        // (scrolling is frozen: frame_tick is forced 0). The board LEDs blink
        // in IDLE, so these checks read the ability state directly.
        force uut.playing = 1'b1;
        set_sw(4'b0001);
        check("SW0 -> Speed on",                    uut.ability_led, 4'b0001);
        set_sw(4'b0011);
        check("SW1 -> Speed + Melee",               uut.ability_led, 4'b0011);
        set_sw(4'b0111);
        check("SW2 -> Shrink replaces oldest (Speed)", uut.ability_led, 4'b0110);
        check("speed_active = 0 after replace",     uut.speed_active, 0);
        check("Shrink: player size = 40",           player_size, 40);
        set_sw(4'b1111);
        check("SW3 -> Lane replaces oldest (Melee)", uut.ability_led, 4'b1100);
        set_sw(4'b1011);
        check("SW2 off -> Shrink off, Lane stays",  uut.ability_led, 4'b1000);
        check("player size back to 80",             player_size, 80);
        set_sw(4'b0011);
        check("SW3 off -> no ability",              uut.ability_led, 4'b0000);
        // switches act as toggles: SW0 is still up but Speed is off,
        // so flipping it down turns Speed ON again
        set_sw(4'b0010);
        check("flip replaced switch -> toggles ability on", uut.ability_led, 4'b0001);
        // CPU reset clears abilities
        set_sw(4'b0000);
        release uut.playing;
        @(negedge CLK100MHZ); CPU_RESETN = 0;
        wait_clks(5);
        @(negedge CLK100MHZ); CPU_RESETN = 1;
        wait_clks(5);
        check("CPU reset clears abilities", uut.ability_led, 4'b0000);

        // -----------------------------------------------------
        section("5. Start game");
        // a game only starts with all 4 switches down
        set_sw(4'b0100);                     // SW2 up
        press(0);
        check("BTNC ignored while SW2 is up",      game_state, S_IDLE);
        check("start_ok = 0 with a switch up",     uut.start_ok, 0);
        check_blink("LED2 blinks (switch still up)", 4'b0100);
        set_sw(4'b0000);
        check("LEDs steady off once switches down", LED, 4'b0000);
        press(0);
        check("BTNC -> PLAYING",          game_state, S_PLAYING);
        check("game starts with no abilities", LED, 4'b0000);
        check("playing = 1",              uut.playing, 1);
        check("time left = 180",          time_left, 180);
        check("score = 0",                score, 0);
        check("obstacle map empty",       obs == 66'd0, 1);

        // -----------------------------------------------------
        section("6. Lane switching");
        press(1);
        check("no Lane Switch: BTNU ignored",     player_lane, MIDDLE);
        set_sw(4'b1000);
        check("Lane Switch LED",                  LED, 4'b1000);
        press(1);
        check("BTNU -> UPPER",                    player_lane, UPPER);
        press(1);
        check("BTNU at UPPER stays UPPER",        player_lane, UPPER);
        press(2);
        check("BTND -> MIDDLE",                   player_lane, MIDDLE);
        press(2);
        check("BTND -> LOWER",                    player_lane, LOWER);
        press(2);
        check("BTND at LOWER stays LOWER",        player_lane, LOWER);
        press(1);
        check("BTNU -> MIDDLE",                   player_lane, MIDDLE);

        // -----------------------------------------------------
        section("7. Score and timer");
        sync_10hz;
        s0 = score; tl0 = time_left;
        repeat (10) @(posedge uut.tick_10hz);
        wait_clks(3);
        check("timer -1 s after 10 ticks",           tl0 - time_left, 1);
        repeat (10) @(posedge uut.tick_10hz);
        wait_clks(3);
        check("2.5 pts/s: 2 s (20 ticks) = +5",        score - s0, 5);
        set_sw(4'b1001);
        check("Speed + Lane LEDs",                    LED, 4'b1001);
        sync_10hz;
        s0 = score;
        repeat (10) @(posedge uut.tick_10hz);
        wait_clks(3);
        check("Speed 5 pts/s: 1 s (10 ticks) = +5",    score - s0, 5);
        set_sw(4'b1000);
        check("Speed off",                            LED, 4'b1000);

        // -----------------------------------------------------
        section("8. Obstacle scrolling and column loading");
        clear_map;
        set_col(10, SMALL, NONE, NONE);
        game_tick;
        check("1 tick: scroll += 2",                  scroll_px, 2);
        for (i = 0; i < 30; i = i + 1) game_tick;
        check("31 ticks: scroll = 62, no shift yet",  scroll_px, 62);
        check("column 10 unchanged before shift",     col(10), {SMALL, NONE, NONE});
        @(negedge CLK100MHZ);
        exp_mask = uut.obstacle_unit.new_mask;
        exp_idx  = (uut.obstacle_unit.chunk_idx == 5) ? 0 : uut.obstacle_unit.chunk_idx + 1;
        game_tick;
        c10 = col(10);
        check("32nd tick: scroll wraps to 0",         scroll_px, 0);
        check("column 10 shifted into column 9",      col(9), {SMALL, NONE, NONE});
        check("new column 10 matches chunk ROM mask",
              {c10[5:4] != 0, c10[3:2] != 0, c10[1:0] != 0}, exp_mask);
        if (exp_mask == 3'b111)
            check("FULL column is all NORMAL",        c10, 6'b01_01_01);
        check("chunk index advanced",                 uut.obstacle_unit.chunk_idx, exp_idx);
        // walk through a whole chunk: idx must wrap 5 -> 0 and pick a new chunk
        n = 0;
        for (i = 0; i < 6 * 32; i = i + 1) begin
            game_tick;
            if (scroll_px == 0 && uut.obstacle_unit.chunk_idx == 0) n = n + 1;
        end
        check_true("chunk index wraps back to 0 within 6 columns", n >= 1);
        clear_map;
        set_sw(4'b1001);
        game_tick;
        check("Speed (x1.5): scroll += 3 per tick",   scroll_px, 3);
        set_sw(4'b1000);
        clear_map;

        // difficulty levels "2-2.5-3 & 1.5speed" (time_left forced for the test)
        // fractional speeds are checked over several ticks
        force uut.obstacle_unit.time_left = 8'd121;
        clear_map; game_tick; game_tick;
        check("level 1 (time 2:01): 2 ticks = 4 px (2/tick)",    scroll_px, 4);
        force uut.obstacle_unit.time_left = 8'd120;
        clear_map; game_tick;
        check("level 2 (time 2:00): 1st tick = 2 px (2.5 -> 2 + carry)", scroll_px, 2);
        game_tick;
        check("level 2: 2 ticks = 5 px (2.5/tick)",              scroll_px, 5);
        force uut.obstacle_unit.time_left = 8'd61;
        clear_map; for (i = 0; i < 4; i = i + 1) game_tick;
        check("level 2 (time 1:01): 4 ticks = 10 px",            scroll_px, 10);
        force uut.obstacle_unit.time_left = 8'd60;
        clear_map; game_tick;
        check("level 3 (time 1:00): 3 px/tick",                  scroll_px, 3);
        set_sw(4'b1001);                     // Speed on
        clear_map; game_tick; game_tick;
        check("level 3 + Speed: 2 ticks = 9 px (4.5/tick)",      scroll_px, 9);
        force uut.obstacle_unit.time_left = 8'd90;
        clear_map; for (i = 0; i < 4; i = i + 1) game_tick;
        check("level 2 + Speed: 4 ticks = 15 px (3.75/tick)",    scroll_px, 15);
        // level 3 + Speed: 16 ticks x 4.5 = 72 px = one column (64) + 8,
        // carry survives the column shift
        clear_map; set_col(10, SMALL, NONE, NONE);
        force uut.obstacle_unit.time_left = 8'd10;
        for (i = 0; i < 16; i = i + 1) game_tick;
        check("level 3 + Speed: 16 ticks shift one column", col(9), {SMALL, NONE, NONE});
        check("scroll = 72 - 64 = 8",                 scroll_px, 8);
        release uut.obstacle_unit.time_left;
        set_sw(4'b1000);
        clear_map;

        // -----------------------------------------------------
        section("9. Pause freezes the game");
        press(0);
        check("BTNC -> PAUSED",                       game_state, S_PAUSED);
        s0 = score; tl0 = time_left;
        game_tick;
        check("scroll frozen while paused",           scroll_px, 0);
        repeat (15) @(posedge uut.tick_10hz);
        wait_clks(3);
        check("score frozen while paused",            score, s0);
        check("timer frozen while paused",            time_left, tl0);
        press(1);
        check("lane change ignored while paused",     player_lane, MIDDLE);
        set_sw(4'b1001);                     // try to turn Speed on
        check("ability switch locked while paused",   LED, 4'b1000);
        check("speed_active still 0 while paused",   uut.speed_active, 0);
        set_sw(4'b1000);                     // try to turn it back (also ignored)
        check("switching back also ignored",          LED, 4'b1000);
        set_sw(4'b0000);                     // try to turn Lane Switch off
        check("can't turn an ability OFF while paused", LED, 4'b1000);
        set_sw(4'b1000);                     // put the switch back up
        press(0);
        check("BTNC -> PLAYING again",                game_state, S_PLAYING);
        sync_10hz;
        s0 = score;
        repeat (8) @(posedge uut.tick_10hz);
        wait_clks(3);
        check("score counts again after resume (0.8 s = +2)", score - s0, 2);

        // -----------------------------------------------------
        section("10. Melee attack");
        press(3);
        check("Melee not active: BTNR ignored",       attacking, 0);
        set_sw(4'b1010);
        check("Melee + Lane LEDs",                    LED, 4'b1010);
        // player x = 100..139, melee zone reaches x < 200
        clear_map;
        set_col(3, NORMAL, NORMAL, NONE);    // x 192..231 : in range
        set_col(4, NONE,   NORMAL, NONE);    // x 256..295 : out of range
        sync_10hz;
        s0 = score;
        fork
            begin @(posedge uut.attacking); t_attack_start = cyc; end
            press(3);
        join
        check("BTNR with Melee -> attacking",          attacking, 1);
        check("NORMAL in range, same lane destroyed",  col(3) & 6'b00_11_00, 0);
        check("NORMAL in other lane NOT destroyed",    col(3) & 6'b11_00_00, 6'b01_00_00);
        check("NORMAL out of range NOT destroyed",     col(4), {NONE, NORMAL, NONE});
        check("+10 bonus for destroyed obstacle",      score - s0, 10);
        // second press while attacking must not extend the attack
        press(3);
        @(negedge uut.attacking); t_attack_end = cyc;
        check_true("attack lasts ATTACK_DURATION (not extended by 2nd press)",
                   (t_attack_end - t_attack_start >= ATTACK - 2) &&
                   (t_attack_end - t_attack_start <= ATTACK + 2));
        check("attacking = 0 after duration",          attacking, 0);
        check("explosion frame back to 0 when not attacking", uut.attack_frame, 0);
        wait_clks(10);

        // explosion animation: 4 frames spread evenly over the attack
        fork
            begin @(posedge uut.attacking); t_q = cyc; end
            press(3);
        join
        check("running_animation sees the attack",     uut.player_anim.attacking, 1);
        wait (cyc >= t_q + ATTACK/8);
        check("explosion frame 0 in 1st quarter",      uut.attack_frame, 0);
        wait (cyc >= t_q + 3*ATTACK/8);
        check("explosion frame 1 in 2nd quarter",      uut.attack_frame, 1);
        wait (cyc >= t_q + 5*ATTACK/8);
        check("explosion frame 2 in 3rd quarter",      uut.attack_frame, 2);
        wait (cyc >= t_q + 7*ATTACK/8);
        check("explosion frame 3 in 4th quarter",      uut.attack_frame, 3);
        wait (attacking == 0); wait_clks(10);

        // bonus doubles with Speed: +20 per obstacle
        clear_map;
        set_col(3, NONE, NORMAL, NONE);
        force uut.speed_active = 1'b1;      // Speed on for this check only
        sync_10hz;
        s0 = score;
        press(3);
        check("Speed: +20 bonus for destroyed obstacle", score - s0, 20);
        check("obstacle destroyed (with Speed)",        col(3), 6'b00_00_00);
        wait (attacking == 0); wait_clks(10);
        release uut.speed_active;
        wait_clks(2);

        clear_map;
        set_col(3, NONE, SMALL, NONE);
        sync_10hz; s0 = score;
        press(3);
        check("SMALL cannot be destroyed",             col(3), {NONE, SMALL, NONE});
        check("no bonus for SMALL",                    score, s0);
        wait (attacking == 0); wait_clks(10);

        set_col(3, NONE, HANGING, NONE);
        sync_10hz; s0 = score;
        press(3);
        check("HANGING cannot be destroyed",           col(3), {NONE, HANGING, NONE});
        check("no bonus for HANGING",                  score, s0);
        wait (attacking == 0); wait_clks(10);

        // turning Melee off cancels the attack
        clear_map;
        press(3);
        check("attack started",                        attacking, 1);
        set_sw(4'b1000);
        check("Melee switched off -> attack cancelled", attacking, 0);
        check("LED Lane only",                         LED, 4'b1000);

        // -----------------------------------------------------
        section("11. Collision");
        // player in MIDDLE, x 100..139; column 2 is at x 128..167
        set_col(2, NORMAL, NONE, NONE);
        wait_clks(20);
        check("obstacle in UPPER lane: no collision",  game_state, S_PLAYING);
        set_col(2, NONE, NONE, NORMAL);
        wait_clks(20);
        check("obstacle in LOWER lane: no collision",  game_state, S_PLAYING);
        clear_map;
        set_col(4, NONE, NORMAL, NONE);       // x 256..295: same lane, not touching
        wait_clks(20);
        check("same lane but not overlapping: no collision", game_state, S_PLAYING);
        clear_map;

        set_sw(4'b1100);
        check("Shrink + Lane LEDs",                    LED, 4'b1100);
        set_col(2, NONE, HANGING, NONE);
        wait_clks(20);
        check("shrunk player passes under HANGING",    game_state, S_PLAYING);
        s0 = score;
        set_sw(4'b1000);                     // un-shrink under the hanging obstacle
        wait_clks(5);
        check("normal size hits HANGING -> GAME OVER", game_state, S_OVER);
        check("high score saved at game over",         high_score, score);
        hi_prev = high_score;
        s0 = score;
        repeat (5) @(posedge uut.tick_10hz);
        wait_clks(3);
        check("score frozen after game over",          score, s0);
        press(1);
        check("lane change ignored after game over",   player_lane, MIDDLE);
        // switches are locked on the GAME OVER screen: HUD stays as it was
        set_sw(4'b1010);                     // flip SW1 (Melee) up
        check("GAME OVER: SW1 flip does not turn Melee on", uut.ability_led, 4'b1000);
        sample_pixel(217, 400, pix);
        check("GAME OVER: Melee box stays grey",       pix, 12'h444);
        set_sw(4'b0000);                     // flip SW3 (Lane) down too
        check("GAME OVER: SW3 flip does not turn Lane off", uut.ability_led, 4'b1000);
        sample_pixel(41, 400, pix);
        check("GAME OVER: Lane box stays magenta",     pix, 12'hE4F);
        set_sw(4'b1000);                     // back to SW3 up for section 12

        check("crash: won = 0",                        uut.won, 0);
        sample_pixel(540, 365, pix);
        check("crash: state strip red",                pix, 12'hF22);
        sample_pixel(600, 50, pix);
        check_true("crash: play area red tint (R high, G low)", pix[11] && !pix[7]);

        // -----------------------------------------------------
        section("12. Restart after game over (2 presses)");
        // 1st BTNC: GAME OVER -> fresh START screen (works even with SW3 up)
        press(0);
        check("1st BTNC -> START screen (IDLE)",       game_state, S_IDLE);
        check("START screen: score reset to 0",        score, 0);
        check("START screen: timer back to 180",       time_left, 180);
        check("START screen: obstacle map cleared",    obs == 66'd0, 1);
        check("START screen: high score kept",         high_score, hi_prev);
        check("START screen: abilities off",           uut.ability_led, 4'b0000);
        check("START screen: player in MIDDLE lane",   player_lane, MIDDLE);
        sample_pixel(204+12, 137+3, pix);
        check("START screen shows 'START' text",       pix, 12'hFFF);
        // SW3 (Lane Switch) is still up: the run can't start, LED3 blinks
        press(0);
        check("start ignored while SW3 is up",         game_state, S_IDLE);
        check_blink("LED3 blinks on START screen (SW3 up)", 4'b1000);
        set_sw(4'b0000);
        check("START screen: SW3 flip down leaves abilities off", uut.ability_led, 4'b0000);
        press(0);
        check("2nd BTNC -> PLAYING (new game)",        game_state, S_PLAYING);
        check("score 0 at start",                      score, 0);
        check("timer 180 at start",                    time_left, 180);
        check("obstacle map cleared",                  obs == 66'd0, 1);
        check("high score kept",                       high_score, hi_prev);
        check("abilities all off after restart",       LED, 4'b0000);
        wait_clks(50);
        check("no instant collision after restart",    game_state, S_PLAYING);

        // die in the UPPER lane, then restart: back in the MIDDLE lane
        set_sw(4'b1000);                     // Lane Switch on
        check("flip up after restart turns ability on", LED, 4'b1000);
        press(1);
        check("moved to UPPER lane",                   player_lane, UPPER);
        set_sw(4'b1100);                     // shrink on
        set_col(2, SMALL, NONE, NONE);
        wait_clks(5);
        check("SMALL hits even when shrunk -> GAME OVER", game_state, S_OVER);
        check("died in the UPPER lane",                player_lane, UPPER);
        check_true("lower score did not replace high score",
                   (score < hi_prev) && (high_score == hi_prev));
        set_sw(4'b0000);                     // all switches down for the next start

        // -----------------------------------------------------
        section("13. Score limit and time up");
        press(0);
        check("1st BTNC -> START screen",              game_state, S_IDLE);
        check("START screen: player back in MIDDLE lane", player_lane, MIDDLE);
        press(0);
        check("new game",                              game_state, S_PLAYING);
        check("restart puts the player in the MIDDLE lane", player_lane, MIDDLE);
        check("restart: abilities off",                LED, 4'b0000);
        set_sw(4'b1001);                     // Speed (+2)
        sync_10hz;
        @(negedge CLK100MHZ); uut.score_unit.score = 14'd9998;
        repeat (2) @(posedge uut.tick_10hz); wait_clks(3);
        check("score saturates at 9999",               score, 9999);
        repeat (2) @(posedge uut.tick_10hz); wait_clks(3);
        check("score stays at 9999",                   score, 9999);
        set_sw(4'b1000);
        check("time_up = 0 while time left",           uut.time_up, 0);
        @(negedge CLK100MHZ);
        uut.timer_unit.time_left = 8'd1;
        uut.timer_unit.sub       = 4'd0;
        repeat (10) @(posedge uut.tick_10hz);
        wait_clks(5);
        check("timer reaches 0",                       time_left, 0);
        check("time_up = 1",                           uut.time_up, 1);
        check("time up -> GAME OVER",                  game_state, S_OVER);
        check("time up: won = 1",                      uut.won, 1);
        check("high score = 9999",                     high_score, 9999);

        // -----------------------------------------------------
        section("14. Seven-segment display");
        // GAME OVER: score is frozen, so we can write test values
        @(negedge CLK100MHZ);
        uut.score_unit.score    = 14'd1234;
        uut.high_score_unit.hi  = 14'd5678;
        // AN7..AN4 = score 1 2 3 4, AN3..AN0 = high score 5 6 7 8
        exp_digit[7] = 1; exp_digit[6] = 2; exp_digit[5] = 3; exp_digit[4] = 4;
        exp_digit[3] = 5; exp_digit[2] = 6; exp_digit[1] = 7; exp_digit[0] = 8;
        seen_digits = 0; seg_errors = 0;
        for (i = 0; i < 16; i = i + 1) begin
            @(posedge uut.tick_1khz); wait_clks(3);
            for (n = 0; n < 8; n = n + 1)
                if (AN == ~(8'b1 << n)) begin
                    seen_digits[n] = 1'b1;
                    if (seg_to_digit(SEG) != exp_digit[n]) begin
                        seg_errors = seg_errors + 1;
                        $display("        digit %0d shows %0d, expected %0d", n, seg_to_digit(SEG), exp_digit[n]);
                    end
                end
        end
        check("all 8 digits are scanned",              seen_digits, 8'hFF);
        check("digits show score 1234 / high 5678",    seg_errors, 0);
        check("only one anode on at a time",           (AN == 8'hFE) || (AN == 8'hFD) || (AN == 8'hFB) || (AN == 8'hF7) ||
                                                       (AN == 8'hEF) || (AN == 8'hDF) || (AN == 8'hBF) || (AN == 8'h7F), 1);
        check("decimal point off",                     DP, 1);

        // -----------------------------------------------------
        section("15. Renderer (colours on the VGA pins)");
        sample_pixel(540, 365, pix);
        check("state strip green (GAME OVER, survived)", pix, 12'h2E2);
        sample_pixel(600, 50, pix);
        check_true("survived: play area green tint (G high, R low)", pix[7] && !pix[11]);
        // GAME OVER text: 9 letters from x 108 ; 'G' row 0 = 01110
        sample_pixel(108+12, 137+3, pix);
        check("GAME OVER: 'GAME OVER' text pixel is white", pix, 12'hFFF);
        // only Lane Switch is on -> "1" above the Lane box (x 40): digit at x 62, y 343
        sample_pixel(40+22+9, 343+1, pix);   // '1' row 0 = 00100
        check("order '1' above Lane box (only ability)", pix, 12'hE4F);
        sample_pixel(41, 400, pix);
        check("Lane Switch box (left-most) border magenta (on)", pix, 12'hE4F);
        sample_pixel(56, 445, pix);
        check("Lane Switch on-strip magenta",          pix, 12'hE4F);
        sample_pixel(217, 400, pix);
        check("Melee box (3rd) border grey (off)",     pix, 12'h444);
        // icons come from ability_icons.mem: icon k pixel (c,r) at (k*48+r)*48+c,
        // drawn at box x + 8, y 383
        spw = uut.renderer_unit.icon_rom.mem[(3*48+24)*48 + 24];
        check_true("ender pearl icon pixel (24,24) is opaque", spw[12]);
        sample_pixel(40+8+24, 383+24, pix);
        check("Lane icon = ender pearl, full colour when on", pix, spw[11:0]);
        spw = uut.renderer_unit.icon_rom.mem[(1*48+20)*48 + 10];
        sample_pixel(216+8+10, 383+20, pix);
        check("Melee icon dimmed when off", pix,
              spw[12] ? {1'b0, spw[11:9], 1'b0, spw[7:5], 1'b0, spw[3:1]} : 12'h223);

        set_sw(4'b0000);                     // switches down before a new game
        press(0);                            // -> START screen
        check("won cleared on START screen",           uut.won, 0);
        sample_pixel(540, 365, pix);
        check("state strip blue (START screen)",       pix, 12'h36F);
        press(0);                            // new game
        check("new game",                              game_state, S_PLAYING);
        sample_pixel(540, 365, pix);
        check("state strip green (PLAYING)",           pix, 12'h3C3);
        // the timer is already counting (sim seconds are short): compare with time_left
        @(negedge CLK100MHZ); @(negedge CLK100MHZ);
        check("timer digits = M:SS of time_left",
              {uut.renderer_unit.d_min, uut.renderer_unit.d_ten, uut.renderer_unit.d_one},
              ((uut.time_left / 60) << 8) | (((uut.time_left % 60) / 10) << 4) | (uut.time_left % 10));
        check("minutes digit = 2 (2:xx)",              uut.renderer_unit.d_min, 2);
        // '2' row 0 = 01110 ; ':' row 1 = 01100 ; font x4 at (494, 395)
        sample_pixel(494+5, 395+1, pix);
        check("timer '2' top pixel green (time > 60 s)", pix, 12'h3D3);
        sample_pixel(494+1, 395+1, pix);
        check("timer '2' corner shows HUD background",   pix, 12'h113);
        sample_pixel(494+24+5, 395+5, pix);
        check("timer colon drawn",                     pix, 12'h3D3);
        sample_pixel(108+12, 137+3, pix);
        check_true("PLAYING: no 'GAME OVER' text",     pix != 12'hFFF);
        sample_pixel(204+12, 137+3, pix);
        check_true("PLAYING: no 'START' text",         pix != 12'hFFF);

        // order numbers above the ability boxes (x 40 Lane, 216 Melee, 304 Speed)
        sample_pixel(40+22+9, 343+1, pix);
        check("new game: no order number",             pix, 12'h113);
        set_sw(4'b1000);                     // Lane on  -> Lane = 1
        sample_pixel(40+22+9, 343+1, pix);
        check("Lane turned on first -> '1'",           pix, 12'hE4F);
        set_sw(4'b1010);                     // Melee on -> Melee = 2
        sample_pixel(216+22+5, 343+1, pix);  // '2' row 0 = 01110
        check("Melee turned on second -> '2'",         pix, 12'hF44);
        set_sw(4'b1011);                     // Speed on -> replaces Lane (the '1')
        sample_pixel(40+22+9, 343+1, pix);
        check("replaced Lane loses its number",        pix, 12'h113);
        sample_pixel(216+22+9, 343+1, pix);
        check("Melee moves up to '1'",                 pix, 12'hF44);
        sample_pixel(304+22+5, 343+1, pix);
        check("Speed is the new '2'",                  pix, 12'h0EF);
        sample_pixel(216+22+5, 343+1, pix);  // '1' row 0 col 1 is off
        check("Melee digit is now '1' (not '2')",      pix, 12'h113);

        clear_map;
        set_col(5, NONE, NORMAL, NONE);      // x 320..359, middle lane y 110..214
        // sprite row = ly - 5, column = x - 320
        spw = uut.renderer_unit.normal_rom.mem[(160-110-5)*40 + 20];
        check_true("Normal_Obstacle.mem pixel (20,45) is opaque", spw[12]);
        sample_pixel(340, 160, pix);
        check("NORMAL obstacle = Normal_Obstacle.mem pixel", pix, spw[11:0]);
        // transparent corner of the sprite shows the background
        spw = uut.renderer_unit.normal_rom.mem[(120-110-5)*40 + 0];
        check_true("Normal_Obstacle.mem pixel (0,5) is transparent", !spw[12]);
        sample_pixel(320, 120, pix);
        bgw = uut.renderer_unit.bg_rom.mem[(120/4)*160 + 320/4];
        check("transparent sprite pixel shows background", pix, bgw[11:0]);
        sample_pixel(380, 130, pix);
        bgw = uut.renderer_unit.bg_rom.mem[(130/4)*160 + 380/4];
        check("gap between columns shows background picture", pix, bgw[11:0]);
        bgw = uut.renderer_unit.bg_rom.mem[(320/4)*160 + 20/4];
        sample_pixel(20, 320, pix);
        check("background picture in lower lane", pix, bgw[11:0]);
        set_col(5, NONE, NONE, HANGING);     // lower lane top y 220..249
        // 60 px sprite centred on the 40 px slot: sprite x = screen x - 310
        spw = uut.renderer_unit.ceiling_rom.mem[(230-220)*60 + 30];
        sample_pixel(340, 230, pix);
        check_true("Ceiling_Enemy.mem pixel (30,10) is opaque", spw[12]);
        check("HANGING obstacle = Ceiling_Enemy.mem pixel", pix, spw[11:0]);
        spw = uut.renderer_unit.ceiling_rom.mem[(230-220)*60 + 5];
        sample_pixel(315, 230, pix);
        check("HANGING sprite overhangs 10 px left of hitbox", pix,
              spw[12] ? spw[11:0] : uut.renderer_unit.bg_rom.mem[(230/4)*160 + 315/4][11:0]);
        set_col(5, SMALL, NONE, NONE);       // upper lane floor y 75..104
        // 50 px sprite: sprite x = screen x - 315, row = ly - 75
        spw = uut.renderer_unit.small_rom.mem[(90-75)*50 + 25];
        sample_pixel(340, 90, pix);
        check_true("Small_Obstacle.mem pixel (25,15) is opaque", spw[12]);
        check("SMALL obstacle = Small_Obstacle.mem pixel", pix, spw[11:0]);
        sample_pixel(120, 180, pix);
        check_true("player sprite drawn at x=120,y=180 (middle lane)",
                   (pix != uut.renderer_unit.bg_rom.mem[(180/4)*160 + 120/4][11:0]) && (pix != 12'h000));

        press(0);                            // pause
        check("paused",                                game_state, S_PAUSED);
        sample_pixel(540, 365, pix);
        check("state strip yellow (PAUSED)",           pix, 12'hFC3);
        // PAUSE text from x 204 ; 'P' row 0 = 11110
        sample_pixel(204+3, 137+3, pix);
        check("PAUSED: 'PAUSE' text pixel is white",   pix, 12'hFFF);
        sample_pixel(340, 90, pix);
        check("play field dimmed when paused",         pix,
              {1'b0, spw[11:9], 1'b0, spw[7:5], 1'b0, spw[3:1]});
        press(0);
        clear_map;

        // -----------------------------------------------------
        section("16. CPU reset in the middle of a game");
        set_sw(4'b0000);
        @(negedge CLK100MHZ); CPU_RESETN = 0;
        wait_clks(5);
        @(negedge CLK100MHZ); CPU_RESETN = 1;
        wait_clks(5);
        check("state = IDLE",        game_state, S_IDLE);
        check("score = 0",           score, 0);
        check("high score cleared",  high_score, 0);
        check("lane = MIDDLE",       player_lane, MIDDLE);
        check("LEDs off",            LED, 4'b0000);

        release uut.frame_tick;

        // -----------------------------------------------------
        $display("\n==============================================");
        $display("  RESULT: %0d passed, %0d failed", pass_count, fail_count);
        if (fail_count == 0) $display("  ALL TESTS PASSED");
        $display("==============================================\n");
        $finish;
    end

    // safety net
    initial begin
        #1_000_000_000;
        $display("TIMEOUT");
        $finish;
    end

endmodule
