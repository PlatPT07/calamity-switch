`timescale 1ns / 1ps
module sevenseg_controller (
    input  wire       clk,
    input  wire       rst,
    input  wire       tick_1khz,
    input  wire [13:0] left_val,
    input  wire [13:0] right_val,
    output reg  [7:0] an,
    output reg  [6:0] seg,
    output wire       dp
);

    //------------------------------------------------------------------------------
    // Seven-segment display (Nexys A7: 8 digits, common anode, active-low)
    //   AN7..AN4 (left)  = current score
    //   AN3..AN0 (right) = high score
    //   seg = {CG,CF,CE,CD,CC,CB,CA}
    //------------------------------------------------------------------------------

    reg [2:0] scan_idx;

    // Binary-to-BCD conversion
    function [15:0] bin_to_bcd;
        input [13:0] bin;
        integer i;
        reg [29:0] shift;   // [29:14] = 4 BCD digits, [13:0] = binary input
        begin
            shift = 0;
            shift[13:0] = bin;

            for (i = 0; i < 14; i = i + 1) begin
                if (shift[17:14] >= 5)
                    shift[17:14] = shift[17:14] + 3;
                if (shift[21:18] >= 5)
                    shift[21:18] = shift[21:18] + 3;
                if (shift[25:22] >= 5)
                    shift[25:22] = shift[25:22] + 3;
                if (shift[29:26] >= 5)
                    shift[29:26] = shift[29:26] + 3;

                shift = shift << 1;
            end

            bin_to_bcd = shift[29:14];   // after 14 shifts the digits sit here
        end
    endfunction

    wire [15:0] left_bcd  = bin_to_bcd(left_val);
    wire [15:0] right_bcd = bin_to_bcd(right_val);

    reg [3:0] digit;

    // Scan through all 8 digits
    always @(posedge clk or posedge rst) begin
        if (rst)
            scan_idx <= 0;
        else if (tick_1khz)
            scan_idx <= scan_idx + 1'b1;
    end

    // Select digit and activate corresponding anode
    always @(*) begin
        an = 8'b11111111;
        digit = 4'd0;

        case (scan_idx)
            3'd0: begin an = 8'b11111110; digit = right_bcd[3:0];   end
            3'd1: begin an = 8'b11111101; digit = right_bcd[7:4];   end
            3'd2: begin an = 8'b11111011; digit = right_bcd[11:8];  end
            3'd3: begin an = 8'b11110111; digit = right_bcd[15:12]; end
            3'd4: begin an = 8'b11101111; digit = left_bcd[3:0];    end
            3'd5: begin an = 8'b11011111; digit = left_bcd[7:4];    end
            3'd6: begin an = 8'b10111111; digit = left_bcd[11:8];   end
            3'd7: begin an = 8'b01111111; digit = left_bcd[15:12];  end
        endcase
    end

    // Seven-segment decoder (active-low)
    always @(*) begin
        case (digit)
            4'd0: seg = 7'b1000000;
            4'd1: seg = 7'b1111001;
            4'd2: seg = 7'b0100100;
            4'd3: seg = 7'b0110000;
            4'd4: seg = 7'b0011001;
            4'd5: seg = 7'b0010010;
            4'd6: seg = 7'b0000010;
            4'd7: seg = 7'b1111000;
            4'd8: seg = 7'b0000000;
            4'd9: seg = 7'b0010000;
            default: seg = 7'b1111111;
        endcase
    end

    assign dp = 1'b1;

endmodule