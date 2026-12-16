// tb_prime.v — автоматический тестбенч задачи на «3» (проверка на простоту).
//
// Программа и данные загружаются аргументами:
//   vvp build/tb_prime.vvp +romb=mem/prime_manual.bin +ramb=mem/prime_ram.bin [+vcd=build/prime.vcd]
//   vvp build/tb_prime.vvp +rom=build/prime.rom.hex   +ram=build/prime.ram.hex
//
// 1) Прогон с данными из файла (N = 97) — для временных диаграмм.
// 2) Регрессия: N = 0..300 и набор больших чисел; для каждого процессор
//    сбрасывается, N кладётся в RAM[0], ответ сверяется с эталоном.
`timescale 1ns/1ps

module tb_prime;
    reg clk = 1'b0, reset = 1'b1;
    always #5 clk = ~clk;                       // 100 МГц

    wire        halted, illegal;
    wire [15:0] view_data, seg, ir;
    wire [9:0]  pc;
    wire [2:0]  state;
    wire [3:0]  flags, motor;
    wire [7:0]  leds;
    wire [8:0]  gr, gg;
    wire [31:0] cycles, retired;

    soc_top dut (
        .clk(clk), .reset(reset), .buttons(8'h00),
        .motor(motor), .leds(leds), .seg(seg), .grid_r(gr), .grid_g(gg),
        .halted(halted),
        .ram_view_addr(8'd0), .ram_view_data(view_data),
        .dbg_pc(pc), .dbg_ir(ir), .dbg_state(state), .dbg_flags(flags),
        .dbg_illegal(illegal), .dbg_cycles(cycles), .dbg_retired(retired)
    );

    // ---- Эталонная модель -------------------------------------------------
    function integer ref_div(input integer n);   // наименьший делитель, 0 — простое
        integer d;
        begin
            ref_div = 0;
            if (n < 2) ref_div = -1;
            else
                for (d = 2; d * d <= n && ref_div == 0; d = d + 1)
                    if (n % d == 0) ref_div = d;
        end
    endfunction

    integer errors = 0, tests = 0;
    reg [1023:0] vcd;

    task run_until_halt(input integer limit);
        begin
            // Ждём остановки или таймаута одним событием, а не каждый такт
            fork
                wait (halted);
                #(limit * 10);
            join_any
            disable fork;
            if (!halted) begin
                $display("FAIL: процессор не остановился за %0d тактов", limit);
                errors = errors + 1;
            end
        end
    endtask

    task check(input integer n);
        integer d, want_prime, want_div;
        begin
            d          = ref_div(n);
            want_prime = (d == 0);
            want_div   = (d > 0) ? d : 0;
            tests = tests + 1;
            if (dut.u_mem.ram[1] !== want_prime[15:0] || dut.u_mem.ram[2] !== want_div[15:0]) begin
                $display("FAIL: N=%0d  получено prime=%0d div=%0d, ожидалось prime=%0d div=%0d",
                         n, dut.u_mem.ram[1], dut.u_mem.ram[2], want_prime, want_div);
                errors = errors + 1;
            end
        end
    endtask

    task run_n(input integer n);
        begin
            reset = 1'b1;
            dut.u_mem.ram[0] = n[15:0];
            dut.u_mem.ram[1] = 16'hFFFF;
            dut.u_mem.ram[2] = 16'hFFFF;
            repeat (2) @(posedge clk);
            #1 reset = 1'b0;
            run_until_halt(20_000_000);
            check(n);
        end
    endtask

    integer n, k;
    integer big [0:11];
    initial begin
        big[0] = 997;   big[1] = 1009;  big[2] = 1024;  big[3] = 4093;
        big[4] = 7919;  big[5] = 8051;  big[6] = 10403; big[7] = 32749;
        big[8] = 32767; big[9] = 3599;  big[10] = 30031; big[11] = 1;

        if ($value$plusargs("vcd=%s", vcd)) begin
            $dumpfile(vcd);
            $dumpvars(0, tb_prime);
        end

        // ---- 1. Прогон с данными из файла ----
        repeat (2) @(posedge clk);
        #1 reset = 1'b0;
        run_until_halt(1_000_000);
        $display("Файл данных: N = %0d -> простое = %0d, делитель = %0d  (%0d тактов, %0d команд)",
                 dut.u_mem.ram[0], dut.u_mem.ram[1], dut.u_mem.ram[2], cycles, retired);
        check(dut.u_mem.ram[0]);
        if (vcd != 0) $dumpoff;

        // ---- 2. Регрессия ----
        for (n = 0; n <= 300; n = n + 1) run_n(n);
        // Без +full пропускаем самые долгие (32749, 30031, 10403 — до 2 млн тактов)
        for (k = 0; k < 12; k = k + 1) if ($test$plusargs("full") || (big[k] < 10000)) begin
            run_n(big[k]);
            $display("  N = %5d -> простое = %0d, делитель = %0d, тактов %0d",
                     big[k], dut.u_mem.ram[1], dut.u_mem.ram[2], cycles);
        end

        if (errors == 0) $display("PASS tb_prime: %0d проверок", tests);
        else             $fatal(1,"FAIL tb_prime: %0d ошибок из %0d", errors, tests);
        $finish;
    end
endmodule
