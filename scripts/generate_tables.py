#!/usr/bin/env python3
"""Generate src/unicodedata/tables.mojo from the Unicode Character Database.

Downloads (or reuses a local cache of) the UCD data files and emits a
Mojo source file containing the normalization and case-folding tables as
compact hex-encoded ``StaticString`` blobs, plus a compact conformance
fixture derived from NormalizationTest.txt.

Only the fields v0.1 needs are emitted: canonical decompositions,
compatibility decompositions, canonical combining classes, primary
composition pairs (canonical decompositions minus the full composition
exclusions), and full case-folding mappings. Character names, general
categories and numeric values are dropped.

Usage:
    python3 scripts/generate_tables.py

The blobs are parsed once at runtime by ``unicodedata.tables.load_tables``.
Encoding: hex integers, fields within a record separated by ',', records
separated by ';'.
"""

import os
import subprocess
import sys

UCD_BASE = "https://www.unicode.org/Public/UCD/latest/ucd/"
FILES = [
    "UnicodeData.txt",
    "CompositionExclusions.txt",
    "DerivedNormalizationProps.txt",
    "CaseFolding.txt",
    "NormalizationTest.txt",
]

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
CACHE = os.path.join(ROOT, "ucd-cache")
TABLES_OUT = os.path.join(ROOT, "src", "unicodedata", "tables.mojo")
FIXTURE_OUT = os.path.join(ROOT, "test", "data", "normalization_test.txt")


def fetch(name):
    path = os.path.join(CACHE, name)
    if not os.path.exists(path):
        os.makedirs(CACHE, exist_ok=True)
        url = UCD_BASE + name
        print(f"downloading {url}", file=sys.stderr)
        subprocess.run(["curl", "-sSL", url, "-o", path], check=True)
    with open(path, encoding="utf-8") as f:
        return f.read()


def parse_unicodedata(text):
    """Return (canon, compat, ccc).

    canon[cp]  -> list of 1..2 codepoints (canonical decomposition)
    compat[cp] -> list of codepoints (compatibility decomposition, tagged)
    ccc[cp]    -> int canonical combining class (only non-zero kept)
    """
    canon = {}
    compat = {}
    ccc = {}
    for line in text.splitlines():
        if not line or line.startswith("#"):
            continue
        f = line.split(";")
        cp = int(f[0], 16)
        combining = int(f[3])
        if combining != 0:
            ccc[cp] = combining
        decomp = f[5].strip()
        if not decomp:
            continue
        if decomp.startswith("<"):
            # compatibility decomposition (drop the <tag> prefix)
            parts = decomp.split()
            mapping = [int(x, 16) for x in parts[1:]]
            compat[cp] = mapping
        else:
            mapping = [int(x, 16) for x in decomp.split()]
            assert len(mapping) <= 2, (cp, mapping)
            canon[cp] = mapping
    return canon, compat, ccc


def parse_full_composition_exclusion(text):
    excl = set()
    for line in text.splitlines():
        line = line.split("#", 1)[0].strip()
        if not line:
            continue
        f = [x.strip() for x in line.split(";")]
        if len(f) < 2 or f[1] != "Full_Composition_Exclusion":
            continue
        rng = f[0]
        if ".." in rng:
            a, b = rng.split("..")
            for cp in range(int(a, 16), int(b, 16) + 1):
                excl.add(cp)
        else:
            excl.add(int(rng, 16))
    return excl


def parse_casefolding(text):
    """Full case folding: status C (common) + F (full). Skip S and T."""
    fold = {}
    for line in text.splitlines():
        line = line.split("#", 1)[0].strip()
        if not line:
            continue
        f = [x.strip() for x in line.split(";")]
        cp = int(f[0], 16)
        status = f[1]
        if status in ("C", "F"):
            fold[cp] = [int(x, 16) for x in f[2].split()]
    return fold


def build_composition(canon, excl):
    """Primary composites: two-codepoint canonical decompositions whose
    codepoint is not fully-composition-excluded. Keyed on (A, B)."""
    comp = {}
    for cp, mapping in canon.items():
        if len(mapping) != 2:
            continue
        if cp in excl:
            continue
        a, b = mapping
        comp[(a, b)] = cp
    return comp


