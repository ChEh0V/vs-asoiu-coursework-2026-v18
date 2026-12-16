#!/usr/bin/env python3
"""asm.py — ассемблер для 16-битной ISA «TTT-16» (курсовая, вариант 18).

Использование:
    python3 tools/asm.py asm/prime.asm -o build/prime

Создаёт:
    build/prime.rom.hex / .rom.bin — память команд (1024 слова) для $readmemh / $readmemb
    build/prime.ram.hex / .ram.bin — начальные данные RAM (256 слов)
    build/prime.lst                — листинг: адрес, слово (hex и по полям), исходная строка

Возможности (подробно — docs/ASM.md):
    * метки, комментарии ';' и '//', регистр R0..R7 (псевдонимы ZERO = R0, LR = R7);
    * выражения: + - * / % << >> & | ^ ~, скобки, 0x.., 0b.., 'A', lo(x), hi(x);
    * директивы .equ, .text, .data, .org, .word, .space, .ascii;
    * макросы .macro NAME a, b ... .endm (параметры подставляются как \\a, \\b);
    * псевдокоманды LI, MOV, CLR, NOP, INC, DEC, SUBI, NEG, B, CALL, RET,
      BGT, BLE, BEQZ, BNEZ.

Работает в два прохода: первый раскладывает команды и данные по адресам
и собирает метки, второй кодирует. Ошибки печатаются как файл:строка: текст,
код выхода 1.
"""
import argparse
import ast
import os
import re
import sys

ROM_WORDS = 1024
RAM_WORDS = 256
HALT_WORD = 0xE000

OPS = {  # мнемоника -> код операции
    "ADDI": 0x1, "LLI": 0x2, "LUI": 0x3, "LW": 0x4, "SW": 0x5,
    "BEQ": 0x6, "BNE": 0x7, "BLT": 0x8, "BGE": 0x9,
    "JMP": 0xA, "JAL": 0xB, "JR": 0xC, "WIN": 0xD, "HALT": 0xE,
}
ALU_FUNCT = {"ADD": 0, "SUB": 1, "AND": 2, "OR": 3, "XOR": 4, "NOT": 5, "SHL": 6, "SHR": 7}
BRANCHES = {"BEQ", "BNE", "BLT", "BGE"}
REG_ALIASES = {"ZERO": 0, "LR": 7}


class AsmError(Exception):
    pass


# --------------------------------------------------------------------------
# Выражения
# --------------------------------------------------------------------------
_ALLOWED_BIN = {
    ast.Add: lambda a, b: a + b, ast.Sub: lambda a, b: a - b,
    ast.Mult: lambda a, b: a * b, ast.FloorDiv: lambda a, b: a // b,
    ast.Div: lambda a, b: a // b, ast.Mod: lambda a, b: a % b,
    ast.LShift: lambda a, b: a << b, ast.RShift: lambda a, b: a >> b,
    ast.BitAnd: lambda a, b: a & b, ast.BitOr: lambda a, b: a | b,
    ast.BitXor: lambda a, b: a ^ b,
}
_ALLOWED_UN = {ast.USub: lambda a: -a, ast.UAdd: lambda a: a, ast.Invert: lambda a: ~a}
_FUNCS = {"lo": lambda v: v & 0xFF, "hi": lambda v: (v >> 8) & 0xFF}


class Unresolved(Exception):
    """Выражение ссылается на ещё не определённую метку (первый проход)."""


def eval_expr(text, symbols):
    src = text.strip()
    if not src:
        raise AsmError("пустое выражение")
    # 0b1010 понимает и Python, символ 'A' превратим в число
    src = re.sub(r"'(\\?.)'", lambda m: str(ord(bytes(m.group(1), "utf-8").decode("unicode_escape"))), src)
    try:
        tree = ast.parse(src, mode="eval")
    except SyntaxError:
        raise AsmError(f"не удалось разобрать выражение «{text.strip()}»")

    def ev(node):
        if isinstance(node, ast.Expression):
            return ev(node.body)
        if isinstance(node, ast.Constant) and isinstance(node.value, int):
            return node.value
        if isinstance(node, ast.BinOp) and type(node.op) in _ALLOWED_BIN:
            return _ALLOWED_BIN[type(node.op)](ev(node.left), ev(node.right))
        if isinstance(node, ast.UnaryOp) and type(node.op) in _ALLOWED_UN:
            return _ALLOWED_UN[type(node.op)](ev(node.operand))
        if isinstance(node, ast.Name):
            key = node.id.upper()
            if key in symbols:
                return symbols[key]
            raise Unresolved(node.id)
        if (isinstance(node, ast.Call) and isinstance(node.func, ast.Name)
                and node.func.id.lower() in _FUNCS and len(node.args) == 1):
            return _FUNCS[node.func.id.lower()](ev(node.args[0]))
        raise AsmError(f"недопустимое выражение «{text.strip()}»")

    return ev(tree)


