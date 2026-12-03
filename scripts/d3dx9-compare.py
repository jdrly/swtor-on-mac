"""Compares three builds of d3dx9_43.dll (x86_64 PE): the engine's (reference), our stock
rebuild and our patched rebuild (scripts/build-d3dx9.sh runs it before stripping).

    python3 -I scripts/d3dx9-compare.py MINGW_BIN ENGINE_DLL STOCK_DLL PATCHED_DLL

MINGW_BIN is llvm-mingw's bin (llvm-objdump, llvm-readobj). Each pair is compared in its
exports, its imports (each DLL's symbols, delay-loaded ones too), and every function (the
symbols of the code, from the COFF symbol table that the debug build keeps): its code,
disassembled, with addresses, offsets and immediates masked (they move with the layout), so
what is left is the instructions, registers and the functions called.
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
    insn = re.sub(r"<([^>+]*)(\+0x[0-9a-f]+)?>", r"<\1>", insn)  # the symbol a target is in, without the offset
    insn = re.sub(r"<\?\?_C@[^>]*>", "<string>", insn)            # string literals (named after their text: build paths)
    insn = re.sub(r"0x[0-9a-f]+", "X", insn)                      # addresses, offsets, immediates
    insn = re.sub(r"\b[0-9a-f]{5,}\b", "X", insn)                  # branch targets
    return re.sub(r"\s+", " ", insn).strip()


def functions(tools, path):
    """{name: [normalized instructions]}, each symbol of the code from its label to the next.
    Static functions of the same name in several files are concatenated in link order. The
    import thunks after the last function (an indirect jump through __imp_<name>, after int3
    padding) are functions of their own, "thunk <name>"."""
    funcs, cur = {}, None
    for line in run(f"{tools}/llvm-objdump", "-d", "--no-show-raw-insn", "-M", "intel", path).splitlines():
        m = re.match(r"^[0-9a-f]+ <(.+)>:$", line)
        if m:
            cur = funcs.setdefault(m.group(1), [])
            continue
        m = re.match(r"^\s*[0-9a-f]+:\s+(.*)$", line)
        if m and cur is not None:
            insn = normalize(m.group(1))
            t = re.match(r"jmp qword ptr \[rip \+ X\] # X <__imp_(.+)>$", insn)
            if t and cur and cur[-1] == "int3":
                cur = funcs.setdefault(f"thunk {t.group(1)}", [])
            cur.append(insn)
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
        print("stock rebuild vs engine: every function's code the same (addresses masked)")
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
