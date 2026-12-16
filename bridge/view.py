"""view.py — отрисовка эмулируемых устройств в pygame.

Не зависит от cocotb: получает снимок выходов SoC (словарь) и рисует его
на поверхности pygame. Поэтому те же функции используются и в живой игре,
и в автотесте для снимков экрана.
"""
import math

import pygame

W, H = 760, 480
BG = (24, 26, 32)
PANEL = (36, 39, 48)
TEXT = (225, 228, 235)
DIM = (130, 136, 150)
LED_OFF = (52, 54, 62)
RED = (235, 64, 64)
GREEN = (60, 205, 100)
YELLOW = (250, 200, 50)
ORANGE = (255, 150, 40)
BLUE = (90, 160, 255)

_fonts = {}


def font(size, bold=False):
    key = (size, bold)
    if key not in _fonts:
        f = pygame.font.Font(None, size)      # встроенный шрифт pygame, есть кириллица
        f.set_bold(bold)
        _fonts[key] = f
    return _fonts[key]


def text(surf, s, pos, size=24, color=TEXT, bold=False, center=False):
    img = font(size, bold).render(s, True, color)
    r = img.get_rect()
    if center:
        r.center = pos
    else:
        r.topleft = pos
    surf.blit(img, r)
    return r


def led(surf, center, radius, color, on):
    """Светодиод: при включении — цветной с ореолом, иначе тёмный."""
    if on:
        glow = pygame.Surface((radius * 4, radius * 4), pygame.SRCALPHA)
        for k in range(4, 0, -1):
            pygame.draw.circle(glow, (*color, 14 * (5 - k)), (radius * 2, radius * 2), int(radius * (1 + 0.07 * k)))
        surf.blit(glow, (center[0] - radius * 2, center[1] - radius * 2), special_flags=pygame.BLEND_RGBA_ADD)
        pygame.draw.circle(surf, color, center, radius)
        pygame.draw.circle(surf, tuple(min(255, c + 60) for c in color),
                           (center[0] - radius // 3, center[1] - radius // 3), max(2, radius // 4))
    else:
        pygame.draw.circle(surf, LED_OFF, center, radius)
        pygame.draw.circle(surf, (70, 72, 82), center, radius, 2)


def footer(surf, st):
    cyc, ret = st.get("cycles", 0), st.get("retired", 0)
    cpi = cyc / ret if ret else 0
    line = f"такт {cyc:,}".replace(",", " ") + f"   команд {ret:,}".replace(",", " ") + f"   CPI {cpi:.2f}"
    if "sim_hz" in st:
        line += f"   симуляция {st['sim_hz'] / 1000:.0f} тыс. тактов/с   {st.get('fps', 0):.0f} к/с"
    text(surf, line, (20, H - 28), 20, DIM)


# --------------------------------------------------------------------------
# Крестики-нолики
# --------------------------------------------------------------------------
TTT_HELP = [
    "Стрелки / WASD — курсор",
    "Пробел / Enter — поставить знак",
    "R — новая партия,  Esc — выход",
]
TTT_STATUS = [("Ход X", RED), ("Ход O", GREEN), ("Победа X", RED), ("Победа O", GREEN), ("Ничья", YELLOW)]


def draw_ttt(surf, st):
    surf.fill(BG)
    text(surf, "Крестики-нолики на TTT-16", (20, 14), 34, TEXT, bold=True)
    text(surf, "вариант 18, задача на «5» · WIN_DETECT", (20, 46), 22, DIM)

    # Матрица 3x3
    ox, oy, cell = 40, 90, 110
    pygame.draw.rect(surf, PANEL, (ox - 15, oy - 15, cell * 3 + 30, cell * 3 + 30), border_radius=14)
    for i in range(9):
        r, c = divmod(i, 3)
        cx, cy = ox + c * cell + cell // 2, oy + r * cell + cell // 2
        red, green = (st["grid_r"] >> i) & 1, (st["grid_g"] >> i) & 1
        color = YELLOW if red and green else RED if red else GREEN if green else LED_OFF
        led(surf, (cx, cy), 38, color, red or green)
        text(surf, str(i), (cx - cell // 2 + 8, cy - cell // 2 + 4), 18, DIM)

    # Правая панель: светодиоды состояния, счёт, подсказки
    px = 420
    text(surf, "LEDS", (px, 92), 22, DIM)
    for k, (name, col) in enumerate(TTT_STATUS):
        y = 122 + k * 30
        led(surf, (px + 12, y + 8), 9, col, (st["leds"] >> k) & 1)
        text(surf, name, (px + 32, y), 24)

    sx, so = st["seg"] >> 8, st["seg"] & 0xFF
    text(surf, "Счёт (SEG)", (px, 282), 22, DIM)
    pygame.draw.rect(surf, (10, 12, 14), (px, 306, 300, 62), border_radius=8)
    text(surf, f"X {sx:2d} : {so:<2d} O", (px + 150, 338), 52, ORANGE, bold=True, center=True)

    for k, h in enumerate(TTT_HELP):
        text(surf, h, (px, 386 + k * 22), 21, DIM)
    footer(surf, st)


# --------------------------------------------------------------------------
# Шаговый двигатель
# --------------------------------------------------------------------------
STEPPER_HELP = [
    "Вправо / Влево (держать) — вращать",
    "Вверх / Вниз — скорость,  Пробел — режим",
    "R — обнулить положение,  Esc — выход",
]
# Модель с одной парой полюсов: ротор смотрит туда, куда тянут включённые
# обмотки, поэтому 8 полушагов = один оборот, 45 градусов на полушаг.
HALF_STEPS_PER_REV = 8


def draw_stepper(surf, st):
    surf.fill(BG)
    text(surf, "Контроллер шагового двигателя", (20, 14), 34, TEXT, bold=True)
    text(surf, "вариант 18, задача на «4»", (20, 46), 22, DIM)

    cx, cy, R = 200, 270, 140
    pygame.draw.circle(surf, PANEL, (cx, cy), R + 20)
    pygame.draw.circle(surf, (60, 63, 74), (cx, cy), R + 20, 3)
    motor = st["motor"]
    # Обмотки: A сверху, B справа, C снизу, D слева (бит 3 — A, бит 0 — D)
    coils = [("A", 3, -90), ("B", 2, 0), ("C", 1, 90), ("D", 0, 180)]
    for name, bit, ang in coils:
        on = (motor >> bit) & 1
        a = math.radians(ang)
        px, py = cx + math.cos(a) * (R - 18), cy + math.sin(a) * (R - 18)
        rect = pygame.Rect(0, 0, 54, 54)
        rect.center = (px, py)
        pygame.draw.rect(surf, ORANGE if on else LED_OFF, rect, border_radius=10)
        text(surf, name, rect.center, 30, (20, 20, 20) if on else DIM, bold=True, center=True)

    pos = st["seg"] - 0x10000 if st["seg"] & 0x8000 else st["seg"]
    ang = math.radians(-90 + pos * 360 / HALF_STEPS_PER_REV)
    pygame.draw.circle(surf, (80, 84, 98), (cx, cy), 62)
    tip = (cx + math.cos(ang) * 80, cy + math.sin(ang) * 80)
    pygame.draw.line(surf, BLUE, (cx, cy), tip, 10)
    pygame.draw.circle(surf, BLUE, (int(tip[0]), int(tip[1])), 9)
    pygame.draw.circle(surf, (200, 205, 215), (cx, cy), 12)

    px = 420
    text(surf, "MOTOR", (px, 92), 22, DIM)
    for k in range(4):
        on = (motor >> (3 - k)) & 1
        led(surf, (px + 14 + k * 40, 130), 12, ORANGE, on)
        text(surf, "ABCD"[k], (px + 9 + k * 40, 148), 20, DIM)
    text(surf, f"{motor:04b}", (px + 175, 118), 34, ORANGE, bold=True)

    leds = st["leds"]
    names = [("по часовой", 0, GREEN), ("против", 1, GREEN), ("полный шаг", 2, BLUE)]
    for k, (name, bit, col) in enumerate(names):
        led(surf, (px + 12, 192 + k * 28), 9, col, (leds >> bit) & 1)
        text(surf, name, (px + 30, 184 + k * 28), 23)

    speed = (leds >> 4) & 7
    text(surf, "Скорость", (px, 276), 22, DIM)
    for k in range(8):
        pygame.draw.rect(surf, ORANGE if k <= speed else LED_OFF, (px + k * 34, 300, 28, 16), border_radius=4)

    text(surf, "Положение (SEG)", (px, 326), 22, DIM)
    deg = pos * 360 / HALF_STEPS_PER_REV
    text(surf, f"{pos:+d} полушаг.  {deg:+.0f}°", (px, 350), 32, TEXT, bold=True)
    for k, h in enumerate(STEPPER_HELP):
        text(surf, h, (px, 388 + k * 22), 21, DIM)
    footer(surf, st)


VIEWS = {"ttt": draw_ttt, "stepper": draw_stepper}


def snapshot(soc):
    """Снимок выходов SoC для отрисовки."""
    return {"grid_r": soc.grid_r, "grid_g": soc.grid_g, "leds": soc.leds, "seg": soc.seg,
            "motor": soc.motor, "cycles": soc.cycles, "retired": soc.retired}
