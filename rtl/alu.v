// alu.v — 16-битное арифметико-логическое устройство.
// Чисто комбинационная схема. Флаги:
//   Z — результат равен нулю;
//   N — старший бит результата (знак);
//   C — перенос из бита 15 при ADD, отсутствие заёма при SUB (как в ARM);
//       для сдвигов — последний выдвинутый бит; для логики — 0;
//   V — знаковое переполнение для ADD/SUB, для остальных — 0.
`include "defines.vh"

module alu (
    input      [15:0] a,
    input      [15:0] b,
    input      [3:0]  op,
    output reg [15:0] y,
    output            zero,
    output            neg,
    output reg        carry,
    output reg        ovf
);
    wire [16:0] sum  = {1'b0, a} + {1'b0, b};
    wire [16:0] diff = {1'b0, a} + {1'b0, ~b} + 17'd1;   // a - b
    wire [3:0]  sh   = b[3:0];                            // величина сдвига 0..15

    always @(*) begin
        y     = 16'h0000;
        carry = 1'b0;
        ovf   = 1'b0;
        case (op)
            `ALU_ADD: begin
                y     = sum[15:0];
                carry = sum[16];
                ovf   = (a[15] == b[15]) && (y[15] != a[15]);
            end
            `ALU_SUB: begin
                y     = diff[15:0];
                carry = diff[16];                         // 1 = заёма не было (a >= b без знака)
                ovf   = (a[15] != b[15]) && (y[15] != a[15]);
            end
            `ALU_AND:   y = a & b;
            `ALU_OR:    y = a | b;
            `ALU_XOR:   y = a ^ b;
            `ALU_NOT:   y = ~a;
            `ALU_SHL: begin
                y     = a << sh;
                carry = (sh == 4'd0) ? 1'b0 : a[4'd0 - sh];   // бит 16 - sh
            end
            `ALU_SHR: begin
                y     = a >> sh;
                carry = (sh == 4'd0) ? 1'b0 : a[sh - 4'd1];
            end
            `ALU_PASSB: y = b;
            `ALU_LUI:   y = {b[7:0], a[7:0]};
            default:    y = 16'h0000;
        endcase
    end

    assign zero = (y == 16'h0000);
    assign neg  = y[15];
endmodule
