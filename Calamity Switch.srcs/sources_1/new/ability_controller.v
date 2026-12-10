`timescale 1ns / 1ps
module ability_controller(
    input wire clk,
    input wire rst_n,
    input wire clear,               // new game: all abilities off

    // Switch change inputs
    input wire [3:0] switch_change,

    // Ability status outputs
    output reg speed_active,
    output reg melee_active,
    output reg shrink_active,
    output reg lane_switch_active,

    // LED outputs
    output wire [3:0] led,

    // Activation order (for the HUD numbers 1 / 2)
    output wire [1:0] first_ability,    // turned on first (replaced next)
    output wire [1:0] second_ability,   // turned on second
    output wire [1:0] ability_count     // 0, 1 or 2 abilities on
);

// Ability activation order
reg [1:0] oldest_ability, newest_ability;
reg [1:0] active_count;

// Temporary next-state registers
reg [3:0] next_active;
reg [1:0] next_oldest, next_newest;
reg [1:0] next_count;

// Working registers for processing switch changes
reg [3:0] work_active;
reg [1:0] work_oldest, work_newest;
reg [1:0] work_count;

integer i;

// Ability ID definitions
localparam SPEED = 2'b00;
localparam MELEE = 2'b01;
localparam SHRINK = 2'b10;
localparam LANE_SWITCH = 2'b11;

// Calculate the next ability states
always @(*) begin
    work_active = {lane_switch_active, shrink_active, melee_active, speed_active};
    work_oldest = oldest_ability;
    work_newest = newest_ability;
    work_count = active_count;

    for (i = 0; i < 4; i = i + 1) begin
        if (switch_change[i]) begin

            // Turn OFF an active ability
            if (work_active[i]) begin
                work_active[i] = 1'b0;

                if (work_count == 1) begin
                    work_count = 0;
                    work_oldest = SPEED;
                    work_newest = SPEED;
                end
                else if (work_count == 2) begin
                    if (work_oldest == i) begin
                        work_oldest = work_newest;
                        work_count = 1;
                    end
                    else begin
                        work_newest = work_oldest;
                        work_count = 1;
                    end
                end
            end

            // Turn ON an inactive ability
            else begin
                work_active[i] = 1'b1;

                if (work_count == 0) begin
                    work_oldest = i;
                    work_newest = i;
                    work_count = 1;
                end
                else if (work_count == 1) begin
                    work_newest = i;
                    work_count = 2;
                end
                else if (work_count == 2) begin
                    work_active[work_oldest] = 1'b0;
                    work_oldest = work_newest;
                    work_newest = i;
                end
            end
        end
    end

    next_active = work_active;
    next_oldest = work_oldest;
    next_newest = work_newest;
    next_count = work_count;
end

assign led = {lane_switch_active, shrink_active, melee_active, speed_active};

assign first_ability  = oldest_ability;
assign second_ability = newest_ability;
assign ability_count  = active_count;

always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        speed_active <= 1'b0;
        melee_active <= 1'b0;
        shrink_active <= 1'b0;
        lane_switch_active <= 1'b0;

        oldest_ability <= SPEED;
        newest_ability <= SPEED;
        active_count <= 0;
    end
    else if (clear) begin           // new game: start with no abilities
        speed_active <= 1'b0;
        melee_active <= 1'b0;
        shrink_active <= 1'b0;
        lane_switch_active <= 1'b0;

        oldest_ability <= SPEED;
        newest_ability <= SPEED;
        active_count <= 0;
    end
    else begin
        speed_active       <= next_active[0];
        melee_active       <= next_active[1];
        shrink_active      <= next_active[2];
        lane_switch_active <= next_active[3];

        oldest_ability <= next_oldest;
        newest_ability <= next_newest;
        active_count <= next_count;
    end
end

endmodule