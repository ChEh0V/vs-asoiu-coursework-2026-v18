// tb_stepper.v — автоматическая проверка задачи на «4» (контроллер шагового двигателя).
//
//   vvp build/tb_stepper.vvp +rom=build/stepper.rom.hex +ram=build/stepper.ram.hex [+vcd=...]
//
// Тестбенч нажимает кнопки так, как это делал бы человек, и проверяет
// порядок фаз на порту MOTOR, счётчик положения на SEG и индикацию на LEDS.
`timescale 1ns/1ps

module tb_stepper;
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

    // Полушаговая последовательность
    reg [3:0] HALF [0:7];
    initial begin
        HALF[0] = 4'b1000; HALF[1] = 4'b1100; HALF[2] = 4'b0100; HALF[3] = 4'b0110;
        HALF[4] = 4'b0010; HALF[5] = 4'b0011; HALF[6] = 4'b0001; HALF[7] = 4'b1001;
    end

    // Журнал смен фаз
    reg [3:0] log [0:255];
    integer   nlog = 0;
    always @(motor) if (!reset) begin
        log[nlog % 256] = motor;
        nlog = nlog + 1;
    end

    integer errors = 0, checks = 0;
    task chk(input cond, input [8*64-1:0] what);
        begin
            checks = checks + 1;
            if (!cond) begin $display("FAIL: %0s", what); errors = errors + 1; end
        end
    endtask

    function integer idx_of(input [3:0] ph);
        integer k;
        begin
            idx_of = -1;
            for (k = 0; k < 8; k = k + 1) if (HALF[k] == ph) idx_of = k;
        end
    endfunction

    task press(input integer bit_n);
        begin
            btn[bit_n] = 1'b1; repeat (400) @(posedge clk);
            btn[bit_n] = 1'b0; repeat (400) @(posedge clk);
        end
    endtask

    task hold_steps(input integer bit_n, input integer steps);   // держать кнопку до N смен фазы
        integer start;
        begin
            start = nlog;
            btn[bit_n] = 1'b1;
            wait (nlog == start + steps);
            btn[bit_n] = 1'b0;
            repeat (50) @(posedge clk);
        end
    endtask

    integer i, s0, step, prev_idx, cur_idx;
    reg [1023:0] vcd;
    initial begin
        if ($value$plusargs("vcd=%s", vcd)) begin
            $dumpfile(vcd);
            $dumpvars(0, tb_stepper);
        end
        repeat (3) @(posedge clk);
        #1 reset = 1'b0;
        repeat (300) @(posedge clk);

        // 1. Начальное состояние
        chk(motor == 4'b1000, "после старта фаза 1000");
        chk(leds[6:4] == 3'd3, "начальная скорость 3");
        chk(dut.u_mmio.tick_div == 16'd4000, "период тика 4000 для скорости 3");
        $display("старт: MOTOR=%b, скорость %0d, период тика %0d", motor, leds[6:4], dut.u_mmio.tick_div);

        // 2. По часовой, 10 полушагов
        s0 = nlog;
        hold_steps(K_RIGHT, 10);
        $write("по часовой: ");
        for (i = 0; i < 10; i = i + 1) begin
            $write("%b ", log[s0 + i]);
            chk(log[s0 + i] == HALF[(i + 1) % 8], "порядок фаз по часовой");
        end
        $display("");
        chk($signed(seg) == 10, "положение +10");
        $display("  положение %0d, LEDS=%b", $signed(seg), leds);

        // 3. Отпустили — вал стоит, фаза удерживается
        s0 = nlog;
        repeat (20000) @(posedge clk);
        chk(nlog == s0, "без кнопок фаза не меняется");
        chk(motor != 4'b0000, "обмотки под током (удержание)");
        chk(leds[1:0] == 2'b00, "индикатор направления погас");

        // 4. Против часовой, 12 полушагов
        s0 = nlog;
        prev_idx = idx_of(motor);
        hold_steps(K_LEFT, 12);
        $write("против часовой: ");
        for (i = 0; i < 12; i = i + 1) begin
            $write("%b ", log[s0 + i]);
            cur_idx = idx_of(log[s0 + i]);
            chk(cur_idx == (prev_idx + 7) % 8, "порядок фаз против часовой");
            prev_idx = cur_idx;
        end
        $display("");
        chk($signed(seg) == -2, "положение -2");
        $display("  положение %0d", $signed(seg));

        // 5. Скорость: два раза вверх
        press(K_UP); press(K_UP);
        chk(leds[6:4] == 3'd5, "скорость 5");
        chk(dut.u_mmio.tick_div == 16'd2000, "период тика 2000");
        $display("скорость %0d, период тика %0d", leds[6:4], dut.u_mmio.tick_div);

        // 6. Полный шаг
        press(K_FIRE);
        chk(leds[2] == 1'b1, "индикатор полного шага");
        s0 = nlog;
        prev_idx = idx_of(motor);
        chk(prev_idx % 2 == 1, "в полном шаге фаза с двумя обмотками");
        step = $signed(seg);
        hold_steps(K_RIGHT, 6);
        $write("полный шаг: ");
        for (i = 0; i < 6; i = i + 1) begin
            $write("%b ", log[s0 + i]);
            cur_idx = idx_of(log[s0 + i]);
            chk(cur_idx == (prev_idx + 2) % 8, "полный шаг: через одну фазу");
            prev_idx = cur_idx;
        end
        $display("");
        chk($signed(seg) == step + 12, "6 полных шагов = 12 полушагов");
        $display("  положение %0d", $signed(seg));

        // 7. Сброс положения
        press(K_START);
        chk(seg == 16'd0, "СТАРТ обнуляет положение");

        // 8. Скорость не уходит ниже 0
        for (i = 0; i < 8; i = i + 1) press(K_DOWN);
        chk(leds[6:4] == 3'd0, "скорость 0 (нижняя граница)");
        chk(dut.u_mmio.tick_div == 16'd12000, "период тика 12000");
        for (i = 0; i < 9; i = i + 1) press(K_UP);
        chk(leds[6:4] == 3'd7, "скорость 7 (верхняя граница)");

        $display("тактов %0d, команд %0d, CPI %0d.%02d", cycles, retired,
                 cycles / retired, (cycles * 100 / retired) % 100);
        if (errors == 0) $display("PASS tb_stepper: %0d проверок", checks);
        else             $fatal(1,"FAIL tb_stepper: %0d ошибок из %0d", errors, checks);
        $finish;
    end

    initial begin
        #50_000_000;
        $fatal(1,"FAIL tb_stepper: таймаут");
        $finish;
    end
endmodule
