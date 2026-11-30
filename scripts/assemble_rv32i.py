#!/usr/bin/env python3
"""Assemble the RV32I/Zicsr instruction subset used by software/programs."""

import argparse
import difflib
import re
import sys
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
PROGRAM_DIR = ROOT / "software" / "programs"
NOP = 0x00000013

REGISTERS = {
    "zero": 0, "ra": 1, "sp": 2, "gp": 3, "tp": 4,
    "t0": 5, "t1": 6, "t2": 7, "s0": 8, "fp": 8, "s1": 9,
    "a0": 10, "a1": 11, "a2": 12, "a3": 13, "a4": 14, "a5": 15,
    "a6": 16, "a7": 17, "s2": 18, "s3": 19, "s4": 20,
    "s5": 21, "s6": 22, "s7": 23, "s8": 24, "s9": 25,
    "s10": 26, "s11": 27, "t3": 28, "t4": 29, "t5": 30, "t6": 31,
}

CSRS = {
    "mstatus": 0x300, "misa": 0x301, "mie": 0x304, "mtvec": 0x305,
    "mscratch": 0x340, "mepc": 0x341, "mcause": 0x342,
    "mtval": 0x343, "mip": 0x344,
}

R_OPS = {
    "add": (0x00, 0x0), "sub": (0x20, 0x0),
    "sll": (0x00, 0x1), "slt": (0x00, 0x2), "sltu": (0x00, 0x3),
    "xor": (0x00, 0x4), "srl": (0x00, 0x5), "sra": (0x20, 0x5),
    "or": (0x00, 0x6), "and": (0x00, 0x7),
}

I_OPS = {
    "addi": (0x0, 0x13), "slti": (0x2, 0x13), "sltiu": (0x3, 0x13),
    "xori": (0x4, 0x13), "ori": (0x6, 0x13), "andi": (0x7, 0x13),
}

LOADS = {
    "lb": (0x0, 0), "lh": (0x1, 1), "lw": (0x2, 2),
    "lbu": (0x4, 0), "lhu": (0x5, 1),
}

STORES = {"sb": (0x0, 0), "sh": (0x1, 1), "sw": (0x2, 2)}

BRANCHES = {
    "beq": 0x0, "bne": 0x1, "blt": 0x4,
    "bge": 0x5, "bltu": 0x6, "bgeu": 0x7,
}

CSR_OPS = {
    "csrrw": 0x1, "csrrs": 0x2, "csrrc": 0x3,
    "csrrwi": 0x5, "csrrsi": 0x6, "csrrci": 0x7,
}


def fail(path, line_number, message):
    raise ValueError("{}:{}: {}".format(path.name, line_number, message))


def strip_comment(text):
    for marker in ("#", "//"):
        text = text.split(marker, 1)[0]
    return text.strip()


def parse_integer(token, path, line_number):
    token = token.strip().replace("_", "")
    try:
        return int(token, 0)
    except ValueError:
        fail(path, line_number, "invalid integer '{}'".format(token))


def expand_rept(lines, path):
    output = []
    stack = []
    for line_number, raw in lines:
        text = strip_comment(raw)
        match = re.match(r"^\.rept\s+(.+)$", text, re.IGNORECASE)
        if match:
            count = parse_integer(match.group(1), path, line_number)
            if count < 0 or count > 4096:
                fail(path, line_number, ".rept count must be between 0 and 4096")
            stack.append((count, line_number, []))
            continue
        if re.match(r"^\.endr\b", text, re.IGNORECASE):
            if not stack:
                fail(path, line_number, ".endr without matching .rept")
            count, start_line, body = stack.pop()
            repeated = body * count
            if stack:
                stack[-1][2].extend(repeated)
            else:
                output.extend(repeated)
            continue
        if stack:
            stack[-1][2].append((line_number, raw))
        else:
            output.append((line_number, raw))
    if stack:
        _, line_number, _ = stack[-1]
        fail(path, line_number, "unterminated .rept block")
    return output


def take_labels(text, pc, labels, path, line_number):
    while True:
        match = re.match(r"^\s*([A-Za-z_.$][A-Za-z0-9_.$]*):", text)
        if not match:
            return text.strip()
        name = match.group(1)
        if name in labels:
            fail(path, line_number, "duplicate label '{}'".format(name))
        labels[name] = pc
        text = text[match.end():]


