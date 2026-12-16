// bridge_top.v — верхний модуль для интерактивного моста (cocotb + pygame).
//
// Тактовый сигнал генерируется здесь, в Verilog: так симулятор крутит такты
// сам, а Python просыпается только раз в «кадр» (тысячи тактов), читает
// выходы SoC и подаёт кнопки. Это в разы быстрее, чем дёргать clk из Python.
`timescale 1ns/1ps

module bridge_top (
    input         reset,
    input  [7:0]  buttons,
    output [3:0]  motor,
    output [7:0]  leds,
    output [15:0] seg,
    output [8:0]  grid_r,
    output [8:0]  grid_g,
    output        halted,
    output        illegal,
    output [31:0] cycles,
    output [31:0] retired
);
    reg clk = 1'b0;
    always #5 clk = ~clk;                   // 100 МГц модельного времени

    wire [15:0] view_data, ir;
    wire [9:0]  pc;
    wire [2:0]  state;
    wire [3:0]  flags;

    soc_top dut (
        .clk(clk), .reset(reset), .buttons(buttons),
        .motor(motor), .leds(leds), .seg(seg), .grid_r(grid_r), .grid_g(grid_g),
        .halted(halted),
        .ram_view_addr(8'd0), .ram_view_data(view_data),
        .dbg_pc(pc), .dbg_ir(ir), .dbg_state(state), .dbg_flags(flags),
        .dbg_illegal(illegal), .dbg_cycles(cycles), .dbg_retired(retired)
    );
endmodule
