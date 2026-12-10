`timescale 1ns / 1ps
// Running animation
// Chain: sprite_rom (stores picture) -> sprite_create (screen pos -> pixel number)
//        -> animation_layer (one full set of sheets) -> running_animation (normal + shrink).
//
// Timing: vga_sync holds px/py for 4 clocks per pixel. Inside animation_layer:
//   clk 1: address + in_box registered
//   clk 2: ROM data out (in_box delayed to match)
//   clk 3: game_renderer registers the final colour
//   clk 4: vga_out drives the pins (on pix_en)

//File/animation load from the .mem file in PC
//Read Only memory
module sprite_rom #(                       // stores a picture from a .mem file
    parameter H = 80, W = 40,
    parameter FILE = "player.mem"
)(
    input                      clk,
    input  [$clog2(W*H)-1:0]   addr,       // pixel number
    output reg [12:0]          data        // {opaque, R, G, B}
);
    (* rom_style = "block" *) reg [12:0] mem [0:W*H-1];
    initial $readmemh(FILE, mem);
    always @(posedge clk) data <= mem[addr];   // answer arrives 1 clock later
endmodule


// For the current screen pixel (px,py) and a sprite with top-left (sx,sy):
// is the pixel in_box the sprite, and which pixel number of the picture is it?
module sprite_create #(
    parameter H = 80, W = 40, SHIFT = 1
)(
    input  signed [10:0]       px, py,     // screen position being drawn
    input  signed [10:0]       sx, sy,     // sprite top-left on screen
    output                     in_box,
    output [$clog2(W*H)-1:0]   addr
);
    wire signed [10:0] dx = px - sx;
    wire signed [10:0] dy = py - sy;
    assign in_box = (dx >= 0) && (dy >= 0) &&
                    (dx < (W << SHIFT)) && (dy < (H << SHIFT));
    wire [10:0] ux = dx >>> SHIFT;
    wire [10:0] uy = dy >>> SHIFT;
    assign addr = uy * W + ux;
endmodule


// ONE complete set of sheets (base player + speed, melee, tp overlays) at one size.
module animation_layer #(
    parameter H = 80, W = 40,
    parameter SHIFT = 0,
    parameter BASE_FILE  = "baserunning.mem",
    parameter BOOT_FILE  = "speed.mem",
    parameter MELEE_FILE = "melee.mem",
    parameter TP_FILE    = "tp.mem"
)(
    input                 clk,
    input  [1:0]          frame_index,
    input  [3:0]          abilities,
    input  signed [10:0]  px, py,
    input  signed [10:0]  player_x,
    input  signed [10:0]  feet_y,          // Y level on screen (floor row), NOT lane number
    output reg [12:0]     pixel_out
);
    localparam FRAME_PIXELS = W * H;
    localparam ADDR_BITS    = $clog2(W * H * 4);

    // sprite top = floor - sprite height on screen
    wire signed [10:0] sprite_y = feet_y - (H << SHIFT);

    wire                     in_box;
    wire [$clog2(W*H)-1:0]   frame_addr;
    sprite_create #(.W(W), .H(H), .SHIFT(SHIFT)) draw (
        .px(px), .py(py), .sx(player_x), .sy(sprite_y),
        .in_box(in_box), .addr(frame_addr)
    );

    // stage 1: register the address (keeps the 100 MHz path short)
    reg [ADDR_BITS-1:0] addr_q;
    reg                 in_box_q, in_box_d;
    always @(posedge clk) begin
        addr_q   <= frame_index * FRAME_PIXELS + frame_addr;
        in_box_q <= in_box;
        in_box_d <= in_box_q;              // stage 2: matches ROM latency
    end

    wire [12:0] base_p, boot_p, melee_p, tp_p;
    sprite_rom #(.W(W), .H(H*4), .FILE(BASE_FILE))  rom_base  (.clk(clk), .addr(addr_q), .data(base_p));
    sprite_rom #(.W(W), .H(H*4), .FILE(BOOT_FILE))  rom_boot  (.clk(clk), .addr(addr_q), .data(boot_p));
    sprite_rom #(.W(W), .H(H*4), .FILE(MELEE_FILE)) rom_melee (.clk(clk), .addr(addr_q), .data(melee_p));
    sprite_rom #(.W(W), .H(H*4), .FILE(TP_FILE))    rom_tp    (.clk(clk), .addr(addr_q), .data(tp_p));

    // player first, then items on top (later lines win)
    always @* begin
        pixel_out = 13'd0;                  // transparent
        if (in_box_d) begin
            if (base_p[12])                  pixel_out = base_p;
            if (abilities[0] && boot_p[12])  pixel_out = boot_p;
            if (abilities[1] && melee_p[12]) pixel_out = melee_p;
            if (abilities[3] && tp_p[12])    pixel_out = tp_p;
        end
    end
endmodule


// ONE sprite sheet (FRAMES pictures of W x H) with the same 2-clock pipeline
// as animation_layer. Used for the melee explosion animation.
module single_sprite #(
    parameter H = 100, W = 60,
    parameter FRAMES = 4,
    parameter FILE = "meleeActivate.mem"
)(
    input                 clk,
    input  [1:0]          frame_index,
    input  signed [10:0]  px, py,
    input  signed [10:0]  sx, sy,          // sprite top-left on screen
    output [12:0]         pixel_out        // {opaque, R, G, B}, 0 = transparent
);
    localparam FRAME_PIXELS = W * H;
    localparam ADDR_BITS    = $clog2(W * H * FRAMES);

    wire                     in_box;
    wire [$clog2(W*H)-1:0]   frame_addr;
    sprite_create #(.W(W), .H(H), .SHIFT(0)) draw (
        .px(px), .py(py), .sx(sx), .sy(sy),
        .in_box(in_box), .addr(frame_addr)
    );

    reg [ADDR_BITS-1:0] addr_q;
    reg                 in_box_q, in_box_d;
    always @(posedge clk) begin
        addr_q   <= frame_index * FRAME_PIXELS + frame_addr;
        in_box_q <= in_box;
        in_box_d <= in_box_q;
    end

    wire [12:0] p;
    sprite_rom #(.W(W), .H(H*FRAMES), .FILE(FILE)) rom (.clk(clk), .addr(addr_q), .data(p));

    assign pixel_out = (in_box_d && p[12]) ? p : 13'd0;
endmodule


//Running animation code
// abilities = {lane_switch, shrink, melee, speed}
module running_animation #(
    //standard sprite (40 wide x 80 tall, 4 frames per sheet)
    parameter H = 80, W = 40,
    parameter SHIFT = 0,

    //shrink sprite (50 wide x 80 tall, character drawn in the bottom half)
    parameter CH = 80, CW = 50,
    parameter CSHIFT = 0,

    //loading .mem (normal)
    parameter runninganim = "baserunning.mem",
    parameter bootanim    = "speed.mem",
    parameter meleeanim   = "melee.mem",
    parameter tpanim      = "tp.mem",

    //loading .mem (shrink) - must match the file names added to Vivado
    parameter crouchanim      = "baseshrink.mem",
    parameter crouchbootanim  = "shrinkspeed.mem",
    parameter crouchmeleeanim = "shrinkmelee.mem",
    parameter crouchtpanim    = "shrinktp.mem",

    //melee explosion (60 wide x 100 tall, 4 frames), shown while attacking
    parameter MH = 100, MW = 60,
    parameter MXOFF = 10,                   // sheet is 10 px left of player_x so the body lines up
    parameter meleeattack       = "meleeActivate.mem",
    parameter crouchmeleeattack = "crouchmeleeActivate.mem"
)(
    input                 clk,
    input                 rst_n,
    input                 frame_tick,      // 1-clock pulse once per VGA frame
    input                 game_status,     // 1 = running, 0 = paused
    input  [3:0]          abilities,
    input  signed [10:0]  px, py,          // current VGA pixel
    input  signed [10:0]  player_x,        // left edge of the player
    input  signed [10:0]  feet_y,          // floor row of the current lane
    input                 attacking,       // melee attack in progress
    input  [1:0]          attack_frame,    // 0..3, from player_controller

    output [12:0]         pixel_out        // {opaque, R, G, B}
);
    wire SPEED  = abilities[0];            // abilities[0] on -> SPEED = 1
    wire CROUCH = abilities[2];

    reg [1:0] frame_index;
    reg [2:0] tick;

    // change picture every 8 frame_ticks, or every 4 when SPEED is on
    wire SpeedCheck = SPEED ? (tick[1:0] == 2'd3) : (tick == 3'd7);

    always @(posedge clk) begin
        if (!rst_n) begin
            frame_index <= 2'd0;
            tick        <= 3'd0;
        end else if (game_status && frame_tick) begin
            tick <= tick + 3'd1;
            if (SpeedCheck) begin
                if (frame_index == 2'd3) frame_index <= 2'd0;
                else                     frame_index <= frame_index + 2'd1;
            end
        end
    end

    //Load animation
    wire [12:0] normalAnim, crouchAnim;

    animation_layer #(.W(W), .H(H), .SHIFT(SHIFT),
        .BASE_FILE(runninganim), .BOOT_FILE(bootanim), .MELEE_FILE(meleeanim), .TP_FILE(tpanim)
    ) normal_set (
        .clk(clk), .frame_index(frame_index), .abilities(abilities),
        .px(px), .py(py), .player_x(player_x), .feet_y(feet_y),
        .pixel_out(normalAnim)
    );

    animation_layer #(.W(CW), .H(CH), .SHIFT(CSHIFT),
        .BASE_FILE(crouchanim), .BOOT_FILE(crouchbootanim), .MELEE_FILE(crouchmeleeanim), .TP_FILE(crouchtpanim)
    ) crouch_set (
        .clk(clk), .frame_index(frame_index), .abilities(abilities),
        .px(px), .py(py), .player_x(player_x), .feet_y(feet_y),
        .pixel_out(crouchAnim)
    );

    // Melee explosion (replaces the running sprite while attacking)
    wire signed [10:0] melee_x = player_x - MXOFF;
    wire signed [10:0] melee_y = feet_y - MH;
    wire [12:0] meleeAnim, crouchMeleeAnim;

    single_sprite #(.W(MW), .H(MH), .FRAMES(4), .FILE(meleeattack)) melee_set (
        .clk(clk), .frame_index(attack_frame),
        .px(px), .py(py), .sx(melee_x), .sy(melee_y),
        .pixel_out(meleeAnim)
    );

    single_sprite #(.W(MW), .H(MH), .FRAMES(4), .FILE(crouchmeleeattack)) crouch_melee_set (
        .clk(clk), .frame_index(attack_frame),
        .px(px), .py(py), .sx(melee_x), .sy(melee_y),
        .pixel_out(crouchMeleeAnim)
    );

    assign pixel_out = attacking ? (CROUCH ? crouchMeleeAnim : meleeAnim)
                                 : (CROUCH ? crouchAnim      : normalAnim);
endmodule