def assemble_source(path):
    source_lines = list(enumerate(path.read_text(encoding="utf-8").splitlines(), 1))
    expanded = expand_rept(source_lines, path)
    labels = {}
    instructions = []
    pc = 0

    for line_number, raw in expanded:
        text = take_labels(strip_comment(raw), pc, labels, path, line_number)
        if not text:
            continue
        if text.startswith("."):
            directive, _, argument = text.partition(" ")
            directive = directive.lower()
            argument = argument.strip()
            if directive in (".text", ".globl", ".global", ".type", ".size"):
                continue
            if directive == ".org":
                target = parse_integer(argument, path, line_number)
                if target < pc or target & 3:
                    fail(path, line_number, ".org must be aligned and not move backward")
                while pc < target:
                    instructions.append((pc, "nop", line_number))
                    pc += 4
                continue
            fail(path, line_number, "unsupported directive '{}'".format(directive))
        instructions.append((pc, text, line_number))
        pc += 4
        if pc > 4096:
            fail(path, line_number, "program exceeds the 4 KiB instruction memory")

    encoded = []
    for address, text, line_number in instructions:
        encoded.append(encode_instruction(
            text, address, labels, path, line_number
        ))
    return encoded


def split_instruction(text, path, line_number):
    match = re.match(r"^([A-Za-z.]+)(?:\s+(.*))?$", text)
    if not match:
        fail(path, line_number, "invalid instruction syntax")
    mnemonic = match.group(1).lower()
    operands_text = match.group(2) or ""
    operands = [part.strip() for part in operands_text.split(",")]
    if not operands_text:
        operands = []
    if any(not operand for operand in operands):
        fail(path, line_number, "empty operand")
    return mnemonic, operands


def require_operands(mnemonic, operands, count, path, line_number):
    if len(operands) != count:
        fail(path, line_number, "{} expects {} operand(s)".format(mnemonic, count))


def parse_register(token, path, line_number):
    name = token.strip().lower()
    if name in REGISTERS:
        return REGISTERS[name]
    match = re.match(r"^x(\d+)$", name)
    if match:
        number = int(match.group(1))
        if 0 <= number <= 31:
            return number
    fail(path, line_number, "invalid register '{}'".format(token))


def parse_csr(token, path, line_number):
    name = token.strip().lower()
    if name in CSRS:
        return CSRS[name]
    value = parse_integer(name, path, line_number)
    if 0 <= value <= 0xFFF:
        return value
    fail(path, line_number, "CSR address is outside 12 bits")


def parse_memory_operand(token, path, line_number):
    match = re.match(r"^\s*([+-]?(?:0[xX][0-9a-fA-F_]+|\d+))?\s*\(\s*([^()]+)\s*\)\s*$",
                     token)
    if not match:
        fail(path, line_number, "expected offset(base) memory operand")
    offset = parse_integer(match.group(1) or "0", path, line_number)
    base = parse_register(match.group(2), path, line_number)
    return offset, base


def relative_target(token, pc, labels, path, line_number):
    target = token.strip()
    if target in labels:
        return labels[target] - pc
    return parse_integer(target, path, line_number)


def signed_immediate(value, bits, name, path, line_number):
    minimum = -(1 << (bits - 1))
    maximum = (1 << (bits - 1)) - 1
    if value < minimum or value > maximum:
        fail(path, line_number,
             "{} immediate {} is outside {}-bit signed range".format(name, value, bits))
    return value & ((1 << bits) - 1)


def encode_r(funct7, rs2, rs1, funct3, rd, opcode=0x33):
    return ((funct7 << 25) | (rs2 << 20) | (rs1 << 15) |
            (funct3 << 12) | (rd << 7) | opcode)


def encode_i(immediate, rs1, funct3, rd, opcode):
    return ((immediate & 0xFFF) << 20) | (rs1 << 15) | (funct3 << 12) | (rd << 7) | opcode


def encode_s(immediate, rs2, rs1, funct3):
    immediate &= 0xFFF
    return (((immediate >> 5) << 25) | (rs2 << 20) | (rs1 << 15) |
            (funct3 << 12) | ((immediate & 0x1F) << 7) | 0x23)


def encode_b(immediate, rs2, rs1, funct3):
    immediate &= 0x1FFF
    return ((((immediate >> 12) & 1) << 31) |
            (((immediate >> 5) & 0x3F) << 25) |
            (rs2 << 20) | (rs1 << 15) | (funct3 << 12) |
            (((immediate >> 1) & 0xF) << 8) |
            (((immediate >> 11) & 1) << 7) | 0x63)


