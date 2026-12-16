; io.inc — адреса периферии TTT-16 (смещения от базы 0xFF00, см. docs/ARCH.md).
; База кладётся в регистр:  LI R6, IO_BASE  — дальше LW/SW R?, BTN_EVT(R6) и т. п.

.equ IO_BASE,  0xFF00

.equ BTN_LVL,  0x00     ; R   уровни кнопок
.equ BTN_EVT,  0x01     ; R   нажатия с прошлого чтения (чтение очищает)
.equ TICK,     0x02     ; R   был тик таймера (чтение очищает)
.equ TICK_DIV, 0x03     ; RW  период тика в тактах
.equ CYCLES,   0x04     ; R   счётчик тактов, младшие 16 бит
.equ MOTOR,    0x08     ; RW  фазы шагового двигателя
.equ LEDS,     0x09     ; RW  светодиоды
.equ SEG,      0x0A     ; RW  7-сегментный индикатор
.equ GRID_R,   0x10     ; RW  красный слой матрицы 3x3
.equ GRID_G,   0x11     ; RW  зелёный слой матрицы 3x3

; Биты кнопок
.equ K_UP,     1 << 0
.equ K_DOWN,   1 << 1
.equ K_LEFT,   1 << 2
.equ K_RIGHT,  1 << 3
.equ K_FIRE,   1 << 4
.equ K_START,  1 << 5

; Проверить биты маски в регистре событий: переход, если ни один не установлен.
; Портит tmp.  Пример:  IFNOT R5, K_UP, R7, no_up
.macro IFNOT ev, mask, tmp, target
        LLI  \tmp, \mask
        AND  \tmp, \tmp, \ev
        BEQZ \tmp, \target
.endm

; То же для далёкой цели (дальше ±31 слова): короткий обход + JMP.
.macro IFNOT_FAR ev, mask, tmp, target
        LLI  \tmp, \mask
        AND  \tmp, \tmp, \ev
        BNEZ \tmp, skip\@
        B    \target
skip\@:
.endm
