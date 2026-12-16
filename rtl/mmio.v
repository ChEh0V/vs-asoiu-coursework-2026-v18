// mmio.v — периферия, отображённая в память (адреса 0xFF00..0xFFFF).
//
//  Адрес  Имя        Доступ  Назначение
//  FF00   BTN_LVL    R       текущее состояние 8 кнопок
//  FF01   BTN_EVT    R       нажатия (передние фронты) с прошлого чтения; чтение очищает
//  FF02   TICK       R       1, если с прошлого чтения был тик таймера; чтение очищает
//  FF03   TICK_DIV   RW      период тика в тактах (0 и 1 считаются как 1)
//  FF04   CYCLES     R       младшие 16 бит свободного счётчика тактов
//  FF08   MOTOR      RW      [3:0] фазы обмоток шагового двигателя A, B, C, D
//  FF09   LEDS       RW      [7:0] светодиоды состояния
//  FF0A   SEG        RW      16 бит на 7-сегментный индикатор (4 цифры hex/BCD)
//  FF10   GRID_R     RW      [8:0] красные светодиоды матрицы 3x3
//  FF11   GRID_G     RW      [8:0] зелёные светодиоды матрицы 3x3
//
// Кнопки (биты BTN_*): 0 вверх, 1 вниз, 2 влево, 3 вправо, 4 огонь/поставить,
// 5 старт/новая игра, 6 и 7 — свободные.
`include "defines.vh"

module mmio #(
    parameter [15:0] TICK_DIV_RESET = 16'd1000
) (
    input             clk,
    input             reset,

    input             re,
    input             we,
    input      [7:0]  addr,
    input      [15:0] wd,
    output reg [15:0] rd,          // зарегистрированное чтение

    input      [7:0]  buttons,     // уровни кнопок (снаружи)

    output reg [3:0]  motor,
    output reg [7:0]  leds,
    output reg [15:0] seg,
    output reg [8:0]  grid_r,
    output reg [8:0]  grid_g
);
    // ---- Кнопки: синхронизатор и захват фронтов -------------------------
    reg [7:0] btn_s1, btn_s2, btn_prev, btn_evt;
    wire [7:0] rise = btn_s2 & ~btn_prev;
    wire rd_evt  = re && (addr == `MMIO_BTN_EVT);

    always @(posedge clk) begin
        if (reset) begin
            btn_s1 <= 8'h00; btn_s2 <= 8'h00; btn_prev <= 8'h00; btn_evt <= 8'h00;
        end else begin
            btn_s1   <= buttons;
            btn_s2   <= btn_s1;
            btn_prev <= btn_s2;
            // Чтение отдаёт btn_evt | rise и очищает защёлку,
            // поэтому фронт этого же такта не теряется и не дублируется
            btn_evt  <= rd_evt ? 8'h00 : (btn_evt | rise);
        end
    end

    // ---- Таймер тиков ---------------------------------------------------
    reg [15:0] tick_div, tick_cnt, cycles;
    reg        tick_flag;
    wire rd_tick   = re && (addr == `MMIO_TICK);
    wire tick_now  = (tick_cnt + 16'd1 >= tick_div);

    always @(posedge clk) begin
        if (reset) begin
            tick_div  <= TICK_DIV_RESET;
            tick_cnt  <= 16'd0;
            tick_flag <= 1'b0;
            cycles    <= 16'd0;
        end else begin
            cycles <= cycles + 16'd1;
            if (we && addr == `MMIO_TICK_DIV) begin
                tick_div <= wd;
                tick_cnt <= 16'd0;
            end else if (tick_now) begin
                tick_cnt <= 16'd0;
            end else begin
                tick_cnt <= tick_cnt + 16'd1;
            end
            tick_flag <= rd_tick ? 1'b0 : (tick_flag | tick_now);
        end
    end

    // ---- Выходные регистры ----------------------------------------------
    always @(posedge clk) begin
        if (reset) begin
            motor <= 4'h0; leds <= 8'h00; seg <= 16'h0000;
            grid_r <= 9'h000; grid_g <= 9'h000;
        end else if (we) begin
            case (addr)
                `MMIO_MOTOR:  motor  <= wd[3:0];
                `MMIO_LEDS:   leds   <= wd[7:0];
                `MMIO_SEG:    seg    <= wd;
                `MMIO_GRID_R: grid_r <= wd[8:0];
                `MMIO_GRID_G: grid_g <= wd[8:0];
                default: ;
            endcase
        end
    end

    // ---- Чтение (данные на следующем такте) -----------------------------
    always @(posedge clk) begin
        if (re) begin
            case (addr)
                `MMIO_BTN_LVL:  rd <= {8'h00, btn_s2};
                `MMIO_BTN_EVT:  rd <= {8'h00, btn_evt | rise};
                `MMIO_TICK:     rd <= {15'd0, tick_flag | tick_now};
                `MMIO_TICK_DIV: rd <= tick_div;
                `MMIO_CYCLES:   rd <= cycles;
                `MMIO_MOTOR:    rd <= {12'd0, motor};
                `MMIO_LEDS:     rd <= {8'h00, leds};
                `MMIO_SEG:      rd <= seg;
                `MMIO_GRID_R:   rd <= {7'd0, grid_r};
                `MMIO_GRID_G:   rd <= {7'd0, grid_g};
                default:        rd <= 16'h0000;
            endcase
        end
    end
endmodule