def encode_j(immediate, rd):
    immediate &= 0x1FFFFF
    return ((((immediate >> 20) & 1) << 31) |
            (((immediate >> 1) & 0x3FF) << 21) |
            (((immediate >> 11) & 1) << 20) |
            (((immediate >> 12) & 0xFF) << 12) |
            (rd << 7) | 0x6F)


def parse_fence_set(token, path, line_number):
    mask = 0
    for character in token.lower():
        if character == "-":
            continue
        if character not in "iorw":
            fail(path, line_number, "invalid FENCE predecessor/successor set")
        mask |= {"i": 8, "o": 4, "r": 2, "w": 1}[character]
    return mask


def encode_instruction(text, pc, labels, path, line_number):
    mnemonic, operands = split_instruction(text, path, line_number)

    if mnemonic == "nop":
        require_operands(mnemonic, operands, 0, path, line_number)
        return NOP

    if mnemonic in R_OPS:
        require_operands(mnemonic, operands, 3, path, line_number)
        rd, rs1, rs2 = [parse_register(item, path, line_number) for item in operands]
        funct7, funct3 = R_OPS[mnemonic]
        return encode_r(funct7, rs2, rs1, funct3, rd)

    if mnemonic in I_OPS:
        require_operands(mnemonic, operands, 3, path, line_number)
        rd = parse_register(operands[0], path, line_number)
        rs1 = parse_register(operands[1], path, line_number)
        immediate = parse_integer(operands[2], path, line_number)
        funct3, opcode = I_OPS[mnemonic]
        immediate = signed_immediate(immediate, 12, mnemonic, path, line_number)
        return encode_i(immediate, rs1, funct3, rd, opcode)

    if mnemonic in ("slli", "srli", "srai"):
        require_operands(mnemonic, operands, 3, path, line_number)
        rd = parse_register(operands[0], path, line_number)
        rs1 = parse_register(operands[1], path, line_number)
        shift = parse_integer(operands[2], path, line_number)
        if not 0 <= shift <= 31:
            fail(path, line_number, "shift amount must be in the range 0..31")
        upper = 0x400 if mnemonic == "srai" else 0
        funct3 = 0x1 if mnemonic == "slli" else 0x5
        return encode_i(upper | shift, rs1, funct3, rd, 0x13)

    if mnemonic in ("lui", "auipc"):
        require_operands(mnemonic, operands, 2, path, line_number)
        rd = parse_register(operands[0], path, line_number)
        immediate = parse_integer(operands[1], path, line_number)
        if immediate < -(1 << 19) or immediate > 0xFFFFF:
            fail(path, line_number, "upper immediate is outside 20-bit range")
        opcode = 0x37 if mnemonic == "lui" else 0x17
        return ((immediate & 0xFFFFF) << 12) | (rd << 7) | opcode

    if mnemonic in LOADS:
        require_operands(mnemonic, operands, 2, path, line_number)
        rd = parse_register(operands[0], path, line_number)
        immediate, rs1 = parse_memory_operand(operands[1], path, line_number)
        immediate = signed_immediate(immediate, 12, mnemonic, path, line_number)
        funct3, _ = LOADS[mnemonic]
        return encode_i(immediate, rs1, funct3, rd, 0x03)

    if mnemonic in STORES:
        require_operands(mnemonic, operands, 2, path, line_number)
        rs2 = parse_register(operands[0], path, line_number)
        immediate, rs1 = parse_memory_operand(operands[1], path, line_number)
        immediate = signed_immediate(immediate, 12, mnemonic, path, line_number)
        funct3, _ = STORES[mnemonic]
        return encode_s(immediate, rs2, rs1, funct3)

    if mnemonic in BRANCHES:
        require_operands(mnemonic, operands, 3, path, line_number)
        rs1 = parse_register(operands[0], path, line_number)
        rs2 = parse_register(operands[1], path, line_number)
        immediate = relative_target(operands[2], pc, labels, path, line_number)
        if immediate & 1:
            fail(path, line_number, "branch target must be 2-byte aligned")
        immediate = signed_immediate(immediate, 13, mnemonic, path, line_number)
        funct3 = BRANCHES[mnemonic]
        return encode_b(immediate, rs2, rs1, funct3)

    if mnemonic == "jal":
        if len(operands) == 1:
            rd = 1
            target_operand = operands[0]
        elif len(operands) == 2:
            rd = parse_register(operands[0], path, line_number)
            target_operand = operands[1]
        else:
            fail(path, line_number, "jal expects target or rd,target")
        immediate = relative_target(target_operand, pc, labels, path, line_number)
        if immediate & 1:
            fail(path, line_number, "JAL target must be 2-byte aligned")
        immediate = signed_immediate(immediate, 21, mnemonic, path, line_number)
        return encode_j(immediate, rd)

    if mnemonic == "jalr":
        if len(operands) == 2:
            rd = parse_register(operands[0], path, line_number)
            immediate, rs1 = parse_memory_operand(operands[1], path, line_number)
        elif len(operands) == 3:
            rd = parse_register(operands[0], path, line_number)
            rs1 = parse_register(operands[1], path, line_number)
            immediate = parse_integer(operands[2], path, line_number)
        else:
            fail(path, line_number, "jalr expects rd,offset(base) or rd,rs1,offset")
        immediate = signed_immediate(immediate, 12, mnemonic, path, line_number)
        return encode_i(immediate, rs1, 0, rd, 0x67)

    if mnemonic in CSR_OPS:
        require_operands(mnemonic, operands, 3, path, line_number)
        rd = parse_register(operands[0], path, line_number)
        csr = parse_csr(operands[1], path, line_number)
        if mnemonic.endswith("i"):
            source = parse_integer(operands[2], path, line_number)
            if not 0 <= source <= 31:
                fail(path, line_number, "CSR immediate source must be in the range 0..31")
        else:
            source = parse_register(operands[2], path, line_number)
        return (csr << 20) | (source << 15) | (CSR_OPS[mnemonic] << 12) | (rd << 7) | 0x73

    if mnemonic in ("ecall", "ebreak", "mret"):
        require_operands(mnemonic, operands, 0, path, line_number)
        return {"ecall": 0x00000073, "ebreak": 0x00100073,
                "mret": 0x30200073}[mnemonic]

    if mnemonic == "fence":
        if len(operands) == 0:
            predecessor = 0xF
            successor = 0xF
        elif len(operands) == 2:
            predecessor = parse_fence_set(operands[0], path, line_number)
            successor = parse_fence_set(operands[1], path, line_number)
        else:
            fail(path, line_number, "fence expects no operands or predecessor,successor")
        return (predecessor << 24) | (successor << 20) | 0x0F

    fail(path, line_number, "unsupported instruction '{}'".format(mnemonic))


