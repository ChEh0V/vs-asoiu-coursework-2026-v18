; tictactoe.asm — задача на «5» (№12): крестики-нолики на двоих.
;
; Поле 3x3 на двухцветной LED-матрице: X — красный, O — зелёный.
; Курсор мигает жёлтым (горят оба цвета). Проверка победы — одной
; кастомной командой WIN (аппаратный блок WIN_DETECT, 8 линий за 1 такт).
;
; Управление:
;   ВВЕРХ / ВНИЗ / ВЛЕВО / ВПРАВО — курсор
;   ОГОНЬ  — поставить знак в клетку под курсором (занятая клетка игнорируется);
;            после конца партии — начать следующую
;   СТАРТ  — новая партия в любой момент
; Первый ход в партиях чередуется: X, O, X, ...
;
; Индикация:
;   GRID_R / GRID_G — матрица; выигрышная линия мигает, при ничьей мигает всё поле
;   LEDS   [0] ход X, [1] ход O, [2] победа X, [3] победа O, [4] ничья
;   SEG    — счёт: старший байт — победы X, младший — победы O
;
; Игровой цикл (Game Loop): ввод (BTN_EVT) -> логика -> отрисовка, бесконечно.
;
; Регистры: R6 — база периферии; R1..R5, R7 — временные.
; Состояние игры хранится в RAM (секция .data).

        .include "io.inc"

.equ BLINK_DIV, 10000           ; период мигания курсора, тактов

        .data
XM:     .word 0                 ; маска клеток X  (бит i = клетка i)
OM:     .word 0                 ; маска клеток O
CR:     .word 1                 ; строка курсора 0..2
CC:     .word 1                 ; столбец курсора 0..2
TURN:   .word 0                 ; чей ход: 0 — X, 1 — O
FIRST:  .word 0                 ; кто начинает следующую партию
STAT:   .word 0                 ; результат WIN: [1:0] статус, [12:4] маска линии
BLINK:  .word 0                 ; фаза мигания 0/1
SCX:    .word 0                 ; побед X
SCO:    .word 0                 ; побед O

        .text
INIT:   LI   R6, IO_BASE
        LI   R7, BLINK_DIV
        SW   R7, TICK_DIV(R6)

; ---------------- Новая партия ----------------
NEW_GAME:
        SW   R0, XM(R0)
        SW   R0, OM(R0)
        SW   R0, STAT(R0)
        LLI  R7, 1
        SW   R7, CR(R0)                 ; курсор в центр
        SW   R7, CC(R0)
        LW   R3, FIRST(R0)              ; чередуем, кто ходит первым
        SW   R3, TURN(R0)
        XOR  R3, R3, R7
        SW   R3, FIRST(R0)

; ================= Игровой цикл =================
LOOP:   LW   R5, BTN_EVT(R6)            ; ---- 1. Ввод ----

        IFNOT R5, K_START, R7, NO_NEW
        B    NEW_GAME
NO_NEW:
        LW   R1, STAT(R0)               ; партия окончена?
        LLI  R7, 3
        AND  R1, R1, R7
        BEQZ R1, PLAYING
        IFNOT_FAR R5, K_FIRE, R7, TIMER ; ждём ОГОНЬ для следующей партии
        B    NEW_GAME

PLAYING:                                ; ---- 2. Логика ----
        IFNOT R5, K_UP, R7, NO_UP
        LW   R2, CR(R0)
        BEQZ R2, NO_UP
        DEC  R2
        SW   R2, CR(R0)
NO_UP:
        IFNOT R5, K_DOWN, R7, NO_DOWN
        LW   R2, CR(R0)
        LLI  R7, 2
        BEQ  R2, R7, NO_DOWN
        INC  R2
        SW   R2, CR(R0)
NO_DOWN:
        IFNOT R5, K_LEFT, R7, NO_LEFT
        LW   R2, CC(R0)
        BEQZ R2, NO_LEFT
        DEC  R2
        SW   R2, CC(R0)
NO_LEFT:
        IFNOT R5, K_RIGHT, R7, NO_RIGHT
        LW   R2, CC(R0)
        LLI  R7, 2
        BEQ  R2, R7, NO_RIGHT
        INC  R2
        SW   R2, CC(R0)
