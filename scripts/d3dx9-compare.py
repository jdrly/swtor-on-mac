"""Compares three builds of d3dx9_43.dll (x86_64 PE): the engine's (reference), our stock
rebuild and our patched rebuild (scripts/build-d3dx9.sh runs it before stripping).

    python3 -I scripts/d3dx9-compare.py MINGW_BIN ENGINE_DLL STOCK_DLL PATCHED_DLL

MINGW_BIN is llvm-mingw's bin (llvm-objdump, llvm-readobj). Each pair is compared in its
exports, its imports (each DLL's symbols, delay-loaded ones too), and every function (the
symbols of the code, from the COFF symbol table that the debug build keeps, and the import
thunks): its code, disassembled, with every address it uses named by what is there (a
symbol and the offset into it, or an offset inside the function itself) instead of its value,
which moves with the layout; the instructions, registers, immediates and offsets are compared
as they are. Two kinds of operand are named instead (see functions()): assert()'s line numbers
and the relay entry points' descriptor offsets.
Engine vs stock (is the toolchain right?): all of that the same.
Stock vs patched (do the patches change only what they should?): exports the same, imports the
same plus exactly PATCHED_IMPORTS, and the functions that differ are exactly PATCHED_ONLY (all
of them, so a patch that didn't apply shows too).
Exits non-zero otherwise.
"""
import bisect
import re
import struct
import subprocess
import sys

# what the patches change (with what they are inlined into):
# d3dx9-fixed-copies.patch: the setters' copies (set_value, set_matrix, SetVector,
#   SetVectorArray, and set_matrix inlined into SetMatrix, SetMatrixArray and
#   SetMatrixPointerArray) and the constant store (regstore_set_values, inlined into
#   regstore_set_data, set_constants and d3dx_create_param_eval);
# d3dx9-clean-constant-tables.patch: d3dx_param_eval_set_shader_constants;
# d3dx9-counters.patch: its counting points (CommitChanges, BeginPass, GetParameterBySemantic,
#   execute_preshader, set_constants, set_constants_device, the skip above), the variable read
#   at effect creation (inlined into D3DXCreateEffectEx), the line it writes (d3dx_counters_tick,
#   and wine_dbg_printf, Wine's MESSAGE) and the import thunks of its three kernel32 calls;
# d3dx9-equal-sets.patch: param_set_data and the setters that call it (SetValue, SetBool,
#   SetFloatArray, SetVector, SetVectorArray, SetMatrix), its variable read with the counters'
# d3dx9-scene-scale.patch: adjust_scene_vector (and its helpers compute_scene_scale_dims,
#   read_scene_scale_cache, write_scene_scale_cache), called by SetVector, cache invalidation in
#   OnLostDevice, OnResetDevice and D3DXCreateEffectEx, and parsing in D3DXCreateEffectEx
PATCHED_ONLY = {
    "adjust_scene_vector", "compute_scene_scale_dims", "read_scene_scale_cache", "write_scene_scale_cache",
    "d3dx_effect_OnLostDevice", "d3dx_effect_OnResetDevice",
    "set_value", "set_matrix", "d3dx_effect_SetVector", "d3dx_effect_SetVectorArray", "d3dx_effect_SetMatrix",
    "d3dx_effect_SetMatrixArray", "d3dx_effect_SetMatrixPointerArray", "regstore_set_values", "regstore_set_data",
    "set_constants", "d3dx_create_param_eval",
    "d3dx_param_eval_set_shader_constants",
    "d3dx_effect_CommitChanges", "d3dx_effect_BeginPass", "d3dx_effect_GetParameterBySemantic", "execute_preshader",
    "set_constants_device", "D3DXCreateEffectEx", "d3dx_counters_tick", "wine_dbg_printf",
    "thunk GetEnvironmentVariableA", "thunk QueryPerformanceCounter", "thunk QueryPerformanceFrequency",
    "param_set_data", "d3dx_effect_SetValue", "d3dx_effect_SetBool", "d3dx_effect_SetFloatArray",
}
# the imports d3dx9-counters.patch adds: reading its variable and the performance counter
PATCHED_IMPORTS = {("kernel32.dll", "GetEnvironmentVariableA"), ("kernel32.dll", "QueryPerformanceCounter"),
                   ("kernel32.dll", "QueryPerformanceFrequency")}


def run(*args):
    return subprocess.run(args, capture_output=True, text=True, check=True).stdout


def exports(tools, path):
    out = run(f"{tools}/llvm-readobj", "--coff-exports", path)
    return sorted(zip(re.findall(r"Ordinal: (\d+)", out), re.findall(r"Name: (\S*)", out)))


