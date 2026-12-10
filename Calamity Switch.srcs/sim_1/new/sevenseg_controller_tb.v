`timescale 1ns / 1ps

module sevenseg_controller_tb;

    reg clk, rst, tick_1khz;
    reg [13:0] left_val, right_val;

    wire [7:0] an;
    wire [6:0] seg;
    wire dp;

    sevenseg_controller uut (
        .clk(clk),
        .rst(rst),
        .tick_1khz(tick_1khz),
        .left_val(left_val),
        .right_val(right_val),
        .an(an),
        .seg(seg),
        .dp(dp)
    );

    // Clock generation
    always #5 clk = ~clk;

    initial begin
        clk = 0;
        rst = 1;
        tick_1khz = 0;
        left_val = 14'd1234;
        right_val = 14'd5678;

        #20;
        rst = 0;

        // Scan through all 8 digits
        repeat (16) begin
            @(negedge clk);
            tick_1khz = 1;
            @(negedge clk);
            tick_1khz = 0;

            #1;
            $display("AN = %b | SEG = %b | DP = %b", an, seg, dp);
        end

        $finish;
    end

endmodule