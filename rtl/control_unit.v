// control_unit.v — устройство управления: конечный автомат многотактного процессора.
//
// Состояния и что в них происходит:
//   FETCH  — ROM читает команду по адресу PC (синхронно, в регистр команды), PC := PC + 1
//   DECODE — чтение регистров rs1/rs2/rd в регистры A и B, расширение константы
//   EXEC   — АЛУ или WIN_DETECT считают результат в ALUOut; переходы меняют PC
//   MEM    — обращение к памяти данных или периферии по адресу ALUOut
//   WB     — запись результата в регистровый файл
//   HALT   — процессор остановлен до сброса
//
// Число тактов на команду (CPI):
//   ALU, ADDI, LLI, LUI, WIN — 4;  LW — 5;  SW — 4;  BEQ/BNE/BLT/BGE, JMP, JAL, JR — 3.
`include "defines.vh"

module control_unit (
    input            clk,
    input            reset,
    input      [3:0] opcode,
    input      [2:0] funct,
    input            br_eq,        // A == B
    input            br_lt,        // A < B (знаково)

    output     [2:0] state_o,      // для временных диаграмм
    output           ir_load,      // FETCH: защёлкнуть команду из ROM
    output           pc_inc,
    output reg       pc_load,
    output reg [1:0] pc_src,       // 0: PC + off6, 1: addr12, 2: A (JR)
    output reg       ra1_rd,       // 1: порт 1 читает rd вместо rs1
    output reg [1:0] ra2_sel,      // 0: rs2, 1: rs1, 2: rd
    output           ab_load,      // DECODE: защёлкнуть A, B, imm
    output reg [3:0] alu_op,
    output reg       alu_b_imm,    // 1: второй операнд — константа
    output reg [1:0] imm_kind,     // 0: sext(imm6), 1: zext(imm8)
    output reg       exec_win,     // 1: в ALUOut идёт результат WIN_DETECT
    output           aluout_load,  // EXEC: защёлкнуть результат
    output reg       flags_we,
    output           mem_re,
    output           mem_we,
    output reg       reg_we,
    output reg [1:0] wb_sel,       // 0: ALUOut, 1: данные памяти, 2: PC (JAL)
    output reg       wa_r7,        // 1: писать в R7 (JAL)
    output           halted,
    output reg       illegal,      // встретился зарезервированный код 0xF
    output reg       retire        // команда завершилась (для счётчика CPI)
);
    localparam S_FETCH  = 3'd0,
               S_DECODE = 3'd1,
               S_EXEC   = 3'd2,
               S_MEM    = 3'd3,
               S_WB     = 3'd4,
               S_HALT   = 3'd5;

    reg [2:0] state, next;

    // Классы команд
    wire is_alu    = (opcode == `OP_ALU);
    wire is_addi   = (opcode == `OP_ADDI);
    wire is_lli    = (opcode == `OP_LLI);
    wire is_lui    = (opcode == `OP_LUI);
    wire is_lw     = (opcode == `OP_LW);
    wire is_sw     = (opcode == `OP_SW);
    wire is_branch = (opcode == `OP_BEQ) || (opcode == `OP_BNE) ||
                     (opcode == `OP_BLT) || (opcode == `OP_BGE);
    wire is_jmp    = (opcode == `OP_JMP);
    wire is_jal    = (opcode == `OP_JAL);
    wire is_jr     = (opcode == `OP_JR);
    wire is_win    = (opcode == `OP_WIN);
    wire is_halt   = (opcode == `OP_HALT);

    reg taken;
    always @(*) begin
        case (opcode)
            `OP_BEQ: taken =  br_eq;
            `OP_BNE: taken = ~br_eq;
            `OP_BLT: taken =  br_lt;
            `OP_BGE: taken = ~br_lt;
            default: taken = 1'b0;
        endcase
    end

    // ---- Регистр состояния ---------------------------------------------
    always @(posedge clk) begin
        if (reset) state <= S_FETCH;
        else       state <= next;
    end

    // ---- Функция переходов ---------------------------------------------
    always @(*) begin
        next = state;
        case (state)
            S_FETCH:  next = S_DECODE;
            S_DECODE: next = S_EXEC;
            S_EXEC: begin
                if (is_halt)                        next = S_HALT;
                else if (is_lw || is_sw)            next = S_MEM;
                else if (is_alu || is_addi || is_lli || is_lui || is_win)
                                                    next = S_WB;
                else                                next = S_FETCH;   // переходы, NOP
            end
            S_MEM:    next = is_lw ? S_WB : S_FETCH;
            S_WB:     next = S_FETCH;
            S_HALT:   next = S_HALT;
            default:  next = S_FETCH;
        endcase
    end

    // ---- Управляющие сигналы -------------------------------------------
    assign state_o     = state;
    assign ir_load     = (state == S_FETCH);
    assign pc_inc      = (state == S_FETCH);
    assign ab_load     = (state == S_DECODE);
    assign aluout_load = (state == S_EXEC);
    assign mem_re      = (state == S_MEM) && is_lw;
    assign mem_we      = (state == S_MEM) && is_sw;
    assign halted      = (state == S_HALT);

    always @(*) begin
        // Значения по умолчанию
        pc_load   = 1'b0;
        pc_src    = 2'd0;
        ra1_rd    = 1'b0;
        ra2_sel   = 2'd0;
        alu_op    = `ALU_ADD;
        alu_b_imm = 1'b0;
        imm_kind  = 2'd0;
        exec_win  = 1'b0;
        flags_we  = 1'b0;
        reg_we    = 1'b0;
        wb_sel    = 2'd0;
        wa_r7     = 1'b0;
        illegal   = 1'b0;
        retire    = 1'b0;

        // Выбор портов чтения (нужен в DECODE, держим всегда)
        if (is_branch || is_lui) ra1_rd = 1'b1;
        if (is_branch)           ra2_sel = 2'd1;
        else if (is_sw)          ra2_sel = 2'd2;

        // Операция АЛУ
        case (1'b1)
            is_alu:  alu_op = {1'b0, funct};               // коды funct совпадают с ALU_*
            is_addi, is_lw, is_sw: begin
                alu_op = `ALU_ADD; alu_b_imm = 1'b1; imm_kind = 2'd0;
            end
            is_lli:  begin alu_op = `ALU_PASSB; alu_b_imm = 1'b1; imm_kind = 2'd1; end
            is_lui:  begin alu_op = `ALU_LUI;   alu_b_imm = 1'b1; imm_kind = 2'd1; end
            is_branch: alu_op = `ALU_SUB;
            default: alu_op = `ALU_ADD;
        endcase
        exec_win = is_win;

        case (state)
            S_EXEC: begin
                flags_we = is_alu || is_addi;
                if (is_branch && taken) begin pc_load = 1'b1; pc_src = 2'd0; end
                if (is_jmp)             begin pc_load = 1'b1; pc_src = 2'd1; end
                if (is_jal) begin
                    pc_load = 1'b1; pc_src = 2'd1;
                    reg_we  = 1'b1; wb_sel = 2'd2; wa_r7 = 1'b1;  // R7 := адрес возврата
                end
                if (is_jr)              begin pc_load = 1'b1; pc_src = 2'd2; end
                illegal = (opcode == 4'hF);
                retire  = is_branch || is_jmp || is_jal || is_jr || is_halt || (opcode == 4'hF);
            end
            S_MEM: retire = is_sw;
            S_WB: begin
                reg_we = 1'b1;
                wb_sel = is_lw ? 2'd1 : 2'd0;
                retire = 1'b1;
            end
            default: ;
        endcase
    end
endmodule
