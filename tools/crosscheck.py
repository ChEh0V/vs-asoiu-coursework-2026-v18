#!/usr/bin/env python3
"""crosscheck.py — сверка машинного кода, составленного вручную, с выводом ассемблера.

    python3 tools/crosscheck.py mem/prime_manual.bin build/prime.rom.bin

Читает оба файла так же, как $readmemb (комментарии // и /* */, подчёркивания),
сравнивает слово в слово до конца ручного файла. Остаток ROM ассемблера
должен быть заполнен HALT (0xE000). Код выхода 0 — совпадает.
"""
import re
import sys


def read_mem_bin(path):
    text = open(path, encoding="utf-8").read()
    text = re.sub(r"/\*.*?\*/", " ", text, flags=re.S)
    text = re.sub(r"//[^\n]*", " ", text)
    return [int(tok.replace("_", ""), 2) for tok in text.split()]


def main():
    if len(sys.argv) != 3:
        print(__doc__)
        return 2
    manual, built = read_mem_bin(sys.argv[1]), read_mem_bin(sys.argv[2])
    bad = 0
    print(f"{'адр':>4}  {'вручную':>6}  {'ассемблер':>9}")
    for i, w in enumerate(manual):
        b = built[i] if i < len(built) else None
        ok = (b == w)
        bad += not ok
        print(f"{i:4X}  {w:04X}    {('----' if b is None else f'{b:04X}'):>9}  {'ok' if ok else 'РАЗЛИЧИЕ'}")
    tail = [w for w in built[len(manual):] if w != 0xE000]
    if tail:
        print(f"после конца ручного кода в ROM ассемблера есть {len(tail)} слов, кроме HALT")
        bad += 1
    if bad:
        print(f"FAIL crosscheck: {bad} различий")
        return 1
    print(f"PASS crosscheck: {len(manual)} слов совпадают")
    return 0


if __name__ == "__main__":
    sys.exit(main())