def imports(tools, path):
    found, dll = set(), None
    for line in run(f"{tools}/llvm-readobj", "--coff-imports", path).splitlines():
        m = re.match(r"\s*Name: (\S+)$", line)
        if m:
            dll = m.group(1).lower()
        m = re.match(r"\s*Symbol: (\S+)", line)
        if m:
            found.add((dll, m.group(1)))
    return found


IMAGE_BASE = 0x180000000


def symbols(tools, path):
    """The image's symbols (COFF symbol table, code and data) and its sections' starts, as a
    sorted list of (address, name): what a target address is named after."""
    found = [(IMAGE_BASE, "__ImageBase")]
    for line in run(f"{tools}/llvm-nm", "-n", path).splitlines():
        m = re.match(r"^([0-9a-f]+) \S (.+)$", line)
        if m:
            found.append((int(m.group(1), 16), m.group(2)))
    for line in run(f"{tools}/llvm-objdump", "-h", path).splitlines():
        m = re.match(r"^\s*\d+ (\S+)\s+[0-9a-f]+ ([0-9a-f]+)", line)
        if m:
            found.append((int(m.group(2), 16), m.group(1)))
    return sorted(found)


def image(path):
    """read(address, size): the bytes of the PE image at an address (from its section table)."""
    data = open(path, "rb").read()
    pe = struct.unpack_from("<I", data, 0x3c)[0]
    count, opt = struct.unpack_from("<HxxxxxxxxxxxxH", data, pe + 6)
    sections = []
    for k in range(count):
        o = pe + 24 + opt + 40 * k
        vsize, va, rsize, raw = struct.unpack_from("<IIII", data, o + 8)
        sections.append((IMAGE_BASE + va, min(vsize, rsize), raw))

    def read(addr, size):
        for va, n, raw in sections:
            if va <= addr and addr + size <= va + n:
                return data[raw + addr - va:raw + addr - va + size]
        return b""
    return read


def named(syms, addr, func):
    """An address by what it is: <symbol+offset> after the nearest symbol at or before it; a
    string literal (named after its text, which holds build paths) as <string>. Data without a
    symbol of its own after a string literal moves with the strings before it, so it is named by
    its content: a switch table of the function (func: read, start, end) by the branch
    destinations its entries give (32-bit offsets from the table, each a point in the function,
    as an offset from its start), anything else by its first four 32-bit words, those that are
    an address in the image (an RVA, as in the linker's delay-load descriptor) as "rva"."""
    i = bisect.bisect_right(syms, (addr, "\uffff")) - 1
    a, name = syms[i]
    if not name.startswith("??_C@"):
        return f"<{name}+{addr - a:#x}>"
    if addr == a:
        return "<string>"
    read, start, end = func
    dests = []
    while len(dests) < 4096:
        entry = read(addr + 4 * len(dests), 4)
        dest = addr + struct.unpack("<i", entry)[0] if len(entry) == 4 else -1
        if not start <= dest < end:
            break
        dests.append(f"{dest - start:#x}")
    if dests:
        return f"<switch table {','.join(dests)}>"
    words = struct.unpack("<4I", read(addr, 16).ljust(16, b"\0"))
    return "<data " + " ".join("rva" if w and read(IMAGE_BASE + w, 1) else f"{w:08x}" for w in words) + ">"


def normalize(insn, syms, func):
    """An instruction without what moves with the layout: the RIP-relative displacements, and
    each image address (a target of a call or branch, or of a RIP-relative operand, which objdump
    prints as a comment) by what it is (named). Immediates, stack and structure offsets and
    registers stay."""
    insn = re.sub(r"\[rip [+-] 0x[0-9a-f]+\]", "[rip + X]", insn)
    insn = re.sub(r"\b0x(18[0-9a-f]{7})\b(\s*<[^>]*>)?", lambda m: named(syms, int(m.group(1), 16), func), insn)
    return re.sub(r"\s+", " ", insn).strip()


ASSERT_CALL = "call qword ptr [rip + X] # <__imp__assert+0x0>"


