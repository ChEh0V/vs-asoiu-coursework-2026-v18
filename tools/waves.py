#!/usr/bin/env python3
"""waves.py — набор картинок временных диаграмм для отчёта (make waves).

Берёт VCD из build/ (их пишут тестбенчи с аргументом +vcd=...) и рисует
окна, которые нужны в отчёте, через tools/vcd2png.py.
"""
import subprocess
import sys

CPU = ["clk", "reset", "u_cpu.state:state=state", "u_cpu.pc", "u_cpu.ir=IR",
       "u_cpu.A", "u_cpu.B", "u_cpu.ALUOut", "u_cpu.dmem_we", "u_cpu.dmem_addr", "u_cpu.dmem_wd"]

JOBS = [
    ("build/prime.vcd", "docs/img/wave_prime_start.png",
     ["--from", "0", "--to", "400", "--title",
      "«3», проверка на простоту: первые команды (LW N, LLI, BLT, ADD, LLI, BLT ...)"],
     CPU),
    ("build/prime.vcd", "docs/img/wave_prime_end.png",
     ["--at-first", "halted=1", "--from", "-330", "--to", "5", "--title",
      "«3», N = 97: запись ответа PRIME = 1 в RAM[1], DIV = 0 в RAM[2] и HALT"],
     CPU + ["halted"]),
    ("build/ttt.vcd", "docs/img/wave_win_detect.png",
     ["--at-first", "u_cpu.ALUOut=0x71", "--from", "-120", "--to", "220", "--title",
      "«5», команда WIN R3, R1, R2: A = X (0x007), B = O (0x110) -> ALUOut = 0x071 (победа X, линия 0-1-2)"],
     ["clk", "u_cpu.state:state=state", "u_cpu.pc", "u_cpu.ir=IR", "u_cpu.A", "u_cpu.B",
      "u_cpu.u_win.result=WIN_DETECT", "u_cpu.ALUOut", "u_cpu.dmem_we", "u_cpu.dmem_addr", "u_cpu.dmem_wd"]),
    ("build/ttt.vcd", "docs/img/wave_ttt_game.png",
     ["--title", "«5», три партии целиком: кнопки, матрица, светодиоды, счёт"],
     ["tb_ttt.btn:bin=buttons", "grid_r:bin", "grid_g:bin", "leds:bin", "seg=SEG (счёт)"]),
    ("build/stepper.vcd", "docs/img/wave_stepper.png",
     ["--title", "«4», шаговый двигатель: удержание ВПРАВО/ВЛЕВО, скорость, полный шаг"],
     ["tb_stepper.btn:bin=buttons", "tb_stepper.motor:bin=MOTOR", "tb_stepper.seg:sdec=SEG (положение)",
      "tb_stepper.leds:bin=LEDS", "u_mmio.tick_div:dec=TICK_DIV"]),
    ("build/stepper.vcd", "docs/img/wave_stepper_zoom.png",
     ["--at-first", "tb_stepper.btn=8", "--from", "-2000", "--to", "205000", "--title",
      "«4», по часовой: фазы 1000 -> 1100 -> 0100 -> 0110 ... по тикам таймера"],
     ["tb_stepper.btn:bin=buttons", "u_mmio.tick_now=tick", "tb_stepper.motor:bin=MOTOR",
      "tb_stepper.seg:sdec=SEG", "tb_stepper.leds:bin=LEDS"]),
]

ok = True
for vcd, png, opts, sigs in JOBS:
    r = subprocess.run([sys.executable, "tools/vcd2png.py", vcd, png] + opts + sigs)
    ok &= r.returncode == 0
sys.exit(0 if ok else 1)
