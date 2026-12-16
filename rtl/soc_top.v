// soc_top.v — система на кристалле: ядро + память + периферия.
//
//             +-----------------------------------------------+
//  buttons -->|  mmio  <--+                                   |--> motor[3:0]
//             |           |  шина MMIO (0xFF00..0xFFFF)       |--> leds[7:0], seg[15:0]
//             |  memory_top: ROM 1024x16, RAM 256x16, дешифр.  |--> grid_r[8:0], grid_g[8:0]
//             |           ^                                   |
//             |  cpu_core: PC, Control Unit, RegFile, ALU,    |
//             |            WIN_DETECT                          |
//             +-----------------------------------------------+
module soc_top #(
    parameter        ROM_INIT       = "",
    parameter        RAM_INIT       = "",
    parameter [15:0] TICK_DIV_RESET = 16'd1000
) (
    input         clk,
    input         reset,
    input  [7:0]  buttons,

    output [3:0]  motor,
    output [7:0]  leds,
    output [15:0] seg,
    output [8:0]  grid_r,
    output [8:0]  grid_g,
    output        halted,

    // Отладка
    input  [7:0]  ram_view_addr,
    output [15:0] ram_view_data,
    output [9:0]  dbg_pc,
    output [15:0] dbg_ir,
    output [2:0]  dbg_state,
    output [3:0]  dbg_flags,
    output        dbg_illegal,
    output [31:0] dbg_cycles,
    output [31:0] dbg_retired
);
    wire [9:0]  rom_addr;
    wire        rom_en;
    wire [15:0] rom_q;
    wire [15:0] d_addr, d_wd, d_rd;
    wire        d_re, d_we;
    wire        m_re, m_we;
    wire [7:0]  m_addr;
    wire [15:0] m_wd, m_rd;

    cpu_core u_cpu (
        .clk(clk), .reset(reset),
        .rom_addr(rom_addr), .rom_en(rom_en), .rom_q(rom_q),
        .dmem_addr(d_addr), .dmem_wd(d_wd), .dmem_re(d_re), .dmem_we(d_we),
        .dmem_rd(d_rd),
        .halted(halted),
        .dbg_pc(dbg_pc), .dbg_ir(dbg_ir), .dbg_state(dbg_state),
        .dbg_flags(dbg_flags), .dbg_illegal(dbg_illegal),
        .dbg_cycles(dbg_cycles), .dbg_retired(dbg_retired)
    );

    memory_top #(.ROM_INIT(ROM_INIT), .RAM_INIT(RAM_INIT)) u_mem (
        .clk(clk),
        .rom_addr(rom_addr), .rom_en(rom_en), .rom_q(rom_q),
        .addr(d_addr), .wd(d_wd), .re(d_re), .we(d_we), .rd(d_rd),
        .mmio_re(m_re), .mmio_we(m_we), .mmio_addr(m_addr),
        .mmio_wd(m_wd), .mmio_rd(m_rd),
        .view_addr(ram_view_addr), .view_data(ram_view_data)
    );

    mmio #(.TICK_DIV_RESET(TICK_DIV_RESET)) u_mmio (
        .clk(clk), .reset(reset),
        .re(m_re), .we(m_we), .addr(m_addr), .wd(m_wd), .rd(m_rd),
        .buttons(buttons),
        .motor(motor), .leds(leds), .seg(seg),
        .grid_r(grid_r), .grid_g(grid_g)
    );
endmodule
