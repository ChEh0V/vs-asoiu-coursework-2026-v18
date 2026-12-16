"""test_bridge.py — автотесты интерактивного моста (cocotb, без окна).

Проверяют, что путь «Python -> входы SoC -> программа -> MMIO -> Python»
работает так же, как в живой игре, и сохраняют снимки экрана моста
в docs/img для отчёта. Запуск: python3 bridge/play.py test  (make test-bridge).
"""
import os

import cocotb
import pygame

from soc_io import Soc, K_UP, K_DOWN, K_LEFT, K_RIGHT, K_FIRE, K_START
import view

BUILD = os.environ.get("BUILD_DIR", "build")
SHOTS = os.environ.get("SHOT_DIR", "docs/img")


def load_program(dut, name):
    """Перезагрузить ROM и RAM из файлов ассемблера (между тестами)."""
    with open(f"{BUILD}/{name}.rom.hex") as f:
        rom = [int(x, 16) for x in f.read().split()]
    with open(f"{BUILD}/{name}.ram.hex") as f:
        ram = [int(x, 16) for x in f.read().split()]
    mem = dut.dut.u_mem
    for i, w in enumerate(rom):
        mem.rom[i].value = w
    for i, w in enumerate(ram):
        mem.ram[i].value = w


def shot(soc, draw, fname):
    os.makedirs(SHOTS, exist_ok=True)
    surf = pygame.Surface((view.W, view.H))
    draw(surf, view.snapshot(soc))
    pygame.image.save(surf, os.path.join(SHOTS, fname))


async def goto(soc, r, c):
    """Курсор в (r, c) по переменным CR/CC в RAM, затем ОГОНЬ."""
    while soc.ram(2) > r:
        await soc.press(K_UP)
    while soc.ram(2) < r:
        await soc.press(K_DOWN)
    while soc.ram(3) > c:
        await soc.press(K_LEFT)
    while soc.ram(3) < c:
        await soc.press(K_RIGHT)
    await soc.press(K_FIRE)


async def wait_phase(soc, want_cursor_on, cell):
    """Дождаться нужной фазы мигания курсора (для снимка)."""
    for _ in range(100):
        on = (soc.grid_r >> cell) & 1 and (soc.grid_g >> cell) & 1
        if bool(on) == want_cursor_on:
            return
        await soc.run(500)


@cocotb.test()
async def ttt_game_through_bridge(dut):
    """Партия в крестики-нолики через мост: X выигрывает диагональ."""
    pygame.init()
    load_program(dut, "tictactoe")
    soc = Soc(dut)
    await soc.reset()
    await soc.run(2000)
    assert soc.leds == 0b00001, f"ожидался ход X, LEDS={soc.leds:05b}"

    for r, c in [(0, 0), (0, 1), (1, 1), (0, 2)]:
        await goto(soc, r, c)
    # Курсор из (0, 2) на (2, 2) — снимок партии в процессе
    await soc.press(K_DOWN)
    await soc.press(K_DOWN)
    await wait_phase(soc, True, 8)
    shot(soc, view.draw_ttt, "bridge_ttt_play.png")
    assert soc.grid_r & 0b000_010_001 == 0b000_010_001, "X в клетках 0 и 4"
    assert soc.grid_g & 0b000_000_110 == 0b000_000_110, "O в клетках 1 и 2"

    await soc.press(K_FIRE)                     # X в (2, 2) — диагональ 0-4-8
    await soc.run(3000)
    assert soc.leds == 0b00100, f"ожидалась победа X, LEDS={soc.leds:05b}"
    assert soc.seg == 0x0100, f"счёт {soc.seg:04x}"
    for _ in range(100):                        # снимок в фазе, когда линия горит
        if soc.grid_r & 0b100_010_001 == 0b100_010_001:
            break
        await soc.run(500)
    shot(soc, view.draw_ttt, "bridge_ttt_win.png")
    dut._log.info("Победа X по диагонали, счёт %04x, тактов %d", soc.seg, soc.cycles)


@cocotb.test()
async def stepper_through_bridge(dut):
    """Шаговый двигатель через мост: удержание кнопки крутит вал по часовой."""
    pygame.init()
    load_program(dut, "stepper")
    soc = Soc(dut)
    await soc.reset()
    await soc.run(500)
    assert soc.motor == 0b1000

    soc.set_buttons(1 << K_RIGHT)               # держим ВПРАВО
    seen = []
    for _ in range(200):
        await soc.run(500)
        if not seen or seen[-1] != soc.motor:
            seen.append(soc.motor)
        if len(seen) >= 8:
            break
    shot(soc, view.draw_stepper, "bridge_stepper.png")
    soc.set_buttons(0)
    assert seen[:8] == [0b1000, 0b1100, 0b0100, 0b0110, 0b0010, 0b0011, 0b0001, 0b1001], \
        "фазы: " + " ".join(f"{m:04b}" for m in seen)
    dut._log.info("Фазы через мост: %s", " ".join(f"{m:04b}" for m in seen))


@cocotb.test()
async def bridge_speed(dut):
    """Скорость симуляции: сколько тактов в секунду даёт мост (для оценки FPS)."""
    import time
    load_program(dut, "tictactoe")
    soc = Soc(dut)
    await soc.reset()
    t = time.time()
    c0 = soc.cycles
    for _ in range(50):
        await soc.run(2000)
        view.snapshot(soc)
    dt = time.time() - t
    hz = (soc.cycles - c0) / dt
    dut._log.info("Симуляция: %.0f тактов/с, кадр по 2000 тактов -> %.0f кадров/с, "
                  "игровой цикл ~180 тактов -> %.0f проходов/с", hz, hz / 2000, hz / 180)
    assert hz > 10_000, "симуляция слишком медленная для игры"
