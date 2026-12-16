// register_file.v — регистровый файл 8 x 16 бит.
// Два асинхронных порта чтения и один синхронный порт записи.
// R0 всегда читается как 0, запись в него игнорируется.
// Сброс синхронный: по reset все регистры обнуляются.
module register_file (
    input             clk,
    input             reset,
    input      [2:0]  ra1,
    input      [2:0]  ra2,
    output     [15:0] rd1,
    output     [15:0] rd2,
    input             we,
    input      [2:0]  wa,
    input      [15:0] wd
);
    reg [15:0] regs [1:7];
    integer i;

    always @(posedge clk) begin
        if (reset) begin
            for (i = 1; i < 8; i = i + 1)
                regs[i] <= 16'h0000;
        end else if (we && wa != 3'd0) begin
            regs[wa] <= wd;
        end
    end

    assign rd1 = (ra1 == 3'd0) ? 16'h0000 : regs[ra1];
    assign rd2 = (ra2 == 3'd0) ? 16'h0000 : regs[ra2];
endmodule
