`timescale 1ns / 1ps
// VGA 640x480 @ 60 Hz for the Nexys A7, matched to running_animation.
// Runs from the 100 MHz board clock and makes its own 25 MHz pixel enable
// (pix_en: high for 1 clock out of every 4), so there is no second clock.
//
//   Horizontal (pixels): visible 640 | front 16 | sync 96 | back 48 = 800
//   Vertical   (lines):  visible 480 | front 10 | sync  2 | back 33 = 525
//   Both sync pulses are active-low.
//
// px/py change once per pixel (every 4 clocks) and stay still in between, so the
// 1-clock ROM read in running_animation finishes well inside one pixel.
// vga_out samples the colour on pix_en, which is the LAST clock of each pixel.

module vga_sync (
    input                 clk,          // 100 MHz
    input                 rst_n,
    output                pix_en,       // 1 clock wide, once per pixel
    output signed [10:0]  px, py,       // current pixel (signed, like running_animation wants)
    output                video_on,     // 1 only inside the visible 640x480
    output                hsync,
    output                vsync,
    output                frame_tick    // 1 clock wide, once per frame
);
    reg [1:0] div;
    always @(posedge clk)
        if (!rst_n) div <= 2'd0;
        else        div <= div + 2'd1;

    assign pix_en = (div == 2'd3);

    reg [9:0] hc, vc;
    always @(posedge clk) begin
        if (!rst_n) begin
            hc <= 10'd0;
            vc <= 10'd0;
        end else if (pix_en) begin
            if (hc == 10'd799) begin
                hc <= 10'd0;
                vc <= (vc == 10'd524) ? 10'd0 : vc + 10'd1;
            end else begin
                hc <= hc + 10'd1;
            end
        end
    end

    assign px = {1'b0, hc};
    assign py = {1'b0, vc};

    assign video_on = (hc < 10'd640) && (vc < 10'd480);
    assign hsync    = ~((hc >= 10'd656) && (hc < 10'd752));
    assign vsync    = ~((vc >= 10'd490) && (vc < 10'd492));

    // one clock, right after the last visible line, while nothing is drawn
    assign frame_tick = pix_en && (hc == 10'd0) && (vc == 10'd480);
endmodule


// Final registers that drive the VGA pins. Colour is black outside the visible area.
module vga_out (
    input                clk,
    input                pix_en,
    input                video_on,
    input                hsync,
    input                vsync,
    input  [11:0]        rgb,           // {R[3:0], G[3:0], B[3:0]}
    output reg [3:0]     vga_r, vga_g, vga_b,
    output reg           vga_hs, vga_vs
);
    always @(posedge clk) begin
        if (pix_en) begin
            vga_hs <= hsync;
            vga_vs <= vsync;
            {vga_r, vga_g, vga_b} <= video_on ? rgb : 12'h000;
        end
    end
endmodule