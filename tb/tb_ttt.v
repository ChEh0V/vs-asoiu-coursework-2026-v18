// tb_ttt.v — автоматическая проверка игры на «5» (крестики-нолики).
//
//   vvp build/tb_ttt.vvp +rom=build/tictactoe.rom.hex +ram=build/tictactoe.ram.hex [+vcd=...]
//
// Это регрессионный тест логики. Живая игра руками — через мост (make play).
// Тестбенч двигает курсор и ставит знаки кнопками, как игрок, и проверяет
// состояние в RAM, слои матрицы, светодиоды и счёт.
`timescale 1ns/1ps

module tb_ttt;
    reg clk = 1'b0, reset = 1'b1;
    always #5 clk = ~clk;

    reg  [7:0]  btn = 8'h00;
    wire        halted, illegal;
    wire [15:0] view_data, seg, ir;
    wire [9:0]  pc;
    wire [2:0]  state;
    wire [3:0]  flags, motor;
    wire [7:0]  leds;
    wire [8:0]  gr, gg;
    wire [31:0] cycles, retired;

    soc_top dut (
        .clk(clk), .reset(reset), .buttons(btn),
        .motor(motor), .leds(leds), .seg(seg), .grid_r(gr), .grid_g(gg),
        .halted(halted),
        .ram_view_addr(8'd0), .ram_view_data(view_data),
        .dbg_pc(pc), .dbg_ir(ir), .dbg_state(state), .dbg_flags(flags),
        .dbg_illegal(illegal), .dbg_cycles(cycles), .dbg_retired(retired)
    );

    localparam K_UP = 0, K_DOWN = 1, K_LEFT = 2, K_RIGHT = 3, K_FIRE = 4, K_START = 5;
    // Адреса переменных игры в RAM (см. build/tictactoe.lst)
    localparam A_XM = 0, A_OM = 1, A_CR = 2, A_CC = 3, A_TURN = 4, A_STAT = 6,
               A_SCX = 8, A_SCO = 9;
    `define RAM(a) dut.u_mem.ram[a]

    integer errors = 0, checks = 0;
    task chk(input cond, input [8*64-1:0] what);
        begin
            checks = checks + 1;
            if (!cond) begin $display("FAIL: %0s", what); errors = errors + 1; end
        end
    endtask

    // Счётчик кадров: каждая запись в GRID_R — конец одного прохода игрового цикла
    integer frames = 0, wins_instr = 0;
    always @(posedge clk) begin
        if (dut.u_mmio.we && dut.u_mmio.addr == 8'h10) frames = frames + 1;
        if (dut.u_cpu.state == 3'd2 && dut.u_cpu.ir[15:12] == 4'hD) wins_instr = wins_instr + 1;
    end

    task press(input integer bit_n);
        begin
            btn[bit_n] = 1'b1; repeat (300) @(posedge clk);
            btn[bit_n] = 1'b0; repeat (1500) @(posedge clk);   // > одного прохода цикла
        end
    endtask

    task go(input integer r, input integer c);                 // курсор в (r, c) и ОГОНЬ
        begin
            while (`RAM(A_CR) > r) press(K_UP);
            while (`RAM(A_CR) < r) press(K_DOWN);
            while (`RAM(A_CC) > c) press(K_LEFT);
            while (`RAM(A_CC) < c) press(K_RIGHT);
            press(K_FIRE);
        end
    endtask

    task show_board;
        integer r, c, k;
        begin
            for (r = 0; r < 3; r = r + 1) begin
                $write("    ");
                for (c = 0; c < 3; c = c + 1) begin
                    k = r * 3 + c;
                    $write("%s", `RAM(A_XM) & (1 << k) ? " X" : (`RAM(A_OM) & (1 << k) ? " O" : " ."));
                end
                $display("");
            end
        end
    endtask

    // Дождаться обеих фаз мигания и проверить, что маска mask гаснет/горит
    task check_blink(input [8:0] red_full, input [8:0] green_full, input [8:0] mask);
        reg seen_on, seen_off;
        integer t;
        begin
            seen_on = 0; seen_off = 0;
            for (t = 0; t < 40; t = t + 1) begin
                repeat (1000) @(posedge clk);
                if (gr == red_full && gg == green_full) seen_on = 1;
                if (gr == (red_full & ~mask) && gg == (green_full & ~mask)) seen_off = 1;
            end
            chk(seen_on && seen_off, "мигание выигрышной линии / поля");
        end
    endtask

    reg [1023:0] vcd;
    initial begin
        if ($value$plusargs("vcd=%s", vcd)) begin
            $dumpfile(vcd);
            $dumpvars(0, tb_ttt);
        end
        repeat (3) @(posedge clk);
        #1 reset = 1'b0;
        repeat (2000) @(posedge clk);

        // ---------- Партия 1: X начинает и выигрывает верхнюю строку ----------
        chk(`RAM(A_TURN) == 0 && leds == 8'b0000_0001, "партия 1: ход X");
        chk(`RAM(A_CR) == 1 && `RAM(A_CC) == 1, "курсор в центре");
        go(0, 0); go(1, 1); go(0, 1); go(2, 2);
        chk(`RAM(A_STAT) == 0, "до победы статус 0");
        go(0, 2);
        $display("Партия 1:"); show_board;
        chk(`RAM(A_XM) == 9'b000_000_111 && `RAM(A_OM) == 9'b100_010_000, "маски X и O");
        chk(`RAM(A_STAT) == {3'b0, 9'b000_000_111, 2'b0, 2'd1}, "WIN: победа X, линия 0-1-2");
        chk(`RAM(A_SCX) == 1 && seg == 16'h0100, "счёт 1:0");
        repeat (2000) @(posedge clk);
        chk(leds == 8'b0000_0100, "LEDS: победа X");
        check_blink(`RAM(A_XM), `RAM(A_OM), 9'b000_000_111);
        $display("  статус %0d, линия %b, счёт %h, LEDS %b", `RAM(A_STAT) & 3,
                 (`RAM(A_STAT) >> 4) & 9'h1FF, seg, leds);

        // Ходы после победы игнорируются, ОГОНЬ начинает новую партию
        press(K_FIRE);

        // ---------- Партия 2: начинает O, ничья + попытка хода в занятую клетку ----------
        chk(`RAM(A_XM) == 0 && `RAM(A_OM) == 0, "поле очищено");
        chk(`RAM(A_TURN) == 1 && leds == 8'b0000_0010, "партия 2: первым ходит O");
        go(0, 0); go(0, 1); go(0, 2); go(1, 1);
        go(1, 1);                                            // O пытается в занятую клетку X
        chk(`RAM(A_TURN) == 1 && `RAM(A_OM) == 9'b000_000_101, "ход в занятую клетку игнорируется");
        go(1, 0); go(1, 2); go(2, 1); go(2, 0); go(2, 2);
        $display("Партия 2:"); show_board;
        chk((`RAM(A_STAT) & 3) == 3, "ничья");
        repeat (2000) @(posedge clk);
        chk(leds == 8'b0001_0000, "LEDS: ничья");
        check_blink(`RAM(A_XM), `RAM(A_OM), 9'h1FF);
        chk(seg == 16'h0100, "счёт не изменился");
        press(K_FIRE);

        // ---------- Партия 3: начинает X, выигрывает O средней строкой ----------
        chk(`RAM(A_TURN) == 0, "партия 3: первым ходит X");
        go(0, 0); go(1, 0); go(0, 1); go(1, 1); go(2, 2); go(1, 2);
        $display("Партия 3:"); show_board;
        chk(`RAM(A_STAT) == {3'b0, 9'b000_111_000, 2'b0, 2'd2}, "WIN: победа O, линия 3-4-5");
        chk(seg == 16'h0101, "счёт 1:1");

        // ---------- СТАРТ посреди партии ----------
        press(K_START);                                      // партия 4, начинает O
        go(2, 2);
        chk(`RAM(A_OM) == 9'b100_000_000, "партия 4: O поставил в угол");
        press(K_START);                                      // партия 5, начинает X
        chk(`RAM(A_XM) == 0 && `RAM(A_OM) == 0 && `RAM(A_TURN) == 0, "СТАРТ сбрасывает поле");
        chk(seg == 16'h0101, "СТАРТ не сбрасывает счёт");

        $display("WIN выполнена %0d раз; кадров %0d, в среднем %0d тактов на проход цикла",
                 wins_instr, frames, cycles / frames);
        $display("тактов %0d, команд %0d, CPI %0d.%02d", cycles, retired,
                 cycles / retired, (cycles * 100 / retired) % 100);
        chk(!illegal && !halted, "нет недопустимых команд и остановки");
        if (errors == 0) $display("PASS tb_ttt: %0d проверок", checks);
        else             $fatal(1,"FAIL tb_ttt: %0d ошибок из %0d", errors, checks);
        $finish;
    end

    initial begin
        #200_000_000;
        $fatal(1,"FAIL tb_ttt: таймаут");
        $finish;
    end
endmodule
