// program_counter.v — счётчик команд (10 бит, ROM на 1024 слова).
// inc  — перейти к следующей команде (стадия FETCH);
// load — загрузить адрес перехода (стадия EXEC у переходов).
// load имеет приоритет над inc. Сброс синхронный, в адрес 0.
module program_counter (
    input             clk,
    input             reset,
    input             inc,
    input             load,
    input      [9:0]  load_addr,
    output reg [9:0]  pc
);
    always @(posedge clk) begin
        if (reset)
            pc <= 10'd0;
        else if (load)
            pc <= load_addr;
        else if (inc)
            pc <= pc + 10'd1;
    end
endmodule
