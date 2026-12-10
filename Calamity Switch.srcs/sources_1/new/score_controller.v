`timescale 1ns / 1ps
//------------------------------------------------------------------------------
 // Clock-enable generator (one-clock-wide pulses, no derived clocks)
 //------------------------------------------------------------------------------
 module tick_gen #(
     parameter CLK_HZ = 100_000_000
 )(
     input  wire clk,
     input  wire rst,
     output reg  tick_10hz,
     output reg  tick_1khz
 );

     localparam DIV_10HZ = CLK_HZ / 10   - 1;
     localparam DIV_1KHZ = CLK_HZ / 1000 - 1;

     reg [23:0] cnt_10hz;
     reg [16:0] cnt_1khz;

     always @(posedge clk) begin
         if (rst) begin
             cnt_10hz  <= 0;
             cnt_1khz  <= 0;
             tick_10hz <= 1'b0;
             tick_1khz <= 1'b0;
         end else begin
             // 10 Hz
             if (cnt_10hz == DIV_10HZ) begin
                 cnt_10hz  <= 0;
                 tick_10hz <= 1'b1;
             end else begin
                 cnt_10hz  <= cnt_10hz + 1'b1;
                 tick_10hz <= 1'b0;
             end

             // 1 kHz
             if (cnt_1khz == DIV_1KHZ) begin
                 cnt_1khz  <= 0;
                 tick_1khz <= 1'b1;
             end else begin
                 cnt_1khz  <= cnt_1khz + 1'b1;
                 tick_1khz <= 1'b0;
             end
         end
     end

 endmodule
 
 //------------------------------------------------------------------------------
 // Game timer: counts down GAME_SECONDS, only while playing (pause freezes it)
 // Uses the 10 Hz tick, so a pause never leaves a "partial second" error.
 //------------------------------------------------------------------------------
 module game_timer #(
     parameter GAME_SECONDS = 180
 )(
     input  wire       clk,
     input  wire       rst,
     input  wire       clear,       // new_game
     input  wire       playing,
     input  wire       tick_10hz,
     output reg  [7:0] time_left,   // seconds remaining (for VGA / debug)
     output wire       time_up
 );

     reg [3:0] sub;                 // counts 10 ticks = 1 second

     assign time_up = (time_left == 8'd0);

     always @(posedge clk) begin
         if (rst || clear) begin
             time_left <= GAME_SECONDS;
             sub       <= 4'd0;
         end else if (playing && tick_10hz) begin
             if (sub == 4'd9) begin
                 sub <= 4'd0;
                 if (time_left != 8'd0)
                     time_left <= time_left - 1'b1;
             end else begin
                 sub <= sub + 1'b1;
             end
         end
     end

 endmodule
 
 //------------------------------------------------------------------------------
 // Score counter
 //   - distance score: +1 every 0.4 s = 2.5 pts/s
 //                     +1 every 0.2 s = 5 pts/s when Speed ability is active
 //   - bonus_pulse   : +BONUS_POINTS per obstacle destroyed (x2 with Speed)
 //   - stops counting when not playing, saturates at 9999
 //------------------------------------------------------------------------------
 module score_counter #(
     parameter BONUS_POINTS = 10       // 20 when Speed is active
 )(
     input  wire        clk,
     input  wire        rst,
     input  wire        clear,        // new_game
     input  wire        playing,
     input  wire        tick_10hz,
     input  wire        speed_active, // Speed ability on
     input  wire        bonus_pulse,  // 1-clock pulse from shooting/obstacle logic
     output reg  [13:0] score
 );

     // counts 10 Hz ticks 0..3 while playing; pause keeps the phase
    //   normal: +1 on every 4th tick (0.4 s), Speed: +1 on every 2nd tick (0.2 s)
     reg [1:0] phase;
     wire score_step = playing && tick_10hz &&
                      (speed_active ? phase[0] : (phase == 2'd3));

     wire [14:0] add_base  = score_step ? 15'd1 : 15'd0;
     wire [14:0] add_bonus = (playing && bonus_pulse)
                             ? (speed_active ? 2*BONUS_POINTS : BONUS_POINTS) : 15'd0;
     wire [14:0] next_sum  = {1'b0, score} + add_base + add_bonus;

     always @(posedge clk) begin
         if (rst || clear) begin
             score <= 14'd0;
             phase <= 2'd0;
         end else begin
             if (playing && tick_10hz)
                 phase <= phase + 2'd1;
             if (next_sum > 15'd9999)
                 score <= 14'd9999;
             else
                 score <= next_sum[13:0];
         end
     end

 endmodule
 
 //------------------------------------------------------------------------------
 // High score: saved once the game is over (kept until the board is reprogrammed)
 //------------------------------------------------------------------------------
 module hi_score (
     input  wire        clk,
     input  wire        rst,
     input  wire        game_over,    // state == GAME_OVER
     input  wire [13:0] score,
     output reg  [13:0] hi
 );

     always @(posedge clk) begin
         if (rst)
             hi <= 14'd0;
         else if (game_over && (score > hi))
             hi <= score;
     end

 endmodule