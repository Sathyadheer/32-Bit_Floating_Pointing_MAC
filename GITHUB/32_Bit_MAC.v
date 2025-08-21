// ==========================================================
// Parametric Floating-Point MAC (Multiplier + Adder)
// Default: IEEE-754 single precision (32-bit)
// Supports 16-bit half, 32-bit single, 64-bit double
// ==========================================================
module MAC_1 #(
    parameter integer WIDTH     = 32,
    parameter integer EXP_BITS  = 8,
    parameter integer FRAC_BITS = 23
)(
    input  wire [WIDTH-1:0] a,
    input  wire [WIDTH-1:0] b,
    input  wire             clk,
    input  wire             reset,      // async active-high reset
    output wire [WIDTH-1:0] s,
    output reg              Overflow,
    output reg              Underflow
);

    reg  [WIDTH-1:0] acu;
    wire [WIDTH-1:0] mul_out;
    wire [WIDTH-1:0] add_out;
    wire o_mul, u_mul, o_add, u_add;

    // Instantiate parametric multiplier
    MULTIPLIER #(.WIDTH(WIDTH), .EXP_BITS(EXP_BITS), .FRAC_BITS(FRAC_BITS)) U_MUL (
        .a(a), .b(b), .s(mul_out), .OVERFLOW(o_mul), .UNDERFLOW(u_mul)
    );

    // Instantiate parametric adder
    Adder_1 #(.WIDTH(WIDTH), .EXP_BITS(EXP_BITS), .FRAC_BITS(FRAC_BITS)) U_ADD (
        .a(mul_out), .b(acu), .s(add_out), .overflow(o_add), .underflow(u_add)
    );

    assign s = add_out;

    // Accumulate with async reset
    always @(posedge clk or posedge reset) begin
        if (reset) begin
            acu       <= {WIDTH{1'b0}};
            Overflow  <= 1'b0;
            Underflow <= 1'b0;
        end else begin
            acu       <= add_out;
            Overflow  <= o_mul | o_add;
            Underflow <= u_mul | u_add;
        end
    end
endmodule

// ==========================================================
// Parametric Floating-Point Adder
// ==========================================================
module Adder_1 #(
    parameter integer WIDTH     = 32,
    parameter integer EXP_BITS  = 8,
    parameter integer FRAC_BITS = 23
)(
    input  wire [WIDTH-1:0] a,
    input  wire [WIDTH-1:0] b,
    output reg  [WIDTH-1:0] s,
    output reg              overflow,
    output reg              underflow
);
    localparam integer SIGN_MSB = WIDTH-1;
    localparam integer EXP_MSB  = FRAC_BITS + EXP_BITS - 1;
    localparam integer EXP_LSB  = FRAC_BITS;
    localparam [EXP_BITS-1:0] EXP_MAX = {EXP_BITS{1'b1}};

    // Extract fields
    wire sign_a = a[SIGN_MSB];
    wire sign_b = b[SIGN_MSB];
    wire [EXP_BITS-1:0] exp_a = a[EXP_MSB:EXP_LSB];
    wire [EXP_BITS-1:0] exp_b = b[EXP_MSB:EXP_LSB];
    wire [FRAC_BITS-1:0] frac_a = a[FRAC_BITS-1:0];
    wire [FRAC_BITS-1:0] frac_b = b[FRAC_BITS-1:0];

    // Add hidden bit
    wire [FRAC_BITS:0] mant_a = (exp_a != 0) ? {1'b1, frac_a} : {1'b0, frac_a};
    wire [FRAC_BITS:0] mant_b = (exp_b != 0) ? {1'b1, frac_b} : {1'b0, frac_b};

    // Exponent alignment
    wire signed [EXP_BITS:0] exp_diff = $signed({1'b0,exp_a}) - $signed({1'b0,exp_b});
    wire [FRAC_BITS+3:0] mant_a_ext = {mant_a, 3'b000};
    wire [FRAC_BITS+3:0] mant_b_ext = {mant_b, 3'b000};

    wire [FRAC_BITS+3:0] mant_big, mant_small_shifted;
    wire [EXP_BITS-1:0]  exp_big;
    wire sign_big, sign_small;
    wire use_a_bigger = (exp_a > exp_b) || ((exp_a == exp_b) && (mant_a >= mant_b));

    assign mant_big   = use_a_bigger ? mant_a_ext : mant_b_ext;
    assign sign_big   = use_a_bigger ? sign_a     : sign_b;
    assign exp_big    = use_a_bigger ? exp_a      : exp_b;

    wire [FRAC_BITS+3:0] mant_small_uns = use_a_bigger ? mant_b_ext : mant_a_ext;
    wire sign_small_uns                 = use_a_bigger ? sign_b     : sign_a;
    assign mant_small_shifted = (exp_diff > 0) ? (mant_small_uns >> exp_diff) :
                                                   (mant_small_uns >> -exp_diff);
    assign sign_small = sign_small_uns;

    // Add/Sub mantissas
    reg [FRAC_BITS+4:0] mant_sum;
    reg out_sign;
    reg [EXP_BITS:0] out_exp;

    always @(*) begin
        if (sign_big == sign_small) begin
            mant_sum = {1'b0, mant_big} + {1'b0, mant_small_shifted};
            out_sign = sign_big;
        end else begin
            if (mant_big >= mant_small_shifted) begin
                mant_sum = {1'b0, mant_big} - {1'b0, mant_small_shifted};
                out_sign = sign_big;
            end else begin
                mant_sum = {1'b0, mant_small_shifted} - {1'b0, mant_big};
                out_sign = sign_small;
            end
        end
        out_exp = {1'b0, exp_big};
    end

    // Normalization
    reg [FRAC_BITS+4:0] mant_norm;
    reg [EXP_BITS:0] exp_norm;

    always @(*) begin
        mant_norm = mant_sum;
        exp_norm  = out_exp;

        if (mant_sum[FRAC_BITS+4]) begin
            mant_norm = mant_sum >> 1;
            exp_norm  = out_exp + 1;
        end else begin
            while (mant_norm[FRAC_BITS+3] == 0 && exp_norm > 0 && mant_norm != 0) begin
                mant_norm = mant_norm << 1;
                exp_norm  = exp_norm - 1;
            end
        end
    end

    wire [FRAC_BITS-1:0] frac_out = mant_norm[FRAC_BITS+2 -: FRAC_BITS];

    always @(*) begin
        overflow  = 1'b0;
        underflow = 1'b0;
        if (exp_norm[EXP_BITS]) begin
            overflow = 1'b1;
            s = {out_sign, EXP_MAX, {FRAC_BITS{1'b0}}}; // Inf
        end else if (exp_norm == 0 || mant_norm == 0) begin
            underflow = (mant_norm != 0);
            s = {out_sign, {EXP_BITS{1'b0}}, {FRAC_BITS{1'b0}}}; // Zero
        end else begin
            s = {out_sign, exp_norm[EXP_BITS-1:0], frac_out};
        end
    end
endmodule

// ==========================================================
// Parametric Floating-Point Multiplier
// ==========================================================
module MULTIPLIER #(
    parameter integer WIDTH     = 32,
    parameter integer EXP_BITS  = 8,
    parameter integer FRAC_BITS = 23
)(
    input  wire [WIDTH-1:0] a,
    input  wire [WIDTH-1:0] b,
    output reg  [WIDTH-1:0] s,
    output reg              OVERFLOW,
    output reg              UNDERFLOW
);
    localparam integer SIGN_MSB = WIDTH-1;
    localparam integer EXP_MSB  = FRAC_BITS + EXP_BITS - 1;
    localparam integer EXP_LSB  = FRAC_BITS;
    localparam [EXP_BITS-1:0] EXP_MAX = {EXP_BITS{1'b1}};
    localparam integer BIAS = (1 << (EXP_BITS-1)) - 1;

    wire sign = a[SIGN_MSB] ^ b[SIGN_MSB];
    wire [EXP_BITS-1:0] exp_a = a[EXP_MSB:EXP_LSB];
    wire [EXP_BITS-1:0] exp_b = b[EXP_MSB:EXP_LSB];
    wire [FRAC_BITS-1:0] frac_a = a[FRAC_BITS-1:0];
    wire [FRAC_BITS-1:0] frac_b = b[FRAC_BITS-1:0];

    wire [FRAC_BITS:0] mant_a = (exp_a != 0) ? {1'b1, frac_a} : {1'b0, frac_a};
    wire [FRAC_BITS:0] mant_b = (exp_b != 0) ? {1'b1, frac_b} : {1'b0, frac_b};

    reg signed [EXP_BITS+1:0] exp_sum;
    reg [2*FRAC_BITS+1:0] mant_prod;
    reg [FRAC_BITS-1:0] mant_out;
    reg [EXP_BITS-1:0] exp_out;

    always @(*) begin
        OVERFLOW  = 1'b0;
        UNDERFLOW = 1'b0;

        exp_sum   = $signed({1'b0,exp_a}) + $signed({1'b0,exp_b}) - $signed(BIAS);
        mant_prod = mant_a * mant_b;

        if (mant_prod[2*FRAC_BITS+1]) begin
            mant_out = mant_prod[2*FRAC_BITS : FRAC_BITS+1];
            exp_sum  = exp_sum + 1;
        end else begin
            mant_out = mant_prod[2*FRAC_BITS-1 : FRAC_BITS];
        end

        if (exp_sum > $signed({1'b0,EXP_MAX})) begin
            OVERFLOW = 1'b1;
            s = {sign, EXP_MAX, {FRAC_BITS{1'b0}}};
        end else if (exp_sum <= 0) begin
            UNDERFLOW = 1'b1;
            s = {sign, {EXP_BITS{1'b0}}, {FRAC_BITS{1'b0}}};
        end else begin
            exp_out = exp_sum[EXP_BITS-1:0];
            s = {sign, exp_out, mant_out};
        end
    end
endmodule
