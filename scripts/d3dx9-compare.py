"""Compares three builds of d3dx9_43.dll (x86_64 PE): the engine's (reference), our stock
rebuild and our patched rebuild (scripts/build-d3dx9.sh runs it before stripping).

    python3 -I scripts/d3dx9-compare.py MINGW_BIN ENGINE_DLL STOCK_DLL PATCHED_DLL

MINGW_BIN is llvm-mingw's bin (llvm-objdump, llvm-readobj). Each pair is compared in its
exports, its imports (each DLL's symbols, delay-loaded ones too), and every function (the
symbols of the code, from the COFF symbol table that the debug build keeps, and the import
thunks): its code, disassembled, without the image addresses and RIP-relative displacements
(they move with the layout), so what is left is the instructions with their registers,
immediates and offsets, the functions called and the branches inside each function. Two kinds of
operand are named instead (see functions()): assert()'s line numbers and the relay entry
points' descriptor offsets.
Engine vs stock (is the toolchain right?): all of that the same.
Stock vs patched (do the patches change only what they should?): exports the same, imports the
same plus exactly PATCHED_IMPORTS, and the functions that differ are exactly PATCHED_ONLY (all
of them, so a patch that didn't apply shows too).
Exits non-zero otherwise.
"""
import re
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
#   and wine_dbg_printf, Wine's MESSAGE) and the import thunks of its three kernel32 calls
PATCHED_ONLY = {
    "set_value", "set_matrix", "d3dx_effect_SetVector", "d3dx_effect_SetVectorArray", "d3dx_effect_SetMatrix",
    "d3dx_effect_SetMatrixArray", "d3dx_effect_SetMatrixPointerArray", "regstore_set_values", "regstore_set_data",
    "set_constants", "d3dx_create_param_eval",
    "d3dx_param_eval_set_shader_constants",
    "d3dx_effect_CommitChanges", "d3dx_effect_BeginPass", "d3dx_effect_GetParameterBySemantic", "execute_preshader",
    "set_constants_device", "D3DXCreateEffectEx", "d3dx_counters_tick", "wine_dbg_printf",
    "thunk GetEnvironmentVariableA", "thunk QueryPerformanceCounter", "thunk QueryPerformanceFrequency",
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


def normalize(insn):
    """An instruction without what moves with the layout: the image addresses (targets of calls
    and branches, and of RIP-relative operands, which objdump also prints as a comment) and the
    RIP-relative displacements. Immediates, stack and structure offsets and registers stay, and
    so do the symbols targets are in, with the offset into them."""
    insn = re.sub(r"<\?\?_C@[^>]*>", "<string>", insn)            # string literals (named after their text: build paths)
    insn = re.sub(r"\[rip [+-] 0x[0-9a-f]+\]", "[rip + X]", insn)  # RIP-relative displacements
    insn = re.sub(r"\b0x18[0-9a-f]{7}\b", "", insn)               # image addresses (base 0x180000000)
    insn = re.sub(r"#\s*$", "", insn)                              # a comment of an address alone
    return re.sub(r"\s+", " ", insn).strip()


ASSERT_CALL = "call qword ptr [rip + X] # <__imp__assert>"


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
            t = re.match(r"jmp\s+qword ptr \[rip \+ 0x[0-9a-f]+\]\s+# 0x[0-9a-f]+ <__imp_(.+)>$", insn)
            if t and cur[2] and (cur[2][-1][1].strip() == "int3" or cur[0].startswith("thunk ")):
                regions.append([f"thunk {t.group(1)}", addr, []])
                cur = regions[-1]
            if cur[1] is None:
                cur[1] = addr
            cur[2].append((addr, insn))
    funcs = {}
    for i, (name, start, insns) in enumerate(regions):
        if not insns:
            continue
        end = next((r[1] for r in regions[i + 1:] if r[1] is not None), insns[-1][0] + 1)
        out = funcs.setdefault(name, [])
        for addr, insn in insns:
            t = re.search(r"\b0x(18[0-9a-f]{7}) <[^>]*>", insn)
            if t and not insn.lstrip().startswith(("lea", "mov")) and "[rip" not in insn and start <= int(t.group(1), 16) < end:
                insn = insn[:t.start()] + f"<.+{int(t.group(1), 16) - start:#x}>" + insn[t.end():]
            out.append(normalize(insn))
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
