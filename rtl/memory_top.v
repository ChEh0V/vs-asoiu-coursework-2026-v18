// memory_top.v — память команд, память данных и дешифратор адресов.
//
// ROM команд: 1024 x 16, синхронное чтение (данные на следующем такте).
// RAM данных: 256 x 16, синхронные чтение и запись.
// Оба массива описаны так, чтобы синтезатор положил их в блочную память ПЛИС.
//
// Карта адресов данных (16 бит):
//   0x0000..0x00FF — RAM
//   0xFF00..0xFFFF — периферия: запрос уходит в модуль mmio
//   остальное      — читается как 0, запись игнорируется
//
// Начальное содержимое в симуляции задаётся аргументами:
//   +rom=<file.hex>   или  +romb=<file.bin>   (для $readmemh / $readmemb)
//   +ram=<file.hex>   или  +ramb=<file.bin>
// При синтезе используются параметры ROM_INIT / RAM_INIT.
/* verilator lint_off UNUSEDPARAM */  // параметры нужны только при синтезе
module memory_top #(
    parameter ROM_INIT = "",
    parameter RAM_INIT = ""
) (
    input             clk,

    // Порт команд
    input      [9:0]  rom_addr,
    input             rom_en,
    output reg [15:0] rom_q,

    // Порт данных от ядра
    input      [15:0] addr,
    input      [15:0] wd,
    input             re,
    input             we,
    output     [15:0] rd,

    // Шина периферии
    output            mmio_re,
    output            mmio_we,
    output     [7:0]  mmio_addr,
    output     [15:0] mmio_wd,
    input      [15:0] mmio_rd,      // уже зарегистрировано внутри mmio

    // Порт для просмотра RAM снаружи (тестбенчи, мост)
    input      [7:0]  view_addr,
    output     [15:0] view_data
);
    reg [15:0] rom [0:1023];
    reg [15:0] ram [0:255];

    // ---- Начальная загрузка ---------------------------------------------
    integer i;
    reg [1023:0] fname;
    initial begin
        for (i = 0; i < 1024; i = i + 1) rom[i] = 16'hE000;   // HALT
        for (i = 0; i < 256;  i = i + 1) ram[i] = 16'h0000;
`ifdef SYNTHESIS
        if (ROM_INIT != "") $readmemh(ROM_INIT, rom);
        if (RAM_INIT != "") $readmemh(RAM_INIT, ram);
`else
        if ($value$plusargs("rom=%s",  fname)) $readmemh(fname, rom);
        if ($value$plusargs("romb=%s", fname)) $readmemb(fname, rom);
        if ($value$plusargs("ram=%s",  fname)) $readmemh(fname, ram);
        if ($value$plusargs("ramb=%s", fname)) $readmemb(fname, ram);
`endif
    end

    // ---- ROM: синхронное чтение -----------------------------------------
    always @(posedge clk)
        if (rom_en) rom_q <= rom[rom_addr];

    // ---- Дешифратор адреса ----------------------------------------------
    wire sel_ram  = (addr[15:8] == 8'h00);
    wire sel_mmio = (addr[15:8] == 8'hFF);

    // ---- RAM: синхронные чтение и запись ---------------------------------
    reg [15:0] ram_q;
    always @(posedge clk) begin
        if (we && sel_ram) ram[addr[7:0]] <= wd;
        if (re && sel_ram) ram_q <= ram[addr[7:0]];
    end

    // Запоминаем, откуда пришли данные, чтобы на следующем такте выбрать
    reg [1:0] src;                      // 0: ноль, 1: RAM, 2: MMIO
    always @(posedge clk)
        if (re) src <= sel_ram ? 2'd1 : (sel_mmio ? 2'd2 : 2'd0);

    assign rd = (src == 2'd1) ? ram_q :
                (src == 2'd2) ? mmio_rd : 16'h0000;

    assign mmio_re   = re && sel_mmio;
    assign mmio_we   = we && sel_mmio;
    assign mmio_addr = addr[7:0];
    assign mmio_wd   = wd;

    // Асинхронный просмотр — только для отладки. В синтезе отключён,
    // иначе RAM не поместится в блочную память.
`ifdef SYNTHESIS
    assign view_data = 16'h0000;
`else
    assign view_data = ram[view_addr];
`endif
endmodule
/* verilator lint_on UNUSEDPARAM */
