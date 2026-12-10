`timescale 1ns / 1ps
module player_controller #(
    parameter ATTACK_DURATION = 50000000   // clocks (0.5 s); smaller in simulation
)(
    input wire clk,
    input wire rst_n,
    input wire clear,               // new game: back to the middle lane, no attack

    // Movement inputs
    input wire move_up,
    input wire move_down,

    // Ability inputs
    input wire shrink_active,
    input wire lane_switch_active,
    input wire melee_active,

    // Attack input
    input wire melee_attack,

    // Player outputs
    output reg [1:0] player_lane,
    output wire [9:0] player_x,
    output reg [9:0] player_size,
    output reg attacking,
    output reg [1:0] attack_frame   // 0..3: which quarter of the attack we are in (explosion animation)
);

// Lane definitions
localparam UPPER  = 2'b00;
localparam MIDDLE = 2'b01;
localparam LOWER  = 2'b10;

assign player_x = 100; // adjust after test

always @(*) begin
    if (shrink_active)
        player_size = 40; // adjust after test
    else
        player_size = 80; // adjust after test
end

// Attack duration
reg [25:0] attack_counter; // 26 bits: must hold 50,000,000 (24 bits only reaches 16.7M)

// Explosion animation frame: 4 equal parts of the attack
localparam ATTACK_Q1 = ATTACK_DURATION / 4;
localparam ATTACK_Q2 = ATTACK_DURATION / 2;
localparam ATTACK_Q3 = (ATTACK_DURATION / 4) * 3;

always @(*) begin
    if (!attacking)                     attack_frame = 2'd0;
    else if (attack_counter >= ATTACK_Q3) attack_frame = 2'd3;
    else if (attack_counter >= ATTACK_Q2) attack_frame = 2'd2;
    else if (attack_counter >= ATTACK_Q1) attack_frame = 2'd1;
    else                                attack_frame = 2'd0;
end

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        attacking <= 1'b0;
        attack_counter <= 0;
    end
    else if (clear || !melee_active) begin
        attacking <= 1'b0;
        attack_counter <= 0;
    end
    else if (melee_attack && !attacking) begin
        attacking <= 1'b1;
        attack_counter <= 0;
    end
    else if (attacking) begin
        if (attack_counter >= ATTACK_DURATION - 1) begin
            attacking <= 1'b0;
            attack_counter <= 0;
        end
        else begin
            attack_counter <= attack_counter + 1'b1;
        end
    end
end

// Player starts in the middle lane (also at every new game)
always @(posedge clk or negedge rst_n) begin
    if (!rst_n)
        player_lane <= MIDDLE;
    else if (clear)
        player_lane <= MIDDLE;
    else if (lane_switch_active) begin
        if (move_up && player_lane != UPPER)
            player_lane <= player_lane - 1'b1;
        else if (move_down && player_lane != LOWER)
            player_lane <= player_lane + 1'b1;
    end
end

endmodule