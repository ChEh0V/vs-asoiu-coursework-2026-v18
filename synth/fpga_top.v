// fpga_top.v — обёртка для синтеза: только «настоящие» выводы платы.
// Отладочные порты soc_top (счётчики, PC, IR) не подключены и при синтезе
// удаляются, поэтому отчёт о ресурсах отражает сам процессор с периферией.
module fpga_top (
    input         clk,
    input         reset,
    input  [7:0]  buttons,
    output [3:0]  motor,
    output [7:0]  leds,
    output [15:0] seg,
    output [8:0]  grid_r,
    output [8:0]  grid_g
);
    soc_top #(
        .ROM_INIT("../build/tictactoe.rom.hex"),
        .RAM_INIT("../build/tictactoe.ram.hex")
    ) u_soc (
        .clk(clk), .reset(reset), .buttons(buttons),
        .motor(motor), .leds(leds), .seg(seg), .grid_r(grid_r), .grid_g(grid_g),
        .halted(), .ram_view_addr(8'd0), .ram_view_data(),
        .dbg_pc(), .dbg_ir(), .dbg_state(), .dbg_flags(), .dbg_illegal(),
        .dbg_cycles(), .dbg_retired()
    );
endmodule