# --------------------------------------------------------------------------
# Разбор строк
# --------------------------------------------------------------------------
def strip_comment(line):
    out, in_str = [], False
    i = 0
    while i < len(line):
        ch = line[i]
        if ch == '"':
            in_str = not in_str
        if not in_str and (ch == ';' or line.startswith("//", i)):
            break
        out.append(ch)
        i += 1
    return "".join(out).strip()


def split_operands(s):
    """Делит строку операндов по запятым верхнего уровня (не внутри скобок и строк)."""
    parts, depth, cur, in_str = [], 0, [], False
    for ch in s:
        if ch == '"':
            in_str = not in_str
        if not in_str:
            if ch == "(":
                depth += 1
            elif ch == ")":
                depth -= 1
            elif ch == "," and depth == 0:
                parts.append("".join(cur).strip())
                cur = []
                continue
        cur.append(ch)
    if cur or parts:
        parts.append("".join(cur).strip())
    return [p for p in parts if p != ""]


def parse_reg(tok):
    t = tok.strip().upper()
    if t in REG_ALIASES:
        return REG_ALIASES[t]
    m = re.fullmatch(r"R([0-7])", t)
    if not m:
        raise AsmError(f"ожидался регистр R0..R7, получено «{tok.strip()}»")
    return int(m.group(1))


class Line:
    def __init__(self, fname, lineno, text):
        self.fname, self.lineno, self.text = fname, lineno, text

    def where(self):
        return f"{self.fname}:{self.lineno}"


def read_source(path):
    """Читает файл, раскрывает .include, затем макросы. Возвращает список Line."""
    return expand_macros(read_with_includes(path))


def read_with_includes(path, seen=None):
    seen = seen or set()
    real = os.path.realpath(path)
    if real in seen:
        raise AsmError(f"рекурсивный .include {path}")
    seen = seen | {real}
    try:
        raw = open(path, encoding="utf-8").read().splitlines()
    except OSError as e:
        raise AsmError(f"не удалось открыть {path}: {e.strerror}")

    lines = []
    for i, text in enumerate(raw, 1):
        body = strip_comment(text)
        m = re.match(r"\.include\s+\"([^\"]+)\"", body, re.I)
        if m:
            inc = os.path.join(os.path.dirname(path), m.group(1))
            lines.extend(read_with_includes(inc, seen))
        else:
            lines.append(Line(path, i, text))
    return lines


def expand_macros(lines):
    macros, out, i = {}, [], 0
    while i < len(lines):
        ln = lines[i]
        body = strip_comment(ln.text)
        m = re.match(r"\.macro\s+(\w+)\s*(.*)$", body, re.I)
        if m:
            name = m.group(1).upper()
            params = [p.strip() for p in m.group(2).split(",") if p.strip()]
            block, i = [], i + 1
            while i < len(lines) and not re.match(r"\.endm\b", strip_comment(lines[i].text), re.I):
                block.append(lines[i])
                i += 1
            if i == len(lines):
                raise AsmError(f"{ln.where()}: .macro {name} без .endm")
            macros[name] = (params, block)
            i += 1
            continue
        mm = re.match(r"(?:(\w+)\s*:\s*)?(\w+)\b(.*)$", body)
        if mm and mm.group(2).upper() in macros:
            label, name, rest = mm.group(1), mm.group(2).upper(), mm.group(3)
            params, block = macros[name]
            args = split_operands(rest)
            if len(args) != len(params):
                raise AsmError(f"{ln.where()}: макрос {name} ждёт {len(params)} аргумент(ов), передано {len(args)}")
            if label:
                out.append(Line(ln.fname, ln.lineno, label + ":"))
            uniq = f"{len(out)}"
            for b in block:
                t = b.text
                for p, a in zip(params, args):
                    t = re.sub(r"\\" + re.escape(p) + r"\b", a, t)
                t = t.replace("\\@", uniq)           # уникальный суффикс для меток внутри макроса
                out.append(Line(ln.fname, ln.lineno, t + f"    ; <- {name}"))
            i += 1
            continue
        out.append(ln)
        i += 1
    return out