def format_image(words):
    return "".join("{:08x}\n".format(word & 0xFFFFFFFF) for word in words)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--check", action="store_true",
                      help="verify source matches existing .hex files (default)")
    mode.add_argument("--regenerate", action="store_true",
                      help="verify images match, then rewrite them canonically")
    mode.add_argument("--update", action="store_true",
                      help="explicitly replace .hex files from source")
    args = parser.parse_args()

    sources = sorted(PROGRAM_DIR.glob("*.s"))
    if not sources:
        parser.error("no assembly sources found under {}".format(PROGRAM_DIR))

    assembled = []
    total_words = 0
    try:
        for source in sources:
            words = assemble_source(source)
            image = format_image(words)
            output = source.with_suffix(".hex")
            if not args.update:
                if not output.is_file():
                    raise ValueError("{}: missing generated image".format(output.name))
                existing = output.read_text(encoding="ascii")
                if existing != image:
                    diff = difflib.unified_diff(
                        existing.splitlines(), image.splitlines(),
                        fromfile=output.name, tofile="assembled " + output.name,
                        lineterm=""
                    )
                    raise ValueError(
                        "{} differs from source; inspect the diff and use --update "
                        "only for intentional program changes:\n{}".format(
                            output.name, "\n".join(diff)
                        )
                    )
            assembled.append((output, image, len(words)))
            total_words += len(words)
    except (OSError, UnicodeError, ValueError) as error:
        print("ASSEMBLY FAILED: {}".format(error), file=sys.stderr)
        return 1

    if args.update:
        for output, image, _ in assembled:
            output.write_text(image, encoding="ascii")
        print("Updated {} RV32I hex images ({} instructions).".format(
            len(assembled), total_words
        ))
    elif args.regenerate:
        for output, image, _ in assembled:
            output.write_text(image, encoding="ascii")
        print("Verified and regenerated {} RV32I hex images ({} instructions).".format(
            len(assembled), total_words
        ))
    else:
        print("Verified {} RV32I hex images ({} instructions).".format(
            len(assembled), total_words
        ))
    return 0


if __name__ == "__main__":
    sys.exit(main())