def h(n):
    return format(n, "x")


def emit_fixed(records, width):
    # records: list of tuples of ints, each of length `width`
    out = []
    for rec in records:
        assert len(rec) == width
        out.append(",".join(h(x) for x in rec))
    return ";".join(out)


def emit_var(pairs):
    # pairs: list of (key, [cps...])
    out = []
    for key, cps in pairs:
        out.append(",".join(h(x) for x in [key] + list(cps)))
    return ";".join(out)


def chunk_string_literal(name, blob, chunk=8000):
    """Emit `comptime name: StaticString = "..." + "..." + ...` so no single
    string literal grows unreasonably large."""
    if not blob:
        return f'comptime {name}: StaticString = ""\n'
    parts = [blob[i : i + chunk] for i in range(0, len(blob), chunk)]
    lines = [f"comptime {name}: StaticString = ("]
    for i, p in enumerate(parts):
        esc = p.replace("\\", "\\\\").replace('"', '\\"')
        suffix = "" if i == len(parts) - 1 else " +"
        lines.append(f'    "{esc}"{suffix}')
    lines.append(")")
    return "\n".join(lines) + "\n"


def main():
    ud = fetch("UnicodeData.txt")
    dnp = fetch("DerivedNormalizationProps.txt")
    cf = fetch("CaseFolding.txt")
    nt = fetch("NormalizationTest.txt")
    fetch("CompositionExclusions.txt")  # cached for reference; DNP is used

    canon, compat, ccc = parse_unicodedata(ud)
    excl = parse_full_composition_exclusion(dnp)
    fold = parse_casefolding(cf)
    comp = build_composition(canon, excl)

    # Canonical decompositions: (key, a, b) with b=0 for singletons.
    canon_recs = []
    for cp in sorted(canon):
        m = canon[cp]
        a = m[0]
        b = m[1] if len(m) == 2 else 0
        canon_recs.append((cp, a, b))

    compat_pairs = [(cp, compat[cp]) for cp in sorted(compat)]
    ccc_recs = [(cp, ccc[cp]) for cp in sorted(ccc)]
    comp_recs = []
    for (a, b) in sorted(comp):
        comp_recs.append((a, b, comp[(a, b)]))
    fold_pairs = [(cp, fold[cp]) for cp in sorted(fold)]

    canon_blob = emit_fixed(canon_recs, 3)
    compat_blob = emit_var(compat_pairs)
    ccc_blob = emit_fixed(ccc_recs, 2)
    comp_blob = emit_fixed(comp_recs, 3)
    fold_blob = emit_var(fold_pairs)

    header = f'''"""Generated Unicode normalization + case-folding tables. DO NOT EDIT.

Regenerate with ``python3 scripts/generate_tables.py`` (see the project
README). Source: Unicode Character Database (latest), files UnicodeData.txt,
DerivedNormalizationProps.txt (Full_Composition_Exclusion) and CaseFolding.txt.

Blob encoding: hex integers; fields within a record separated by ',';
records separated by ';'. Parsed once at runtime by ``load_tables``.

Coverage: {len(canon_recs)} canonical decompositions, {len(compat_pairs)} \
compatibility decompositions, {len(ccc_recs)} non-zero combining classes, \
{len(comp_recs)} composition pairs, {len(fold_pairs)} full case foldings.
"""

'''

    os.makedirs(os.path.dirname(TABLES_OUT), exist_ok=True)
    with open(TABLES_OUT, "w", encoding="utf-8") as out:
        out.write(header)
        out.write(chunk_string_literal("_CANON", canon_blob))
        out.write("\n")
        out.write(chunk_string_literal("_COMPAT", compat_blob))
        out.write("\n")
        out.write(chunk_string_literal("_CCC", ccc_blob))
        out.write("\n")
        out.write(chunk_string_literal("_COMP", comp_blob))
        out.write("\n")
        out.write(chunk_string_literal("_FOLD", fold_blob))
        out.write("\n")
        out.write(TABLES_STRUCT)

    # Conformance fixture: keep the five columns, drop comments; preserve the
    # @Part section markers so the scoreboard can group.
    fixture_lines = []
    n_cases = 0
    for line in nt.splitlines():
        if line.startswith("@"):
            fixture_lines.append(line.strip())
            continue
        line = line.split("#", 1)[0].strip()
        if not line:
            continue
        cols = [c.strip() for c in line.split(";") if c.strip()]
        if len(cols) < 5:
            continue
        # Re-emit the five codepoint columns, ';'-separated, hex space lists.
        fixture_lines.append(";".join(cols[:5]))
        n_cases += 1
    os.makedirs(os.path.dirname(FIXTURE_OUT), exist_ok=True)
    with open(FIXTURE_OUT, "w", encoding="utf-8") as out:
        out.write("\n".join(fixture_lines) + "\n")

    size = os.path.getsize(TABLES_OUT)
    print(f"wrote {TABLES_OUT} ({size} bytes)")
    print(
        f"  canon={len(canon_recs)} compat={len(compat_pairs)} "
        f"ccc={len(ccc_recs)} comp={len(comp_recs)} fold={len(fold_pairs)}"
    )
    print(f"wrote {FIXTURE_OUT} ({n_cases} conformance cases)")


