// cpu_core.v — ядро процессора: тракт данных + устройство управления.
//
// Гарвардская архитектура: команды читаются из ROM (порт rom_*),
// данные — из памяти данных и периферии (порт dmem_*). Обе памяти
// синхронные, данные приходят на следующем такте после запроса —
// многотактный автомат это учитывает (см. control_unit.v).
`include "defines.vh"

module cpu_core (
    input             clk,
    input             reset,

    // Память команд
    output     [9:0]  rom_addr,
    output            rom_en,
    input      [15:0] rom_q,

    // Память данных и MMIO
    output     [15:0] dmem_addr,
    output     [15:0] dmem_wd,
    output            dmem_re,
    output            dmem_we,
    input      [15:0] dmem_rd,

    // Состояние и отладка
    output            halted,
    output     [9:0]  dbg_pc,
    output     [15:0] dbg_ir,
    output     [2:0]  dbg_state,
    output     [3:0]  dbg_flags,      // {Z, N, C, V}
    output            dbg_illegal,
    output reg [31:0] dbg_cycles,
    output reg [31:0] dbg_retired
);
    // ---- Регистр команды: выход синхронного ROM -------------------------
    wire [15:0] ir = rom_q;
    wire [3:0]  opcode = ir[15:12];
    wire [2:0]  f_rd   = ir[11:9];
    wire [2:0]  f_rs1  = ir[8:6];
    wire [2:0]  f_rs2  = ir[5:3];
    wire [2:0]  funct  = ir[2:0];
    wire [5:0]  imm6   = ir[5:0];
    wire [7:0]  imm8   = ir[7:0];
    /* verilator lint_off UNUSEDSIGNAL */
    wire [11:0] addr12 = ir[11:0];      // ROM 1024 слова: биты [11:10] зарезервированы
    /* verilator lint_on UNUSEDSIGNAL */

    // ---- Сигналы устройства управления ---------------------------------
    wire       ir_load, pc_inc, pc_load, ra1_rd, ab_load, alu_b_imm, exec_win;
    wire       aluout_load, flags_we, reg_we, wa_r7, retire;
    wire [1:0] pc_src, ra2_sel, imm_kind, wb_sel;
    wire [3:0] alu_op;
    wire [2:0] state;

    // ---- Внутренние регистры тракта данных ------------------------------
    reg  [15:0] A, B, IMM, ALUOut;
    reg  [3:0]  flags;

    // ---- Счётчик команд --------------------------------------------------
    wire [9:0] pc;
    wire [9:0] br_target = pc + {{4{IMM[5]}}, IMM[5:0]};  // PC уже указывает на следующую
    reg  [9:0] pc_next;
    always @(*) begin
        case (pc_src)
            2'd0:    pc_next = br_target;
            2'd1:    pc_next = addr12[9:0];
            default: pc_next = A[9:0];
        endcase
    end

    program_counter u_pc (
        .clk(clk), .reset(reset),
        .inc(pc_inc), .load(pc_load), .load_addr(pc_next),
        .pc(pc)
    );

    // ---- Регистровый файл ----------------------------------------------
    wire [2:0]  ra1 = ra1_rd ? f_rd : f_rs1;
    wire [2:0]  ra2 = (ra2_sel == 2'd1) ? f_rs1 :
                      (ra2_sel == 2'd2) ? f_rd  : f_rs2;
    wire [15:0] rd1, rd2;
    wire [2:0]  wa = wa_r7 ? 3'd7 : f_rd;
    reg  [15:0] wd;
    always @(*) begin
        case (wb_sel)
            2'd0:    wd = ALUOut;
            2'd1:    wd = dmem_rd;
            default: wd = {6'd0, pc};                       // JAL: адрес возврата
        endcase
    end

    register_file u_rf (
        .clk(clk), .reset(reset),
        .ra1(ra1), .ra2(ra2), .rd1(rd1), .rd2(rd2),
        .we(reg_we), .wa(wa), .wd(wd)
    );

    // ---- Константа ------------------------------------------------------
    wire [15:0] imm_ext = (imm_kind == 2'd1) ? {8'h00, imm8}
                                             : {{10{imm6[5]}}, imm6};

    // ---- АЛУ и WIN_DETECT -----------------------------------------------
    wire [15:0] alu_b = alu_b_imm ? IMM : B;
    wire [15:0] alu_y, win_y;
    wire        z, n, c, v;

    alu u_alu (
        .a(A), .b(alu_b), .op(alu_op),
        .y(alu_y), .zero(z), .neg(n), .carry(c), .ovf(v)
    );

    win_detect u_win (
        .x(A[8:0]), .o(B[8:0]), .result(win_y)
    );

    wire br_eq = (A == B);
    wire br_lt = ($signed(A) < $signed(B));

    control_unit u_cu (
        .clk(clk), .reset(reset),
        .opcode(opcode), .funct(funct), .br_eq(br_eq), .br_lt(br_lt),
        .state_o(state), .ir_load(ir_load), .pc_inc(pc_inc),
        .pc_load(pc_load), .pc_src(pc_src),
        .ra1_rd(ra1_rd), .ra2_sel(ra2_sel), .ab_load(ab_load),
        .alu_op(alu_op), .alu_b_imm(alu_b_imm), .imm_kind(imm_kind),
        .exec_win(exec_win), .aluout_load(aluout_load), .flags_we(flags_we),
        .mem_re(dmem_re), .mem_we(dmem_we),
        .reg_we(reg_we), .wb_sel(wb_sel), .wa_r7(wa_r7),
        .halted(halted), .illegal(dbg_illegal), .retire(retire)
    );

    // ---- Регистры тракта данных -----------------------------------------
    always @(posedge clk) begin
        if (reset) begin
            A <= 16'h0; B <= 16'h0; IMM <= 16'h0; ALUOut <= 16'h0; flags <= 4'h0;
        end else begin
            if (ab_load) begin
                A   <= rd1;
                B   <= rd2;
                IMM <= imm_ext;
            end
            if (aluout_load)
                ALUOut <= exec_win ? win_y : alu_y;
            if (flags_we)
                flags <= {z, n, c, v};
        end
    end

    // ---- Счётчики производительности ------------------------------------
    always @(posedge clk) begin
        if (reset) begin
            dbg_cycles  <= 32'd0;
            dbg_retired <= 32'd0;
        end else if (!halted) begin
            dbg_cycles <= dbg_cycles + 32'd1;
            if (retire) dbg_retired <= dbg_retired + 32'd1;
        end
    end

    // ---- Выходы ---------------------------------------------------------
    assign rom_addr  = pc;
    assign rom_en    = ir_load;
    assign dmem_addr = ALUOut;
    assign dmem_wd   = B;                 // у SW во втором порту читается rd
    assign dbg_pc    = pc;
    assign dbg_ir    = ir;
    assign dbg_state = state;
    assign dbg_flags = flags;
endmodule
