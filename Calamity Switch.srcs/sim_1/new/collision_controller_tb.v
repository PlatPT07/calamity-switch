`timescale 1ns / 1ps

module collision_controller_tb;

    reg [1:0] player_lane;
    reg [9:0] hit_x, hit_w, hit_h;
    reg [65:0] obs_cols;
    reg [5:0] scroll_px;
    wire collision;

    collision_controller uut (
        .player_lane(player_lane),
        .hit_x(hit_x),
        .hit_w(hit_w),
        .hit_h(hit_h),
        .obs_cols(obs_cols),
        .scroll_px(scroll_px),
        .collision(collision)
    );

    initial begin
        // Initial values
        player_lane = 2'b01; // Middle lane
        hit_x = 100;
        hit_w = 40;
        hit_h = 80;
        obs_cols = 0;
        scroll_px = 0;

        #10;
        $display("Test 1 - No obstacle: %b (Expected 0)", collision);

        // Normal obstacle in middle lane, column 2
        obs_cols[15:14] = 2'b01;
        #10;
        $display("Test 2 - Normal obstacle: %b (Expected 1)", collision);

        // Remove obstacle
        obs_cols = 0;
        #10;
        $display("Test 3 - Empty map: %b (Expected 0)", collision);

        // Small obstacle in middle lane
        obs_cols[15:14] = 2'b10;
        #10;
        $display("Test 4 - Small obstacle: %b (Expected 1)", collision);

        // Hanging obstacle with normal player height
        obs_cols = 0;
        obs_cols[15:14] = 2'b11;
        #10;
        $display("Test 5 - Hanging, normal height: %b (Expected 1)", collision);

        // Shrink player
        hit_h = 40;
        #10;
        $display("Test 6 - Hanging, shrunk: %b (Expected 0)", collision);

        // Invalid lane
        player_lane = 2'b11;
        hit_h = 80;
        #10;
        $display("Test 7 - Invalid lane: %b (Expected 0)", collision);

        // Test 8 - Obstacle in upper lane, player in middle
        player_lane = 2'b01;
        hit_h = 80;
        obs_cols = 0;
        obs_cols[17:16] = 2'b01; // Column 2, upper lane
        #10;
        $display("Test 8 - Upper obstacle, middle player: %b (Expected 0)", collision);

        // Test 9 - Obstacle in lower lane, player in middle
        obs_cols = 0;
        obs_cols[13:12] = 2'b01; // Column 2, lower lane
        #10;
        $display("Test 9 - Lower obstacle, middle player: %b (Expected 0)", collision);
        
        // Test 10 - Obstacle moves into player's hitbox
        player_lane = 2'b01;
        hit_x = 100;
        hit_w = 40;
        hit_h = 80;
        obs_cols = 0;
        obs_cols[21:20] = 2'b01; // Column 3, middle lane

        scroll_px = 0;
        #10;
        $display("Test 10A - Before scrolling: %b (Expected 0)", collision);

        scroll_px = 52;
        #10;
        $display("Test 10B - Touching boundary: %b (Expected 0)", collision);

        scroll_px = 53;
        #10;
        $display("Test 10C - After overlapping: %b (Expected 1)", collision);
        
        $finish;
    end

endmodule