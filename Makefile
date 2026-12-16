SHELL := /bin/bash
.SHELLFLAGS := -eo pipefail -c
# Makefile курсовой «TTT-16» (вариант 18). Нужны: iverilog, python3; для lint — verilator;
# для синтеза — yosys (+ nextpnr-ice40 для Fmax); для игры — cocotb и pygame.
#
#   make test           — все автотесты (lint, модули, «3», «4», «5», мост)
#   make play           — играть в крестики-нолики (окно pygame)
#   make play-stepper   — управлять шаговым двигателем
#   make waves          — VCD и картинки временных диаграмм в docs/img
#   make synth          — синтез: ресурсы Artix-7 (Yosys) и Fmax на iCE40 (nextpnr)

PY    ?= python3
B     := build
RTL   := $(wildcard rtl/*.v)
IVER  := iverilog -g2012 -Irtl
# Icarus предупреждает, что hex-файл короче памяти; остаток ROM — HALT, RAM — нули
Q     := 2>&1 | grep -v "Not enough words"

.PHONY: all test lint asm crosscheck test-units test-prime test-prime-asm test-stepper \
        test-ttt test-bridge play play-stepper waves synth clean

all: test

$(B):
	mkdir -p $(B)

# ---------------- Ассемблер ----------------
$(B)/%.rom.hex: asm/%.asm asm/io.inc tools/asm.py | $(B)
	$(PY) tools/asm.py $< -o $(B)/$*

asm: $(B)/prime.rom.hex $(B)/stepper.rom.hex $(B)/tictactoe.rom.hex

# ---------------- Проверки ----------------
lint:
	verilator --lint-only -Wall -Irtl $(RTL) --top-module soc_top && echo "PASS lint: verilator -Wall без предупреждений"

$(B)/tb_%.vvp: tb/tb_%.v $(RTL) | $(B)
	$(IVER) -o $@ $< $(RTL)

test-units: $(B)/tb_units.vvp
	vvp -n $< | tail -4

test-prime: $(B)/tb_prime.vvp           # «3»: ручной машинный код через $$readmemb
	vvp -n $< +romb=mem/prime_manual.bin +ramb=mem/prime_ram.bin $(Q)

test-prime-asm: $(B)/tb_prime.vvp $(B)/prime.rom.hex
	vvp -n $< +rom=$(B)/prime.rom.hex +ram=$(B)/prime.ram.hex $(Q)

crosscheck: $(B)/prime.rom.hex
	$(PY) tools/crosscheck.py mem/prime_manual.bin $(B)/prime.rom.bin

test-stepper: $(B)/tb_stepper.vvp $(B)/stepper.rom.hex
	vvp -n $< +rom=$(B)/stepper.rom.hex +ram=$(B)/stepper.ram.hex $(Q)

test-ttt: $(B)/tb_ttt.vvp $(B)/tictactoe.rom.hex
	vvp -n $< +rom=$(B)/tictactoe.rom.hex +ram=$(B)/tictactoe.ram.hex $(Q)

test-bridge: asm
	$(PY) bridge/play.py test 2>&1 | grep -E "PASS|FAIL|Победа|Фазы|тактов/с"

test: lint test-units test-prime crosscheck test-prime-asm test-stepper test-ttt test-bridge
	@echo "=== все тесты выполнены ==="

# ---------------- Интерактивная симуляция ----------------
play: asm
	$(PY) bridge/play.py ttt

play-stepper: asm
	$(PY) bridge/play.py stepper

# ---------------- Временные диаграммы ----------------
waves: $(B)/tb_prime.vvp $(B)/tb_stepper.vvp $(B)/tb_ttt.vvp asm
	mkdir -p docs/img
	vvp -n $(B)/tb_prime.vvp +romb=mem/prime_manual.bin +ramb=mem/prime_ram.bin +vcd=$(B)/prime.vcd $(Q) | tail -1
	vvp -n $(B)/tb_stepper.vvp +rom=$(B)/stepper.rom.hex +ram=$(B)/stepper.ram.hex +vcd=$(B)/stepper.vcd $(Q) | tail -1
	vvp -n $(B)/tb_ttt.vvp +rom=$(B)/tictactoe.rom.hex +ram=$(B)/tictactoe.ram.hex +vcd=$(B)/ttt.vcd $(Q) | tail -1
	$(PY) tools/waves.py

# ---------------- Синтез ----------------
synth: asm
	cd synth && ./run_synth.sh

clean:
	rm -rf $(B) synth/out results.xml
