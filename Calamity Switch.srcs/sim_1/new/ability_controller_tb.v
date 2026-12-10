`timescale 1ns / 1ps

module ability_controller_tb;

// Inputs
reg clk;
reg rst_n;
reg [3:0] switch_change;

// Outputs
wire speed_active;
wire melee_active;
wire shrink_active;
wire lane_switch_active;
wire [3:0] led;

// Connect the module being tested
ability_controller uut (
    .clk(clk),
    .rst_n(rst_n),
    .switch_change(switch_change),
    .speed_active(speed_active),
    .melee_active(melee_active),
    .shrink_active(shrink_active),
    .lane_switch_active(lane_switch_active),
    .led(led)
);

// Generate clock
always #5 clk = ~clk;

// Test sequence
initial begin
    clk = 0;
    rst_n = 0;
    switch_change = 4'b0000;

    #20;
    rst_n = 1;

    // Test 1: Activate Speed
    @(negedge clk);
    switch_change = 4'b0001;
    @(negedge clk);
    switch_change = 4'b0000;
    $display("After Speed: LED = %b", led);

    // Test 2: Activate Melee
    @(negedge clk);
    switch_change = 4'b0010;
    @(negedge clk);
    switch_change = 4'b0000;
    $display("After Melee: LED = %b", led);

    // Test 3: Activate Shrink
    @(negedge clk);
    switch_change = 4'b0100;
    @(negedge clk);
    switch_change = 4'b0000;
    $display("After Shrink: LED = %b", led);

    // Test 4: Deactivate Melee
    @(negedge clk);
    switch_change = 4'b0010;
    @(negedge clk);
    switch_change = 4'b0000;
    $display("After Melee OFF: LED = %b", led);

    // Test 5: Simultaneous switch changes
    @(negedge clk);
    switch_change = 4'b1011;
    @(negedge clk);
    switch_change = 4'b0000;
    $display("After simultaneous changes: LED = %b", led);

    // Test 6: Deactivate both remaining abilities
    @(negedge clk);
    switch_change = 4'b1010;
    @(negedge clk);
    switch_change = 4'b0000;
    $display("After all OFF: LED = %b", led);

    // Test 7: All four switches change simultaneously
    @(negedge clk);
    switch_change = 4'b1111;
    @(negedge clk);
    switch_change = 4'b0000;
    $display("After all switches change: LED = %b", led);

    #20;
    $finish;
end

endmodule