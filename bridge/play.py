#!/usr/bin/env python3
"""play.py — запуск интерактивной симуляции и автотестов моста.

    python3 bridge/play.py ttt          # крестики-нолики (задача на «5»)
    python3 bridge/play.py stepper      # шаговый двигатель (задача на «4»)
    python3 bridge/play.py test         # автотесты моста без окна (cocotb)

Что делает: собирает программу своим ассемблером, компилирует Verilog в
Icarus через cocotb runner и запускает симуляцию с модулем game.py
(или test_bridge.py для тестов).
"""
import os
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BUILD = ROOT / "build"
PROGRAMS = {"ttt": "tictactoe", "stepper": "stepper"}


def assemble(name):
    subprocess.run([sys.executable, str(ROOT / "tools" / "asm.py"), str(ROOT / "asm" / f"{name}.asm"),
                    "-o", str(BUILD / name)], check=True)


def main():
    mode = sys.argv[1] if len(sys.argv) > 1 else "ttt"
    if mode not in ("ttt", "stepper", "test"):
        print(__doc__)
        return 2

    from cocotb_tools.runner import get_runner

    for name in PROGRAMS.values():
        assemble(name)

    sources = sorted((ROOT / "rtl").glob("*.v")) + [ROOT / "tb" / "bridge_top.v"]
    runner = get_runner("icarus")
    runner.build(sources=sources, includes=[ROOT / "rtl"], hdl_toplevel="bridge_top",
                 build_dir=BUILD / "sim_bridge", build_args=["-g2012"], timescale=("1ns", "1ps"))

    env = {"PYTHONPATH": str(ROOT / "bridge")}
    if mode == "test":
        env["SDL_VIDEODRIVER"] = "dummy"
        env["SDL_AUDIODRIVER"] = "dummy"
        env["BUILD_DIR"] = str(BUILD)
        env["SHOT_DIR"] = str(ROOT / "docs" / "img")
        module, prog = "test_bridge", "tictactoe"
    else:
        env["GAME"] = mode
        for k in ("CHUNK", "MAX_FRAMES", "SDL_VIDEODRIVER"):
            if k in os.environ:
                env[k] = os.environ[k]
        module, prog = "game", PROGRAMS[mode]

    results = runner.test(
        hdl_toplevel="bridge_top", test_module=module, test_dir=ROOT / "bridge",
        build_dir=BUILD / "sim_bridge", extra_env=env,
        # Icarus rejects non-ASCII characters in $readmemh filenames.
        plusargs=[f"+rom=../build/{prog}.rom.hex", f"+ram=../build/{prog}.ram.hex"],
    )
    if mode == "test":
        from cocotb_tools.runner import get_results
        total, failed = get_results(results)
        print(f"{'PASS' if failed == 0 else 'FAIL'} cocotb: {total - failed} из {total} тестов")
        return 1 if failed else 0
    return 0


if __name__ == "__main__":
    sys.exit(main())
