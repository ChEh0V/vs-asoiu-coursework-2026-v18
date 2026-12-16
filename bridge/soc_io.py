"""soc_io.py — связь Python (cocotb) с выводами SoC в симуляторе.

Общий код для интерактивного моста (game.py) и автотестов (test_bridge.py):
сброс, прогон N тактов, кнопки, чтение индикации.
"""
from cocotb.triggers import Timer

CLK_NS = 10          # период clk в bridge_top.v

# Биты кнопок (как в rtl/mmio.v и asm/io.inc)
K_UP, K_DOWN, K_LEFT, K_RIGHT, K_FIRE, K_START = 0, 1, 2, 3, 4, 5


class Soc:
    def __init__(self, dut):
        self.dut = dut
        self.buttons = 0

    async def reset(self):
        self.dut.buttons.value = 0
        self.dut.reset.value = 1
        await self.run(3)
        self.dut.reset.value = 0

    async def run(self, cycles):
        """Прогнать cycles тактов одним ожиданием (Python в это время спит)."""
        await Timer(cycles * CLK_NS, unit="ns")

    def set_buttons(self, mask):
        self.buttons = mask & 0xFF
        self.dut.buttons.value = self.buttons

    async def press(self, bit, hold=300, after=1500):
        """Нажать и отпустить кнопку, как человек."""
        self.set_buttons(self.buttons | (1 << bit))
        await self.run(hold)
        self.set_buttons(self.buttons & ~(1 << bit))
        await self.run(after)

    # ---- Чтение выходов ----
    def _int(self, sig):
        return int(sig.value)

    @property
    def grid_r(self):
        return self._int(self.dut.grid_r)

    @property
    def grid_g(self):
        return self._int(self.dut.grid_g)

    @property
    def leds(self):
        return self._int(self.dut.leds)

    @property
    def seg(self):
        return self._int(self.dut.seg)

    @property
    def motor(self):
        return self._int(self.dut.motor)

    @property
    def cycles(self):
        return self._int(self.dut.cycles)

    @property
    def retired(self):
        return self._int(self.dut.retired)

    @property
    def halted(self):
        return self._int(self.dut.halted)

    def ram(self, addr):
        return int(self.dut.dut.u_mem.ram[addr].value)
