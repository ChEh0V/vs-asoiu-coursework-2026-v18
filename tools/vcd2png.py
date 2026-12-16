#!/usr/bin/env python3
"""vcd2png.py — временные диаграммы из VCD в картинку (как в GTKWave).

    python3 tools/vcd2png.py build/prime.vcd docs/img/wave_prime.png \
        --from 0 --to 400 --title "..." sig1 sig2:hex sig3:dec ...

Сигналы задаются полным иерархическим именем (tb_prime.dut.u_cpu.pc) или
его хвостом (u_cpu.pc). Однобитные рисуются линией, шины — «ромбами» со
значением. Суффикс :dec / :hex / :bin / :state задаёт формат значения.
Время --from/--to в наносекундах; --at-first "сигнал=значение" сдвигает окно
к первому моменту, когда сигнал принял значение.
"""
import argparse
import sys

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

STATE_NAMES = {0: "F", 1: "D", 2: "E", 3: "M", 4: "W", 5: "HALT"}   # FETCH DECODE EXEC MEM WB


def parse_vcd(path, wanted):
    """Возвращает {имя: (ширина, [(t, value|None)])} для запрошенных сигналов."""
    scope, ids, ts = [], {}, 1
    with open(path, encoding="utf-8", errors="replace") as f:
        it = iter(f)
        for line in it:
            tok = line.split()
            if not tok:
                continue
            if tok[0] == "$timescale":
                body = " ".join(tok[1:]) if len(tok) > 1 else next(it).strip()
                body = body.replace("$end", "").strip()
                num = int("".join(c for c in body if c.isdigit()) or 1)
                unit = body.lstrip("0123456789 ").strip()
                ts = num * {"s": 1e9, "ms": 1e6, "us": 1e3, "ns": 1, "ps": 1e-3, "fs": 1e-6}[unit]
            elif tok[0] == "$scope":
                scope.append(tok[2])
            elif tok[0] == "$upscope":
                scope.pop()
            elif tok[0] == "$var":
                width, code, name = int(tok[2]), tok[3], tok[4]
                full = ".".join(scope + [name])
                for w in wanted:
                    if full == w or full.endswith("." + w):
                        ids.setdefault(code, []).append((w, width))
            elif tok[0] == "$enddefinitions":
                break
        data = {w: [1, []] for w in wanted}
        for code, lst in ids.items():
            for w, width in lst:
                data[w][0] = width
        t = 0
        for line in it:
            line = line.strip()
            if not line:
                continue
            c = line[0]
            if c == "#":
                t = int(line[1:]) * ts
            elif c in "01xzXZ":
                code = line[1:]
                for w, _ in ids.get(code, []):
                    data[w][1].append((t, None if c in "xzXZ" else int(c)))
            elif c in "bB":
                parts = line[1:].split()
                if len(parts) != 2:          # параметры-строки Icarus пишет как «b $#»
                    continue
                val, code = parts
                for w, _ in ids.get(code, []):
                    data[w][1].append((t, None if any(ch in val for ch in "xzXZ") else int(val, 2)))
    missing = [w for w in wanted if not data[w][1]]
    if missing:
        sys.exit(f"нет сигналов в VCD: {', '.join(missing)}")
    return {w: (d[0], d[1]) for w, d in data.items()}


def value_at(changes, t):
    v = None
    for tt, vv in changes:
        if tt > t:
            break
        v = vv
    return v


def fmt(v, kind, width):
    if v is None:
        return "x"
    if kind == "state":
        return STATE_NAMES.get(v, str(v))
    if kind == "dec":
        return str(v)
    if kind == "sdec":
        return str(v - (1 << width) if (v >> (width - 1)) & 1 else v)
    if kind == "bin":
        return format(v, f"0{width}b")
    return format(v, f"0{(width + 3) // 4}X")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("vcd")
    ap.add_argument("png")
    ap.add_argument("signals", nargs="+")
    ap.add_argument("--from", dest="t0", type=float, default=0)
    ap.add_argument("--to", dest="t1", type=float, default=None)
    ap.add_argument("--at-first", default=None)
    ap.add_argument("--title", default="")
    args = ap.parse_args()

    specs = []
    for s in args.signals:                       # имя[:формат][=подпись]
        s, _, label = s.partition("=")
        name, _, kind = s.partition(":")
        specs.append((name, kind or "hex", label or name.split(".")[-1]))
    want = [n for n, _, _ in specs]
    if args.at_first:
        want.append(args.at_first.split("=")[0])
    data = parse_vcd(args.vcd, list(dict.fromkeys(want)))

    t0, t1 = args.t0, args.t1
    if args.at_first:
        sig, val = args.at_first.split("=")
        hit = next((t for t, v in data[sig][1] if v == int(val, 0)), None)
        if hit is None:
            sys.exit(f"{sig} ни разу не равен {val}")
        span = (t1 or 400) - t0
        t0, t1 = hit + t0, hit + t0 + span
    if t1 is None:
        t1 = max(ch[-1][0] for _, ch in data.values())

    n = len(specs)
    fig, ax = plt.subplots(figsize=(14, 0.55 * n + 1.0))
    ax.set_xlim(t0, t1)
    ax.set_ylim(-0.5, n)
    ax.set_yticks([n - 1 - i + 0.35 for i in range(n)])
    ax.set_yticklabels([lab for _, _, lab in specs], fontsize=10, family="monospace")
    ax.set_xlabel("время, нс")
    ax.grid(axis="x", color="#ddd", lw=0.6)
    for i, (name, kind, _) in enumerate(specs):
        width, ch = data[name]
        y = n - 1 - i
        pts = [(t0, value_at(ch, t0))] + [(t, v) for t, v in ch if t0 < t < t1] + [(t1, None)]
        for (ta, va), (tb, _) in zip(pts, pts[1:]):
            if width == 1:
                if va is None:
                    ax.fill_between([ta, tb], y, y + 0.7, color="#f3b0b0", lw=0)
                else:
                    ax.plot([ta, tb], [y + 0.7 * va] * 2, color="#1a7f37", lw=1.4)
                    ax.plot([tb, tb], [y, y + 0.7], color="#1a7f37", lw=0.5, alpha=0.4)
            else:
                d = min((tb - ta) * 0.15, (t1 - t0) * 0.004)
                xs = [ta, ta + d, tb - d, tb, tb - d, ta + d, ta]
                ys = [y + 0.35, y + 0.7, y + 0.7, y + 0.35, y, y, y + 0.35]
                ax.fill(xs, ys, color="#f3b0b0" if va is None else "#e7f0ff",
                        edgecolor="#1f4e9a", lw=0.9)
                label = fmt(va, kind, width)
                if (tb - ta) > (t1 - t0) * 0.012 * max(1, len(label) * 0.6):
                    ax.text((ta + tb) / 2, y + 0.35, label, ha="center", va="center",
                            fontsize=8, family="monospace")
    ax.set_title(args.title, fontsize=12)
    for side in ("top", "right", "left"):
        ax.spines[side].set_visible(False)
    fig.tight_layout()
    fig.savefig(args.png, dpi=130)
    print(f"{args.png}: {n} сигналов, {t0:.0f}..{t1:.0f} нс")


if __name__ == "__main__":
    main()
