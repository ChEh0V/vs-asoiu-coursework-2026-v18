; prime.asm — задача на «3» (№18), переписанная на ассемблере.
; Проверка числа N на простоту пробным делением.
;
; Вход:   N     (RAM[0x00]), 0..32767
; Выход:  PRIME (RAM[0x01]) = 1 — простое, 0 — нет
;         DIV   (RAM[0x02]) = наименьший делитель или 0
;
; Ассемблер должен выдать ровно тот же машинный код, что составлен вручную
; в mem/prime_manual.bin (проверка: make crosscheck).

        .data
N:      .word 97            ; исходное число
PRIME:  .word 0             ; результат
DIV:    .word 0             ; наименьший делитель

        .text
        LW   R1, N(R0)          ; R1 = N
        LLI  R2, 2              ; R2 = d = 2
        BLT  R1, R2, SMALL      ; 0 и 1 — не простые
OUTER:  MOV  R3, R1             ; R3 = r = N
        LLI  R4, 0              ; R4 = q = 0
INNER:  BLT  R3, R2, DONE       ; пока r >= d:
        SUB  R3, R3, R2         ;   r -= d
        INC  R4                 ;   q += 1
        B    INNER
DONE:   BLT  R4, R2, IS_PRIME   ; q < d  =>  d > sqrt(N), делителей нет
        BEQZ R3, COMPOSITE      ; r == 0 =>  d — делитель
        INC  R2                 ; следующий d
        B    OUTER

IS_PRIME:
        LLI  R5, 1
        SW   R5, PRIME(R0)
        SW   R0, DIV(R0)
        HALT

COMPOSITE:
        SW   R2, DIV(R0)
        SW   R0, PRIME(R0)
        HALT

SMALL:  LLI  R2, 0              ; делителя нет
        B    COMPOSITE
