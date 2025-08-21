// ==========================================================
// Testbench for Parametric Floating-Point MAC
// Default = 32-bit single precision
// ==========================================================
module M_A_C_tb;
    // === Choose precision here ===
    localparam integer WIDTH     = 32;  // set 16 or 64 as needed
    localparam integer EXP_BITS  = 8;   // 5 for 16-bit, 11 for 64-bit
    localparam integer FRAC_BITS = 23;  // 10 for 16-bit, 52 for 64-bit

    // Inputs
    reg clk, reset;
    reg [WIDTH-1:0] a, b;

    // Outputs
    wire [WIDTH-1:0] out_A;
    wire ovrf, undrf;

    // Instantiate MAC
    MAC_1 #(.WIDTH(WIDTH), .EXP_BITS(EXP_BITS), .FRAC_BITS(FRAC_BITS)) DUT (
        .a(a), .b(b), .clk(clk), .reset(reset), .s(out_A), .Overflow(ovrf), .Underflow(undrf)
    );

    // Clock generation
    always begin
        clk = 1; #30;
        clk = 0; #30;
    end

    initial begin
        $display("Precision: WIDTH=%0d, EXP_BITS=%0d, FRAC_BITS=%0d", WIDTH, EXP_BITS, FRAC_BITS);
    end

    // Test procedure
    initial begin
        $monitor("t=%0t | a=%h b=%h | out=%h | OVF=%b UNDF=%b", $time, a, b, out_A, ovrf, undrf);

        reset = 1; a = {WIDTH{1'b0}}; b = {WIDTH{1'b0}}; #20;
        reset = 0; #10;

        // Example test cases (IEEE-754 single precision)
        a = 32'h3FC00000; b = 32'h40000000; #60; // 1.5 * 2.0
        a = 32'h40400000; b = 32'hBF000000; #60; // 3.0 * -0.5
        a = 32'h7F000000; b = 32'h7E800000; #60; // large * large (overflow)
        a = 32'h00800000; b = 32'h00800000; #60; // small * small (underflow)
        a = 32'h41200000; b = 32'hC1200000; #60; // 10.0 * -10.0

        $finish;
    end
endmodule
