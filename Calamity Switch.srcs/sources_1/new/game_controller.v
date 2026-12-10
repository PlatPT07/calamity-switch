`timescale 1ns / 1ps
module game_controller (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       btn_start,   // 1-clock pulse from debounced BTNC
    input  wire       start_ok,    // 1 = all ability switches are down (needed to start a game)
    input  wire       collision,   // from Collision Detector
    input  wire       time_up,     // from game_timer
    output reg  [1:0] state,
    output wire       playing,
    output wire       new_game,    // pulse: a run starts (START screen -> PLAYING)
    output wire       to_start,    // pulse: GAME OVER -> back to a fresh START screen
    output wire       round_clear, // pulse: clear score/timer/obstacles/abilities/lane
    output wire       end_game,    // pulse: game just ended
    output reg        won          // 1 = the last game ended because time ran out (survived)
);

    // Game FSM
    //   IDLE      : START screen                  (BTNC + all switches down -> PLAYING)
    //   PLAYING   : game running                  (BTNC -> PAUSED, collision/time_up -> GAME_OVER)
    //   PAUSED    : frozen                        (BTNC -> PLAYING)
    //   GAME_OVER : score stopped, hi-score saved (BTNC -> IDLE, a fresh START screen)
    // So after a game: BTNC once -> START screen, BTNC again -> new run.

    localparam [1:0] S_IDLE      = 2'd0,
                     S_PLAYING   = 2'd1,
                     S_PAUSED    = 2'd2,
                     S_GAME_OVER = 2'd3;

    assign playing     = (state == S_PLAYING);
    assign end_game    = (state == S_PLAYING) && (collision || time_up);
    assign new_game    = (state == S_IDLE) && btn_start && start_ok;
    assign to_start    = (state == S_GAME_OVER) && btn_start;
    // clear when going back to the START screen (it looks like power-on)
    // and again when the run starts
    assign round_clear = new_game || to_start;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= S_IDLE;
            won   <= 1'b0;
        end
        else begin
            case (state)
                S_IDLE:
                    if (new_game) begin
                        state <= S_PLAYING;
                        won   <= 1'b0;
                    end

                S_PLAYING:
                    if (collision) begin           // death has priority
                        state <= S_GAME_OVER;
                        won   <= 1'b0;
                    end
                    else if (time_up) begin        // survived the whole 3 minutes
                        state <= S_GAME_OVER;
                        won   <= 1'b1;
                    end
                    else if (btn_start)
                        state <= S_PAUSED;

                S_PAUSED:
                    if (btn_start)
                        state <= S_PLAYING;

                S_GAME_OVER:
                    if (to_start) begin
                        state <= S_IDLE;
                        won   <= 1'b0;
                    end

                default:
                    state <= S_IDLE;
            endcase
        end
    end

endmodule