# --------------------------------------------------------------------------
# Псевдокоманды: раскрытие в реальные команды
# --------------------------------------------------------------------------
def expand_pseudo(mn, ops, symbols, first_pass, size_hint=None):
    """Возвращает список (мнемоника, операнды). size_hint — размер, выбранный на 1-м проходе."""
    if mn == "NOP":
        return [("ADD", ["R0", "R0", "R0"])]
    if mn == "MOV":
        need(mn, ops, 2)
        return [("ADD", [ops[0], ops[1], "R0"])]
    if mn == "CLR":
        need(mn, ops, 1)
        return [("ADD", [ops[0], "R0", "R0"])]
    if mn == "NEG":
        need(mn, ops, 2)
        return [("SUB", [ops[0], "R0", ops[1]])]
    if mn == "INC":
        need(mn, ops, 1)
        return [("ADDI", [ops[0], ops[0], "1"])]
    if mn == "DEC":
        need(mn, ops, 1)
        return [("ADDI", [ops[0], ops[0], "-1"])]
    if mn == "SUBI":
        need(mn, ops, 3)
        return [("ADDI", [ops[0], ops[1], f"-({ops[2]})"])]
    if mn == "B":
        need(mn, ops, 1)
        return [("JMP", ops)]
    if mn == "CALL":
        need(mn, ops, 1)
        return [("JAL", ops)]
    if mn == "RET":
        need(mn, ops, 0)
        return [("JR", ["R7"])]
    if mn == "BGT":
        need(mn, ops, 3)
        return [("BLT", [ops[1], ops[0], ops[2]])]
    if mn == "BLE":
        need(mn, ops, 3)
        return [("BGE", [ops[1], ops[0], ops[2]])]
    if mn == "BEQZ":
        need(mn, ops, 2)
        return [("BEQ", [ops[0], "R0", ops[1]])]
    if mn == "BNEZ":
        need(mn, ops, 2)
        return [("BNE", [ops[0], "R0", ops[1]])]
    if mn == "LI":
        need(mn, ops, 2)
        try:
            v = eval_expr(ops[1], symbols) & 0xFFFF
        except Unresolved:
            if not first_pass:
                raise
            v = None
        short = (v is not None and v <= 0xFF) if size_hint is None else (size_hint == 1)
        if short:
            return [("LLI", [ops[0], ops[1]])]
        return [("LLI", [ops[0], f"lo({ops[1]})"]), ("LUI", [ops[0], f"hi({ops[1]})"])]
    return [(mn, ops)]


def need(mn, ops, n):
    if len(ops) != n:
        raise AsmError(f"{mn}: нужно операндов {n}, указано {len(ops)}")


def parse_mem_operand(tok):
    """'imm(Rs)' | '(Rs)' | 'imm' -> (imm_text, reg)."""
    m = re.fullmatch(r"(.*)\(\s*(\w+)\s*\)", tok.strip())
    if m and re.fullmatch(r"(R[0-7]|ZERO|LR)", m.group(2).strip(), re.I):
        imm = m.group(1).strip() or "0"
        return imm, parse_reg(m.group(2))
    return tok, 0


def check_range(val, lo, hi, what):
    if not lo <= val <= hi:
        raise AsmError(f"{what} = {val} вне диапазона {lo}..{hi}")
    return val


