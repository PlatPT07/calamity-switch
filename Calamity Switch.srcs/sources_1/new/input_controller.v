`timescale 1ns / 1ps
module input_controller #(
    parameter DEBOUNCE_COUNT = 1000000
)(
    input wire clk,
    input wire rst_n,

    // Pushbuttons
    input wire btnC, btnU, btnD, btnR,

    // Ability switches
    input wire [3:0] switches,

    // Processed outputs
    output wire start_pause,
    output wire move_up,
    output wire move_down,
    output wire melee_attack,
    output wire [3:0] switch_change,
    output wire [3:0] switch_level     // debounced switch positions (1 = up)
);

reg previous_btnC, previous_btnU, previous_btnD, previous_btnR;
reg [3:0] previous_switches;

// Debounced button signals
wire btnC_clean, btnU_clean, btnD_clean, btnR_clean;

// Center button: Start / Pause / Resume
button_debouncer #(.DEBOUNCE_COUNT(DEBOUNCE_COUNT)) debounce_btnC (
    .clk(clk),
    .rst_n(rst_n),
    .button_in(btnC),
    .button_out(btnC_clean)
);

// Up button: Move up
button_debouncer #(.DEBOUNCE_COUNT(DEBOUNCE_COUNT)) debounce_btnU (
    .clk(clk),
    .rst_n(rst_n),
    .button_in(btnU),
    .button_out(btnU_clean)
);

// Down button: Move down
button_debouncer #(.DEBOUNCE_COUNT(DEBOUNCE_COUNT)) debounce_btnD (
    .clk(clk),
    .rst_n(rst_n),
    .button_in(btnD),
    .button_out(btnD_clean)
);

// Right button: Melee attack
button_debouncer #(.DEBOUNCE_COUNT(DEBOUNCE_COUNT)) debounce_btnR (
    .clk(clk),
    .rst_n(rst_n),
    .button_in(btnR),
    .button_out(btnR_clean)
);

// Ability switches: synchronised + debounced, so one flip = exactly one toggle
wire [3:0] switches_clean;
genvar s;
generate
    for (s = 0; s < 4; s = s + 1) begin : sw_debounce
        button_debouncer #(.DEBOUNCE_COUNT(DEBOUNCE_COUNT)) debounce_sw (
            .clk(clk),
            .rst_n(rst_n),
            .button_in(switches[s]),
            .button_out(switches_clean[s])
        );
    end
endgenerate

assign start_pause  = btnC_clean & ~previous_btnC;
assign move_up      = btnU_clean & ~previous_btnU;
assign move_down    = btnD_clean & ~previous_btnD;
assign melee_attack = btnR_clean & ~previous_btnR;

assign switch_change = switches_clean ^ previous_switches;
assign switch_level  = switches_clean;

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        {previous_btnC, previous_btnU, previous_btnD, previous_btnR} <= 4'b0000;
        previous_switches <= 4'b0000;
    end
    else begin
        previous_btnC <= btnC_clean;
        previous_btnU <= btnU_clean;
        previous_btnD <= btnD_clean;
        previous_btnR <= btnR_clean;
        previous_switches <= switches_clean;
    end
end

endmodule