def functions(tools, path):
    """{name: [normalized instructions]}, each symbol of the code from its label to the next, so
    every instruction objdump disassembles (all executable sections) is in one of them; any before
    the first label in "(no symbol)". Static functions of the same name in several files are
    concatenated in link order. An import thunk (an indirect jump through __imp_<name>, after int3
    padding or another thunk) is a function of its own, "thunk <name>", and the code after the
    last thunk (the delay-load helper's stubs, which have no symbol) belongs to that one.
    A branch or call to a target inside its own function becomes <.+offset> from the function's
    start (objdump names it after the nearest symbol before it, which can be an earlier one).
    Two operands are named instead of compared, the only ones that depend on what is around the
    function rather than on its code: the line number assert() gets (mov r8d, <line> before the
    call to _assert; a patch moves the lines below it) and the descriptor offset a relay entry
    point passes (mov edx in __wine_spec_relay_entry_point_<n>, winebuild's +relay entries)."""
    regions = [["(no symbol)", None, []]]   # [name, start address, [(address, instruction)]]
    for line in run(f"{tools}/llvm-objdump", "-d", "--no-show-raw-insn", "-M", "intel", path).splitlines():
        m = re.match(r"^([0-9a-f]+) <(.+)>:$", line)
        if m:
            regions.append([m.group(2), int(m.group(1), 16), []])
            continue
        m = re.match(r"^\s*([0-9a-f]+):\s+(.*)$", line)
        if m:
            addr, insn = int(m.group(1), 16), m.group(2)
            cur = regions[-1]
            t = re.match(r"jmp\s+qword ptr \[rip \+ 0x[0-9a-f]+\]\s+# 0x[0-9a-f]+ <__imp_([^>+]+)>$", insn)
            if t and cur[2] and (cur[2][-1][1].strip() == "int3" or cur[0].startswith("thunk ")):
                regions.append([f"thunk {t.group(1)}", addr, []])
                cur = regions[-1]
            if cur[1] is None:
                cur[1] = addr
            cur[2].append((addr, insn))
    funcs, syms, read = {}, symbols(tools, path), image(path)
    for i, (name, start, insns) in enumerate(regions):
        if not insns:
            continue
        end = next((r[1] for r in regions[i + 1:] if r[1] is not None), insns[-1][0] + 1)
        out = funcs.setdefault(name, [])
        for addr, insn in insns:
            t = re.search(r"\b0x(18[0-9a-f]{7}) <[^>]*>", insn)
            if t and not insn.lstrip().startswith(("lea", "mov")) and "[rip" not in insn and start <= int(t.group(1), 16) < end:
                insn = insn[:t.start()] + f"<.+{int(t.group(1), 16) - start:#x}>" + insn[t.end():]
            out.append(normalize(insn, syms, (read, start, end)))
    for name, out in funcs.items():
        for k in range(len(out)):
            if out[k].startswith("mov r8d, ") and k + 1 < len(out) and out[k + 1] == ASSERT_CALL:
                out[k] = "mov r8d, <assert line>"
            elif name.startswith("__wine_spec_relay_entry_point_") and out[k].startswith("mov edx, "):
                out[k] = "mov edx, <relay descriptor>"
    return funcs


def differing(a, b):
    return sorted(n for n in set(a) | set(b) if a.get(n) != b.get(n))


def main():
    tools, engine, stock, patched = sys.argv[1:5]
    ok = True
    e, s, p = (exports(tools, f) for f in (engine, stock, patched))
    if not e == s == p:
        print(f"exports differ: engine/stock {sorted(set(e) ^ set(s))[:10]}, stock/patched {sorted(set(s) ^ set(p))[:10]}")
        ok = False
    else:
        print(f"exports: {len(e)}, the same in all three")
    e, s, p = (imports(tools, f) for f in (engine, stock, patched))
    if e != s:
        print(f"stock rebuild vs engine: imports differ: {sorted(e ^ s)[:10]}")
        ok = False
    if p != s | PATCHED_IMPORTS or s & PATCHED_IMPORTS:
        print(f"patched vs stock: imports differ: {sorted(s ^ p)[:10]} (expected added: {sorted(PATCHED_IMPORTS)})")
        ok = False
    elif e == s:
        print(f"imports: {len(e)}, the same in the engine's and the stock rebuild, the patched one with "
              + ", ".join(f"{d}!{n}" for d, n in sorted(PATCHED_IMPORTS)))
    fe, fs, fp = (functions(tools, f) for f in (engine, stock, patched))
    print(f"functions: engine {len(fe)}, stock {len(fs)}, patched {len(fp)}")
    d = differing(fe, fs)
    if d or not fe:
        print(f"stock rebuild vs engine: {len(d)} function(s) differ in code: {d[:10]}")
        ok = False
    else:
        print("stock rebuild vs engine: every function's code the same (addresses aside)")
    d = differing(fs, fp)
    if set(d) != PATCHED_ONLY:
        print(f"patched vs stock: functions that differ: {d} (expected: {sorted(PATCHED_ONLY)})")
        ok = False
    else:
        print("patched vs stock: only these differ: " + ", ".join(
            f"{n} ({len(fs.get(n, []))} -> {len(fp.get(n, []))} instructions)" for n in d))
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