def encode(mn, ops, pc, symbols):
    """Кодирует одну реальную команду в 16-битное слово."""
    E = lambda t: eval_expr(t, symbols)
    if mn in ALU_FUNCT:
        if mn == "NOT":
            need(mn, ops, 2)
            rd, rs1, rs2 = parse_reg(ops[0]), parse_reg(ops[1]), 0
        else:
            need(mn, ops, 3)
            rd, rs1, rs2 = (parse_reg(o) for o in ops)
        return (0x0 << 12) | (rd << 9) | (rs1 << 6) | (rs2 << 3) | ALU_FUNCT[mn]
    if mn not in OPS:
        raise AsmError(f"неизвестная команда «{mn}»")
    op = OPS[mn]
    if mn == "ADDI":
        need(mn, ops, 3)
        imm = check_range(E(ops[2]), -32, 31, "imm6")
        return (op << 12) | (parse_reg(ops[0]) << 9) | (parse_reg(ops[1]) << 6) | (imm & 0x3F)
    if mn in ("LLI", "LUI"):
        need(mn, ops, 2)
        imm = E(ops[1])
        if -128 <= imm < 0:
            imm &= 0xFF                       # LLI R1, -1  ->  0xFF
        check_range(imm, 0, 255, "imm8")
        return (op << 12) | (parse_reg(ops[0]) << 9) | imm
    if mn in ("LW", "SW"):
        need(mn, ops, 2)
        imm_t, base = parse_mem_operand(ops[1])
        imm = check_range(E(imm_t), -32, 31, "смещение")
        return (op << 12) | (parse_reg(ops[0]) << 9) | (base << 6) | (imm & 0x3F)
    if mn in BRANCHES:
        need(mn, ops, 3)
        off = E(ops[2]) - (pc + 1)
        if not -32 <= off <= 31:
            raise AsmError(f"{mn}: цель слишком далеко (смещение {off}, допустимо -32..31); "
                           f"используйте обратное условие и JMP")
        return (op << 12) | (parse_reg(ops[0]) << 9) | (parse_reg(ops[1]) << 6) | (off & 0x3F)
    if mn in ("JMP", "JAL"):
        need(mn, ops, 1)
        addr = check_range(E(ops[0]), 0, ROM_WORDS - 1, "адрес перехода")
        return (op << 12) | addr
    if mn == "JR":
        need(mn, ops, 1)
        return (op << 12) | (parse_reg(ops[0]) << 6)
    if mn == "WIN":
        need(mn, ops, 3)
        rd, rs1, rs2 = (parse_reg(o) for o in ops)
        return (op << 12) | (rd << 9) | (rs1 << 6) | (rs2 << 3)
    if mn == "HALT":
        need(mn, ops, 0)
        return HALT_WORD
    raise AsmError(f"неизвестная команда «{mn}»")


# --------------------------------------------------------------------------
# Два прохода
# --------------------------------------------------------------------------
LABEL_RE = re.compile(r"^([A-Za-z_]\w*)\s*:\s*(.*)$")
EQU_RE = re.compile(r"^(?:\.equ\s+([A-Za-z_]\w*)\s*,|([A-Za-z_]\w*)\s*=)\s*(.+)$", re.I)


def parse_ascii(arg):
    m = re.fullmatch(r'"((?:[^"\\]|\\.)*)"', arg.strip())
    if not m:
        raise AsmError(".ascii ждёт строку в кавычках")
    return [ord(c) for c in bytes(m.group(1), "utf-8").decode("unicode_escape")]


def assemble(lines):
    symbols = {}
    items = []        # (Line, section, addr, kind, payload)

    # ---------------- Проход 1 ----------------
    sec, pc = "text", {"text": 0, "data": 0}
    for ln in lines:
        body = strip_comment(ln.text)
        try:
            while True:
                m = LABEL_RE.match(body)
                if not m or m.group(1).upper() in ALU_FUNCT or m.group(1).upper() in OPS:
                    break
                name = m.group(1).upper()
                if name in symbols:
                    raise AsmError(f"метка {m.group(1)} определена повторно")
                symbols[name] = pc[sec]
                body = m.group(2).strip()
            if not body:
                continue
            m = EQU_RE.match(body)
            if m:
                name = (m.group(1) or m.group(2)).upper()
                try:
                    symbols[name] = eval_expr(m.group(3), symbols)
                except Unresolved as u:
                    raise AsmError(f".equ {name}: символ {u} должен быть определён выше")
                continue
            mm = re.match(r"(\S+)\s*(.*)$", body)
            mn, rest = mm.group(1).upper(), mm.group(2)
            ops = split_operands(rest)
            if mn == ".TEXT":
                sec = "text"
            elif mn == ".DATA":
                sec = "data"
            elif mn == ".ORG":
                pc[sec] = eval_expr(rest, symbols)
            elif mn == ".WORD":
                for o in ops:
                    items.append((ln, sec, pc[sec], "word", o))
                    pc[sec] += 1
            elif mn == ".SPACE":
                pc[sec] += eval_expr(rest, symbols)
            elif mn == ".ASCII":
                for ch in parse_ascii(rest):
                    items.append((ln, sec, pc[sec], "word", str(ch)))
                    pc[sec] += 1
            elif mn.startswith("."):
                raise AsmError(f"неизвестная директива {mn}")
            else:
                if sec != "text":
                    raise AsmError("команды можно писать только в секции .text")
                real = expand_pseudo(mn, ops, symbols, first_pass=True)
                items.append((ln, sec, pc[sec], "insn", (mn, ops, len(real))))
                pc[sec] += len(real)
        except AsmError as e:
            raise AsmError(f"{ln.where()}: {e}")
        except Unresolved as u:
            raise AsmError(f"{ln.where()}: неизвестный символ {u}")
    if pc["text"] > ROM_WORDS:
        raise AsmError(f"программа ({pc['text']} слов) не помещается в ROM ({ROM_WORDS})")
    if pc["data"] > RAM_WORDS:
        raise AsmError(f"данные ({pc['data']} слов) не помещаются в RAM ({RAM_WORDS})")

    # ---------------- Проход 2 ----------------
    rom = [HALT_WORD] * ROM_WORDS
    ram = [0] * RAM_WORDS
    rom_used = [False] * ROM_WORDS
    listing = []
    for ln, sec, addr, kind, payload in items:
        try:
            if kind == "word":
                v = eval_expr(payload, symbols) & 0xFFFF
                (rom if sec == "text" else ram)[addr] = v
                listing.append((sec, addr, [v], ln))
            else:
                mn, ops, size = payload
                real = expand_pseudo(mn, ops, symbols, first_pass=False, size_hint=size)
                words = []
                for k, (rmn, rops) in enumerate(real):
                    w = encode(rmn, rops, addr + k, symbols)
                    if rom_used[addr + k]:
                        raise AsmError(f"адрес 0x{addr + k:03X} занят дважды (проверьте .org)")
                    rom[addr + k] = w
                    rom_used[addr + k] = True
                    words.append(w)
                listing.append((sec, addr, words, ln))
        except Unresolved as u:
            raise AsmError(f"{ln.where()}: неизвестный символ {u}")
        except AsmError as e:
            raise AsmError(f"{ln.where()}: {e}")
    return rom, ram, symbols, listing, pc


