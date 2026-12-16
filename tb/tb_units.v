// tb_units.v — модульные тесты: АЛУ, регистровый файл, WIN_DETECT.
//   АЛУ        — таблица векторов с флагами + случайные операнды против эталона;
//   RegFile    — R0 всегда 0, запись/чтение, синхронный сброс;
//   WIN_DETECT — полный перебор всех 2^18 пар масок (x, o) против поведенческой модели.
`timescale 1ns/1ps
`include "defines.vh"

module tb_units;
    integer errors = 0, checks = 0;

    // ======================= АЛУ =======================
    reg  [15:0] a, b;
    reg  [3:0]  op;
    wire [15:0] y;
    wire        z, n, c, v;
    alu u_alu (.a(a), .b(b), .op(op), .y(y), .zero(z), .neg(n), .carry(c), .ovf(v));

    task alu_vec(input [3:0] o, input [15:0] aa, input [15:0] bb,
                 input [15:0] ey, input ez, input en, input ec, input ev);
        begin
            op = o; a = aa; b = bb; #1;
            checks = checks + 1;
            if (y !== ey || z !== ez || n !== en || c !== ec || v !== ev) begin
                $display("FAIL ALU op=%0d a=%h b=%h: y=%h ZNCV=%b%b%b%b, ожидалось y=%h ZNCV=%b%b%b%b",
                         o, aa, bb, y, z, n, c, v, ey, ez, en, ec, ev);
                errors = errors + 1;
            end
        end
    endtask

    function [15:0] ref_alu(input [3:0] o, input [15:0] aa, input [15:0] bb);
        case (o)
            `ALU_ADD:   ref_alu = aa + bb;
            `ALU_SUB:   ref_alu = aa - bb;
            `ALU_AND:   ref_alu = aa & bb;
            `ALU_OR:    ref_alu = aa | bb;
            `ALU_XOR:   ref_alu = aa ^ bb;
            `ALU_NOT:   ref_alu = ~aa;
            `ALU_SHL:   ref_alu = aa << bb[3:0];
            `ALU_SHR:   ref_alu = aa >> bb[3:0];
            `ALU_PASSB: ref_alu = bb;
            `ALU_LUI:   ref_alu = {bb[7:0], aa[7:0]};
            default:    ref_alu = 16'h0;
        endcase
    endfunction

    // ======================= Регистровый файл =======================
    reg         clk = 0, rst = 1, we = 0;
    reg  [2:0]  ra1 = 0, ra2 = 0, wa = 0;
    reg  [15:0] wd = 0;
    wire [15:0] rd1, rd2;
    always #5 clk = ~clk;
    register_file u_rf (.clk(clk), .reset(rst), .ra1(ra1), .ra2(ra2), .rd1(rd1), .rd2(rd2),
                        .we(we), .wa(wa), .wd(wd));

    // ======================= WIN_DETECT =======================
    reg  [8:0]  wx, wo;
    wire [15:0] wres;
    win_detect u_win (.x(wx), .o(wo), .result(wres));

    function [15:0] ref_win(input [8:0] x, input [8:0] o);
        reg [8:0] lines [0:7];
        reg [8:0] mx, mo;
        integer k;
        begin
            lines[0] = 9'o007; lines[1] = 9'o070; lines[2] = 9'o700;
            lines[3] = 9'b001001001; lines[4] = 9'b010010010; lines[5] = 9'b100100100;
            lines[6] = 9'b100010001; lines[7] = 9'b001010100;
            mx = 0; mo = 0;
            for (k = 0; k < 8; k = k + 1) begin
                if ((x & lines[k]) == lines[k]) mx = mx | lines[k];
                if ((o & lines[k]) == lines[k]) mo = mo | lines[k];
            end
            if (mx != 0)              ref_win = {3'b0, mx, 2'b0, 2'd1};
            else if (mo != 0)         ref_win = {3'b0, mo, 2'b0, 2'd2};
            else if ((x | o) == 9'h1FF) ref_win = {3'b0, 9'd0, 2'b0, 2'd3};
            else                      ref_win = 16'd0;
        end
    endfunction

    integer i, j, k, wins_x, wins_o, draws;
    initial begin
        // ---------- АЛУ: векторы с флагами ----------
        //            op         a        b        y        Z N C V
        alu_vec(`ALU_ADD, 16'h0001, 16'h0001, 16'h0002, 0,0,0,0);
        alu_vec(`ALU_ADD, 16'hFFFF, 16'h0001, 16'h0000, 1,0,1,0);   // перенос, ноль
        alu_vec(`ALU_ADD, 16'h7FFF, 16'h0001, 16'h8000, 0,1,0,1);   // знаковое переполнение
        alu_vec(`ALU_SUB, 16'h0005, 16'h0003, 16'h0002, 0,0,1,0);   // нет заёма -> C=1
        alu_vec(`ALU_SUB, 16'h0003, 16'h0005, 16'hFFFE, 0,1,0,0);   // заём -> C=0
        alu_vec(`ALU_SUB, 16'h8000, 16'h0001, 16'h7FFF, 0,0,1,1);   // переполнение
        alu_vec(`ALU_SUB, 16'h1234, 16'h1234, 16'h0000, 1,0,1,0);
        alu_vec(`ALU_AND, 16'hF0F0, 16'h3C3C, 16'h3030, 0,0,0,0);
        alu_vec(`ALU_OR,  16'hF000, 16'h000F, 16'hF00F, 0,1,0,0);
        alu_vec(`ALU_XOR, 16'hAAAA, 16'hAAAA, 16'h0000, 1,0,0,0);
        alu_vec(`ALU_NOT, 16'h00FF, 16'h1234, 16'hFF00, 0,1,0,0);
        alu_vec(`ALU_SHL, 16'h8001, 16'h0001, 16'h0002, 0,0,1,0);   // выдвинут бит 15
        alu_vec(`ALU_SHL, 16'h0001, 16'h000F, 16'h8000, 0,1,0,0);
        alu_vec(`ALU_SHR, 16'h8001, 16'h0001, 16'h4000, 0,0,1,0);   // выдвинут бит 0
        alu_vec(`ALU_SHR, 16'h1234, 16'h0000, 16'h1234, 0,0,0,0);
        alu_vec(`ALU_PASSB,16'h1111,16'h00AB, 16'h00AB, 0,0,0,0);
        alu_vec(`ALU_LUI, 16'h00CD, 16'h00AB, 16'hABCD, 0,1,0,0);

        // ---------- АЛУ: 5000 случайных против эталона ----------
        for (i = 0; i < 5000; i = i + 1) begin
            op = $urandom % 10; a = $urandom; b = $urandom; #1;
            checks = checks + 1;
            if (y !== ref_alu(op, a, b) || z !== (ref_alu(op, a, b) == 0)) begin
                $display("FAIL ALU random op=%0d a=%h b=%h y=%h", op, a, b, y);
                errors = errors + 1;
            end
        end
        $display("АЛУ: %0d проверок", checks);

        // ---------- Регистровый файл ----------
        @(posedge clk); @(posedge clk); #1 rst = 0;
        for (i = 0; i < 8; i = i + 1) begin
            @(negedge clk) begin we = 1; wa = i; wd = 16'h1000 * i + 16'hA5; end
        end
        @(negedge clk) we = 0;
        for (i = 0; i < 8; i = i + 1) begin
            ra1 = i; ra2 = 7 - i; #1;
            checks = checks + 2;
            if (rd1 !== (i == 0 ? 16'h0 : 16'h1000 * i + 16'hA5)) begin
                $display("FAIL RF R%0d = %h", i, rd1); errors = errors + 1;
            end
            if (rd2 !== (7 - i == 0 ? 16'h0 : 16'h1000 * (7 - i) + 16'hA5)) begin
                $display("FAIL RF порт 2 R%0d = %h", 7 - i, rd2); errors = errors + 1;
            end
        end
        @(negedge clk) rst = 1;
        @(negedge clk) rst = 0;
        ra1 = 5; #1; checks = checks + 1;
        if (rd1 !== 16'h0) begin $display("FAIL RF сброс R5 = %h", rd1); errors = errors + 1; end
        $display("RegFile: R0 = 0, запись/чтение по двум портам, сброс — ок");

        // ---------- WIN_DETECT: полный перебор ----------
        wins_x = 0; wins_o = 0; draws = 0;
        for (i = 0; i < 512; i = i + 1)
            for (j = 0; j < 512; j = j + 1) begin
                wx = i; wo = j; #1;
                checks = checks + 1;
                if (wres !== ref_win(wx, wo)) begin
                    if (errors < 10) $display("FAIL WIN x=%b o=%b: %h, ожидалось %h", wx, wo, wres, ref_win(wx, wo));
                    errors = errors + 1;
                end
                if ((i & j) == 0) begin              // только допустимые позиции
                    if (wres[1:0] == 1) wins_x = wins_x + 1;
                    if (wres[1:0] == 2) wins_o = wins_o + 1;
                    if (wres[1:0] == 3) draws  = draws  + 1;
                end
            end
        $display("WIN_DETECT: 262144 пар масок; среди позиций без наложений: X выигрывает в %0d, O в %0d, ничьих %0d",
                 wins_x, wins_o, draws);

        if (errors == 0) $display("PASS tb_units: %0d проверок", checks);
        else             $fatal(1,"FAIL tb_units: %0d ошибок", errors);
        $finish;
    end
endmodule
