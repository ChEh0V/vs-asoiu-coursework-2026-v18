// defines.vh — общие константы ISA «TTT-16» (курсовая, вариант 18).
// Формат команды и коды операций описаны в docs/ISA.md.
`ifndef DEFINES_VH
`define DEFINES_VH

// ---- Коды операций, биты [15:12] -------------------------------------
`define OP_ALU   4'h0   // R-тип: rd = rs1 <funct> rs2
`define OP_ADDI  4'h1   // rd = rs1 + sext(imm6)
`define OP_LLI   4'h2   // rd = {8'h00, imm8}
`define OP_LUI   4'h3   // rd = {imm8, rd[7:0]}
`define OP_LW    4'h4   // rd = MEM[rs1 + sext(imm6)]
`define OP_SW    4'h5   // MEM[rs1 + sext(imm6)] = rd
`define OP_BEQ   4'h6   // if (rd == rs1)  PC = PC + 1 + off6
`define OP_BNE   4'h7   // if (rd != rs1)  PC = PC + 1 + off6
`define OP_BLT   4'h8   // if (rd <  rs1)  знаковое сравнение
`define OP_BGE   4'h9   // if (rd >= rs1)  знаковое сравнение
`define OP_JMP   4'hA   // PC = addr12
`define OP_JAL   4'hB   // R7 = PC + 1; PC = addr12
`define OP_JR    4'hC   // PC = rs1
`define OP_WIN   4'hD   // кастомная WIN_DETECT: rd = win(rs1 = X, rs2 = O)
`define OP_HALT  4'hE   // остановка процессора
// 4'hF зарезервирован: выполняется как NOP, поднимается флаг illegal

// ---- Поле funct, биты [2:0] команды R-типа ---------------------------
`define F_ADD 3'd0
`define F_SUB 3'd1
`define F_AND 3'd2
`define F_OR  3'd3
`define F_XOR 3'd4
`define F_NOT 3'd5
`define F_SHL 3'd6
`define F_SHR 3'd7

// ---- Внутренние коды операции АЛУ (4 бита) ---------------------------
`define ALU_ADD  4'd0
`define ALU_SUB  4'd1
`define ALU_AND  4'd2
`define ALU_OR   4'd3
`define ALU_XOR  4'd4
`define ALU_NOT  4'd5
`define ALU_SHL  4'd6
`define ALU_SHR  4'd7
`define ALU_PASSB 4'd8  // y = b            (LLI)
`define ALU_LUI  4'd9   // y = {b[7:0], a[7:0]}

// ---- Карта адресов данных --------------------------------------------
// 0x0000..0x00FF  RAM данных, 256 слов
// 0xFF00..0xFFFF  регистры периферии (MMIO), см. docs/ARCH.md
`define MMIO_BTN_LVL  8'h00   // R   текущее состояние кнопок
`define MMIO_BTN_EVT  8'h01   // R   нажатия с прошлого чтения (чтение очищает)
`define MMIO_TICK     8'h02   // R   1, если с прошлого чтения прошёл тик таймера (чтение очищает)
`define MMIO_TICK_DIV 8'h03   // RW  период тика в тактах
`define MMIO_CYCLES   8'h04   // R   младшие 16 бит счётчика тактов
`define MMIO_MOTOR    8'h08   // RW  [3:0] фазы обмоток шагового двигателя A, B, C, D
`define MMIO_LEDS     8'h09   // RW  [7:0] светодиоды состояния
`define MMIO_SEG      8'h0A   // RW  16-битное значение на 7-сегментный индикатор
`define MMIO_GRID_R   8'h10   // RW  [8:0] красный слой матрицы 3x3
`define MMIO_GRID_G   8'h11   // RW  [8:0] зелёный слой матрицы 3x3

`endif
