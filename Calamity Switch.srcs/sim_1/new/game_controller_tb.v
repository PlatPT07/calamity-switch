`timescale 1ns / 1ps

module game_controller_tb;

    reg clk;
    reg rst_n;
    reg btn_start;
    reg collision;
    reg time_up;

    wire [1:0] state;
    wire playing;
    wire new_game;
    wire end_game;

    // Game Controller
    game_controller uut (
        .clk(clk),
        .rst_n(rst_n),
        .btn_start(btn_start),
        .collision(collision),
        .time_up(time_up),
        .state(state),
        .playing(playing),
        .new_game(new_game),
        .end_game(end_game)
    );

    // 100 MHz clock
    always #5 clk = ~clk;

    initial begin
        clk = 0;
        rst_n = 0;
        btn_start = 0;
        collision = 0;
        time_up = 0;

        // Reset
        #20;
        rst_n = 1;
        #10;
        $display("After Reset: State = %d, Playing = %b", state, playing);

        // Start game
        btn_start = 1;
        #10;
        btn_start = 0;
        #10;
        $display("After Start: State = %d, Playing = %b", state, playing);

        // Pause game
        btn_start = 1;
        #10;
        btn_start = 0;
        #10;
        $display("After Pause: State = %d, Playing = %b", state, playing);

        // Resume game
        btn_start = 1;
        #10;
        btn_start = 0;
        #10;
        $display("After Resume: State = %d, Playing = %b", state, playing);

        // Collision
        collision = 1;
        #10;
        collision = 0;
        #10;
        $display("After Collision: State = %d, Playing = %b", state, playing);

        // Start new game
        btn_start = 1;
        #10;
        btn_start = 0;
        #10;
        $display("After New Game: State = %d, Playing = %b", state, playing);

        #20;
        $finish;
    end

endmodule