NO_RIGHT:
        IFNOT_FAR R5, K_FIRE, R7, TIMER

        ; бит клетки под курсором: R4 = 1 << (CR*3 + CC)
        CALL CURSOR_BIT
        LW   R1, XM(R0)
        LW   R2, OM(R0)
        OR   R3, R1, R2
        AND  R3, R3, R4
        BEQZ R3, FREE
        B    TIMER                      ; клетка занята
FREE:
        LW   R3, TURN(R0)
        BNEZ R3, PUT_O
        OR   R1, R1, R4                 ; ставим X
        SW   R1, XM(R0)
        B    PLACED
PUT_O:  OR   R2, R2, R4                 ; ставим O
        SW   R2, OM(R0)
PLACED: LLI  R7, 1
        XOR  R3, R3, R7                 ; передаём ход
        SW   R3, TURN(R0)

        WIN  R3, R1, R2                 ; *** WIN_DETECT: 8 линий за 1 такт ***
        SW   R3, STAT(R0)

        LLI  R7, 3                      ; счёт
        AND  R4, R3, R7
        LLI  R7, 1
        BEQ  R4, R7, X_WINS
        LLI  R7, 2
        BEQ  R4, R7, O_WINS
        B    TIMER
O_WINS: LW   R4, SCO(R0)
        INC  R4
        SW   R4, SCO(R0)
        B    TIMER
X_WINS: LW   R4, SCX(R0)
        INC  R4
        SW   R4, SCX(R0)

TIMER:  LW   R7, TICK(R6)               ; фаза мигания
        BEQZ R7, RENDER
        LW   R7, BLINK(R0)
        LLI  R4, 1
        XOR  R7, R7, R4
        SW   R7, BLINK(R0)

; ---------------- 3. Отрисовка ----------------
RENDER: LW   R1, XM(R0)                 ; R1 — красный слой
        LW   R2, OM(R0)                 ; R2 — зелёный слой
        LW   R3, STAT(R0)
        LLI  R7, 3
        AND  R5, R3, R7                 ; R5 = статус
        BNEZ R5, R_OVER

        LW   R7, BLINK(R0)              ; партия идёт: мигает курсор
        BEQZ R7, R_TURN
        CALL CURSOR_BIT
        OR   R1, R1, R4                 ; жёлтый = красный + зелёный
        OR   R2, R2, R4
R_TURN: LLI  R5, 1                      ; LEDS: [0] ход X или [1] ход O
        LW   R7, TURN(R0)
        SHL  R5, R5, R7
        B    R_OUT

R_OVER: LW   R7, BLINK(R0)              ; партия окончена
        BEQZ R7, R_LEDS
        LLI  R7, 3
        BEQ  R5, R7, R_DRAW
        LLI  R7, 4                      ; маска выигрышной линии = STAT >> 4
        SHR  R4, R3, R7
        NOT  R4, R4
        AND  R1, R1, R4                 ; линия гаснет в такт мигания
        AND  R2, R2, R4
        B    R_LEDS
R_DRAW: CLR  R1                         ; ничья: мигает всё поле
        CLR  R2
R_LEDS: ADDI R7, R5, 1                  ; статус 1/2/3 -> бит 2/3/4
        LLI  R5, 1
        SHL  R5, R5, R7

R_OUT:  SW   R1, GRID_R(R6)
        SW   R2, GRID_G(R6)
        SW   R5, LEDS(R6)
        LW   R3, SCX(R0)                ; счёт на индикатор: X | O
        LLI  R7, 8
        SHL  R3, R3, R7
        LW   R4, SCO(R0)
        OR   R3, R3, R4
        SW   R3, SEG(R6)
        B    LOOP

; ---------------- Подпрограмма ----------------
; CURSOR_BIT: R4 = 1 << (CR * 3 + CC). Портит R3. Возврат по R7.
CURSOR_BIT:
        LW   R3, CR(R0)
        ADD  R4, R3, R3
        ADD  R3, R4, R3                 ; CR * 3
        LW   R4, CC(R0)
        ADD  R3, R3, R4                 ; номер клетки
        LLI  R4, 1
        SHL  R4, R4, R3
        RET
