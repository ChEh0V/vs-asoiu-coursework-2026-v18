"""game.py — интерактивный мост: игра руками в процессор, который живёт в симуляторе.

Запускается через bridge/play.py (make play / make play-stepper).
Цикл моста:
    1. забрать события клавиатуры pygame и выставить кнопки на входы SoC;
    2. прогнать симулятор на CHUNK тактов (процессор успевает несколько
       проходов своего игрового цикла);
    3. прочитать выходы MMIO (матрица, светодиоды, индикатор, мотор) и нарисовать.
Никаких заранее прописанных задержек и нажатий — только клавиатура игрока.
"""
import os
import time

import cocotb
import pygame

from soc_io import Soc, K_UP, K_DOWN, K_LEFT, K_RIGHT, K_FIRE, K_START
import view

KEYMAP = {
    pygame.K_UP: K_UP, pygame.K_w: K_UP,
    pygame.K_DOWN: K_DOWN, pygame.K_s: K_DOWN,
    pygame.K_LEFT: K_LEFT, pygame.K_a: K_LEFT,
    pygame.K_RIGHT: K_RIGHT, pygame.K_d: K_RIGHT,
    pygame.K_SPACE: K_FIRE, pygame.K_RETURN: K_FIRE,
    pygame.K_r: K_START,
}


@cocotb.test()
async def play(dut):
    game = os.environ.get("GAME", "ttt")
    chunk = int(os.environ.get("CHUNK", "2000"))
    max_frames = int(os.environ.get("MAX_FRAMES", "0"))   # 0 — играть до Esc (для проверки запуска)
    draw = view.VIEWS[game]

    soc = Soc(dut)
    await soc.reset()

    pygame.init()
    screen = pygame.display.set_mode((view.W, view.H))
    pygame.display.set_caption(f"TTT-16 SoC — {'крестики-нолики' if game == 'ttt' else 'шаговый двигатель'}")

    held, running = set(), True
    t0, c0, fps, sim_hz = time.time(), 0, 0.0, 0.0
    frames, total = 0, 0
    while running:
        total += 1
        if max_frames and total > max_frames:
            break
        # ---- 1. Ввод ----
        pressed_now, released = set(), set()
        for ev in pygame.event.get():
            if ev.type == pygame.QUIT or (ev.type == pygame.KEYDOWN and ev.key == pygame.K_ESCAPE):
                running = False
            elif ev.type == pygame.KEYDOWN and ev.key in KEYMAP:
                held.add(KEYMAP[ev.key])
                pressed_now.add(KEYMAP[ev.key])
            elif ev.type == pygame.KEYUP and ev.key in KEYMAP:
                released.add(KEYMAP[ev.key])
        mask = 0
        for b in held | pressed_now:         # короткое нажатие держится хотя бы один кадр
            mask |= 1 << b
        soc.set_buttons(mask)

        # ---- 2. Симуляция ----
        await soc.run(chunk)
        held -= released

        # ---- 3. Вывод ----
        st = view.snapshot(soc)
        frames += 1
        now = time.time()
        if now - t0 >= 0.5:
            fps = frames / (now - t0)
            sim_hz = (st["cycles"] - c0) / (now - t0)
            t0, c0, frames = now, st["cycles"], 0
        st["fps"], st["sim_hz"] = fps, sim_hz
        draw(screen, st)
        pygame.display.flip()

    pygame.quit()
    dut._log.info("Выход из игры: тактов %d, команд %d", soc.cycles, soc.retired)