TABLES_STRUCT = '''

def _is_hex(b: UInt8) -> Bool:
    return (
        (b >= UInt8(0x30) and b <= UInt8(0x39))
        or (b >= UInt8(0x61) and b <= UInt8(0x66))
        or (b >= UInt8(0x41) and b <= UInt8(0x46))
    )


def _hex_val(b: UInt8) -> UInt32:
    if b <= UInt8(0x39):
        return UInt32(Int(b) - 0x30)
    if b >= UInt8(0x61):
        return UInt32(Int(b) - 0x61 + 10)
    return UInt32(Int(b) - 0x41 + 10)


@fieldwise_init
struct Tables(Copyable, Movable):
    """Parsed UCD tables backing normalization and case folding.

    Built once via ``load_tables`` (parses the blobs above). Lookups use
    binary search over sorted key arrays.
    """

    var canon_keys: List[UInt32]
    var canon_a: List[UInt32]
    var canon_b: List[UInt32]

    var compat_keys: List[UInt32]
    var compat_off: List[UInt32]  # len = len(compat_keys)+1
    var compat_data: List[UInt32]

    var ccc_keys: List[UInt32]
    var ccc_vals: List[UInt32]

    var comp_keys: List[UInt64]  # (A << 21) | B, sorted
    var comp_vals: List[UInt32]

    var fold_keys: List[UInt32]
    var fold_off: List[UInt32]  # len = len(fold_keys)+1
    var fold_data: List[UInt32]

    def ccc(self, cp: UInt32) -> UInt32:
        var lo = 0
        var hi = len(self.ccc_keys)
        while lo < hi:
            var mid = (lo + hi) // 2
            var k = self.ccc_keys[mid]
            if k == cp:
                return self.ccc_vals[mid]
            elif k < cp:
                lo = mid + 1
            else:
                hi = mid
        return 0

    def canon_index(self, cp: UInt32) -> Int:
        var lo = 0
        var hi = len(self.canon_keys)
        while lo < hi:
            var mid = (lo + hi) // 2
            var k = self.canon_keys[mid]
            if k == cp:
                return mid
            elif k < cp:
                lo = mid + 1
            else:
                hi = mid
        return -1

    def compat_index(self, cp: UInt32) -> Int:
        var lo = 0
        var hi = len(self.compat_keys)
        while lo < hi:
            var mid = (lo + hi) // 2
            var k = self.compat_keys[mid]
            if k == cp:
                return mid
            elif k < cp:
                lo = mid + 1
            else:
                hi = mid
        return -1

    def fold_index(self, cp: UInt32) -> Int:
        var lo = 0
        var hi = len(self.fold_keys)
        while lo < hi:
            var mid = (lo + hi) // 2
            var k = self.fold_keys[mid]
            if k == cp:
                return mid
            elif k < cp:
                lo = mid + 1
            else:
                hi = mid
        return -1

    def compose_pair(self, a: UInt32, b: UInt32) -> UInt32:
        var key = (UInt64(a) << 21) | UInt64(b)
        var lo = 0
        var hi = len(self.comp_keys)
        while lo < hi:
            var mid = (lo + hi) // 2
            var k = self.comp_keys[mid]
            if k == key:
                return self.comp_vals[mid]
            elif k < key:
                lo = mid + 1
            else:
                hi = mid
        return 0


def _scan_num(data: Span[UInt8, _], mut i: Int) -> UInt32:
    var v: UInt32 = 0
    while i < len(data) and _is_hex(data[i]):
        v = v * 16 + _hex_val(data[i])
        i += 1
    # skip one delimiter (',' between fields, ';' between records)
    if i < len(data) and (data[i] == UInt8(0x2C) or data[i] == UInt8(0x3B)):
        i += 1
    return v


def _scan3(
    blob: StaticString,
    mut c0: List[UInt32],
    mut c1: List[UInt32],
    mut c2: List[UInt32],
):
    """Parse a 3-field-per-record blob into three parallel columns."""
    var data = blob.as_bytes()
    var n = len(data)
    var i = 0
    while i < n:
        c0.append(_scan_num(data, i))
        c1.append(_scan_num(data, i))
        c2.append(_scan_num(data, i))


def _scan2(blob: StaticString, mut c0: List[UInt32], mut c1: List[UInt32]):
    """Parse a 2-field-per-record blob into two parallel columns."""
    var data = blob.as_bytes()
    var n = len(data)
    var i = 0
    while i < n:
        c0.append(_scan_num(data, i))
        c1.append(_scan_num(data, i))


def _scan_var(
    blob: StaticString,
    mut keys: List[UInt32],
    mut off: List[UInt32],
    mut vals: List[UInt32],
):
    """Parse a variable-length record blob (key then 1+ values per record)."""
    var data = blob.as_bytes()
    var n = len(data)
    var i = 0
    off.append(0)
    while i < n:
        # first number is the key
        var v: UInt32 = 0
        while i < n and _is_hex(data[i]):
            v = v * 16 + _hex_val(data[i])
            i += 1
        keys.append(v)
        # consume the ',' after the key
        if i < n and data[i] == UInt8(0x2C):
            i += 1
        # remaining numbers until ';' or end are the mapping
        while True:
            var d: UInt32 = 0
            while i < n and _is_hex(data[i]):
                d = d * 16 + _hex_val(data[i])
                i += 1
            vals.append(d)
            if i < n and data[i] == UInt8(0x2C):
                i += 1
                continue
            break
        off.append(UInt32(len(vals)))
        if i < n and data[i] == UInt8(0x3B):
            i += 1


def load_tables() -> Tables:
    """Parse the embedded blobs into a `Tables` value (do this once)."""
    var canon_keys = List[UInt32]()
    var canon_a = List[UInt32]()
    var canon_b = List[UInt32]()
    _scan3(_CANON, canon_keys, canon_a, canon_b)

    var ccc_keys = List[UInt32]()
    var ccc_vals = List[UInt32]()
    _scan2(_CCC, ccc_keys, ccc_vals)

    var comp_a = List[UInt32]()
    var comp_b = List[UInt32]()
    var comp_c = List[UInt32]()
    _scan3(_COMP, comp_a, comp_b, comp_c)
    var comp_keys = List[UInt64]()
    var comp_vals = List[UInt32]()
    for i in range(len(comp_a)):
        comp_keys.append((UInt64(comp_a[i]) << 21) | UInt64(comp_b[i]))
        comp_vals.append(comp_c[i])

    var compat_keys = List[UInt32]()
    var compat_off = List[UInt32]()
    var compat_data = List[UInt32]()
    _scan_var(_COMPAT, compat_keys, compat_off, compat_data)

    var fold_keys = List[UInt32]()
    var fold_off = List[UInt32]()
    var fold_data = List[UInt32]()
    _scan_var(_FOLD, fold_keys, fold_off, fold_data)

    return Tables(
        canon_keys=canon_keys^,
        canon_a=canon_a^,
        canon_b=canon_b^,
        compat_keys=compat_keys^,
        compat_off=compat_off^,
        compat_data=compat_data^,
        ccc_keys=ccc_keys^,
        ccc_vals=ccc_vals^,
        comp_keys=comp_keys^,
        comp_vals=comp_vals^,
        fold_keys=fold_keys^,
        fold_off=fold_off^,
        fold_data=fold_data^,
    )
'''


if __name__ == "__main__":
    main()
