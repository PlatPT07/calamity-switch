`timescale 1ns / 1ps

module score_controller_tb;

    reg clk;
    reg rst;
    reg clear;
    reg playing;
    reg speed_active;
    reg bonus_pulse;

    wire tick_10hz;
    wire tick_1khz;
    wire [7:0] time_left;
    wire time_up;
    wire [13:0] score;
    wire [13:0] high_score;

    // Tick Generator
    tick_gen #(
        .CLK_HZ(100) // adjust after test
    ) u_tick (
        .clk(clk),
        .rst(rst),
        .tick_10hz(tick_10hz),
        .tick_1khz(tick_1khz)
    );

    // Game Timer
    game_timer #(
        .GAME_SECONDS(3) // adjust after test
    ) u_timer (
        .clk(clk),
        .rst(rst),
        .clear(clear),
        .playing(playing),
        .tick_10hz(tick_10hz),
        .time_left(time_left),
        .time_up(time_up)
    );

    // Score Counter
    score_counter u_score (
        .clk(clk),
        .rst(rst),
        .clear(clear),
        .playing(playing),
        .tick_10hz(tick_10hz),
        .speed_active(speed_active),
        .bonus_pulse(bonus_pulse),
        .score(score)
    );

    // High Score
    hi_score u_hi (
        .clk(clk),
        .rst(rst),
        .game_over(time_up),
        .score(score),
        .hi(high_score)
    );

    // Clock
    always #5 clk = ~clk;

    initial begin
        clk = 0;
        rst = 1;
        clear = 0;
        playing = 0;
        speed_active = 0;
        bonus_pulse = 0;

        // Reset
        #20;
        rst = 0;
        #20;
        $display("Initial Timer: %d", time_left);
        $display("Initial Score: %d", score);

        // Normal scoring
        playing = 1;
        #1000;
        $display("Normal Score: %d", score);

        // Speed ability
        speed_active = 1;
        #1000;
        $display("Speed Score: %d", score);

        // Bonus points
        speed_active = 0;
        bonus_pulse = 1;
        #10;
        bonus_pulse = 0;
        #20;
        $display("Score after Bonus: %d", score);

        // Pause
        playing = 0;
        #500;
        $display("Timer while Paused: %d", time_left);

        // Resume and wait for timer to finish
        playing = 1;
        #4000;
        $display("Timer after Countdown: %d", time_left);
        $display("Time Up: %b", time_up);
        $display("High Score: %d", high_score);

        // New game reset
        clear = 1;
        #10;
        clear = 0;
        playing = 0;
        #20;
        $display("Timer after New Game: %d", time_left);
        $display("Score after New Game: %d", score);

        $finish;
    end

endmodule