# --------------------------------------------------------------------------
# Вывод
# --------------------------------------------------------------------------
def fields(w):
    """Двоичное слово с разбивкой по полям — для листинга."""
    op = w >> 12
    b = f"{w:016b}"
    if op in (0x0, 0xD):
        return f"{b[0:4]}_{b[4:7]}_{b[7:10]}_{b[10:13]}_{b[13:16]}"
    if op in (0x2, 0x3):
        return f"{b[0:4]}_{b[4:7]}_{b[7]}_{b[8:16]}"
    if op in (0xA, 0xB, 0xE):
        return f"{b[0:4]}_{b[4:16]}"
    return f"{b[0:4]}_{b[4:7]}_{b[7:10]}_{b[10:16]}"


def write_outputs(base, rom, ram, symbols, listing, used):
    os.makedirs(os.path.dirname(base) or ".", exist_ok=True)
    with open(base + ".rom.hex", "w") as f:
        f.writelines(f"{w:04x}\n" for w in rom)
    with open(base + ".rom.bin", "w") as f:
        f.writelines(f"{w:016b}\n" for w in rom)
    with open(base + ".ram.hex", "w") as f:
        f.writelines(f"{w:04x}\n" for w in ram)
    with open(base + ".ram.bin", "w") as f:
        f.writelines(f"{w:016b}\n" for w in ram)
    with open(base + ".lst", "w", encoding="utf-8") as f:
        f.write(f"; ROM: {used['text']} слов из {ROM_WORDS}, RAM: {used['data']} слов из {RAM_WORDS}\n")
        f.write("; сек адрес  hex   поля                     исходная строка\n")
        prev = None
        for sec, addr, words, ln in listing:
            for k, w in enumerate(words):
                src = ln.text.rstrip() if (k == 0 and ln is not prev) else ""
                prev = ln
                tag = "T" if sec == "text" else "D"
                f.write(f"  {tag}  {addr + k:04X}  {w:04X}  {fields(w) if tag == 'T' else f'{w:016b}':<24} {src}\n")
        f.write("\n; Символы\n")
        for k in sorted(symbols, key=lambda s: symbols[s]):
            f.write(f";   {k:<20} = {symbols[k]} (0x{symbols[k] & 0xFFFF:04X})\n")


def main(argv=None):
    ap = argparse.ArgumentParser(description="Ассемблер TTT-16")
    ap.add_argument("src", help="исходный файл .asm")
    ap.add_argument("-o", "--out", help="база имени выходных файлов (по умолчанию build/<имя>)")
    args = ap.parse_args(argv)
    base = args.out or os.path.join("build", os.path.splitext(os.path.basename(args.src))[0])
    try:
        rom, ram, symbols, listing, used = assemble(read_source(args.src))
    except AsmError as e:
        print(f"ошибка: {e}", file=sys.stderr)
        return 1
    write_outputs(base, rom, ram, symbols, listing, used)
    print(f"{args.src}: {used['text']} слов кода, {used['data']} слов данных -> {base}.rom.hex/.bin, .ram.hex/.bin, .lst")
    return 0


if __name__ == "__main__":
    sys.exit(main())
