"""Unicode NormalizationTest.txt conformance scoreboard.

Runs every case in the official conformance corpus and reports per-part
and total pass counts. A row passes only if every invariant for all four
forms holds (UAX #15, NormalizationTest.txt header):

    NFC:  c2 == toNFC(c1)  == toNFC(c2)  == toNFC(c3)
          c4 == toNFC(c4)  == toNFC(c5)
    NFD:  c3 == toNFD(c1)  == toNFD(c2)  == toNFD(c3)
          c5 == toNFD(c4)  == toNFD(c5)
    NFKC: c4 == toNFKC(c1) == toNFKC(c2) == toNFKC(c3) == toNFKC(c4) == toNFKC(c5)
    NFKD: c5 == toNFKD(c1) == toNFKD(c2) == toNFKD(c3) == toNFKD(c4) == toNFKD(c5)

This is a CI gate: it exits non-zero if any row fails, or if the corpus
does not contain exactly EXPECTED_ROWS rows (a guard against a truncated or
swapped data file silently shrinking coverage). Pass the name of a part
(e.g. "@Part1") as an argument to print the first few failing rows for that
part.
"""

from std.sys import argv, exit

# The official UAX #15 NormalizationTest.txt corpus vendored in test/data has
# exactly this many data rows. If the file is truncated, replaced, or fails to
# parse, the row count drifts and coverage silently shrinks -- so we assert it.
comptime EXPECTED_ROWS = 20034

from unicodedata import Normalizer


def _encode_cp(cp: UInt32, mut bytes: List[UInt8]):
    var c = Int(cp)
    if c <= 0x7F:
        bytes.append(UInt8(c))
    elif c <= 0x7FF:
        bytes.append(UInt8(0xC0 | (c >> 6)))
        bytes.append(UInt8(0x80 | (c & 0x3F)))
    elif c <= 0xFFFF:
        bytes.append(UInt8(0xE0 | (c >> 12)))
        bytes.append(UInt8(0x80 | ((c >> 6) & 0x3F)))
        bytes.append(UInt8(0x80 | (c & 0x3F)))
    else:
        bytes.append(UInt8(0xF0 | (c >> 18)))
        bytes.append(UInt8(0x80 | ((c >> 12) & 0x3F)))
        bytes.append(UInt8(0x80 | ((c >> 6) & 0x3F)))
        bytes.append(UInt8(0x80 | (c & 0x3F)))


def _hex_val(b: UInt8) -> Int:
    if b >= UInt8(0x30) and b <= UInt8(0x39):
        return Int(b) - 0x30
    if b >= UInt8(0x61) and b <= UInt8(0x66):
        return Int(b) - 0x61 + 10
    return Int(b) - 0x41 + 10


def _is_hex(b: UInt8) -> Bool:
    return (
        (b >= UInt8(0x30) and b <= UInt8(0x39))
        or (b >= UInt8(0x61) and b <= UInt8(0x66))
        or (b >= UInt8(0x41) and b <= UInt8(0x46))
    )


def _col_to_string(field: StringSlice) -> String:
    """Parse a space-separated hex codepoint list into a UTF-8 String."""
    var data = field.as_bytes()
    var n = len(data)
    var bytes = List[UInt8]()
    var i = 0
    while i < n:
        while i < n and not _is_hex(data[i]):
            i += 1
        if i >= n:
            break
        var v: UInt32 = 0
        while i < n and _is_hex(data[i]):
            v = v * 16 + UInt32(_hex_val(data[i]))
            i += 1
        _encode_cp(v, bytes)
    return String(StringSlice(unsafe_from_utf8=Span(bytes)))


def main() raises:
    var detail_part = String()
    if len(argv()) > 1:
        detail_part = String(argv()[1])

    var norm = Normalizer()
    var raw = open("test/data/normalization_test.txt", "r").read()
    var lines = raw.split("\n")

    var part_names = List[String]()
    var part_pass = List[Int]()
    var part_total = List[Int]()
    var cur_part = String("@Part?")
    var cur_idx = -1

    var total_pass = 0
    var total = 0
    var shown = 0

    for li in range(len(lines)):
        var line = String(StringSlice(lines[li]).strip())
        if line.byte_length() == 0:
            continue
        if line.startswith("@"):
            cur_part = line.copy()
            cur_idx = -1
            for k in range(len(part_names)):
                if part_names[k] == cur_part:
                    cur_idx = k
                    break
            if cur_idx == -1:
                part_names.append(cur_part.copy())
                part_pass.append(0)
                part_total.append(0)
                cur_idx = len(part_names) - 1
            continue
        var cols = line.split(";")
        if len(cols) < 5:
            continue
        var c1 = _col_to_string(cols[0])
        var c2 = _col_to_string(cols[1])
        var c3 = _col_to_string(cols[2])
        var c4 = _col_to_string(cols[3])
        var c5 = _col_to_string(cols[4])

        var ok = True
        # NFC
        if norm.normalize("NFC", c1) != c2:
            ok = False
        if ok and norm.normalize("NFC", c2) != c2:
            ok = False
        if ok and norm.normalize("NFC", c3) != c2:
            ok = False
        if ok and norm.normalize("NFC", c4) != c4:
            ok = False
        if ok and norm.normalize("NFC", c5) != c4:
            ok = False
        # NFD
        if ok and norm.normalize("NFD", c1) != c3:
            ok = False
        if ok and norm.normalize("NFD", c2) != c3:
            ok = False
        if ok and norm.normalize("NFD", c3) != c3:
            ok = False
        if ok and norm.normalize("NFD", c4) != c5:
            ok = False
        if ok and norm.normalize("NFD", c5) != c5:
            ok = False
        # NFKC
        if ok and norm.normalize("NFKC", c1) != c4:
            ok = False
        if ok and norm.normalize("NFKC", c2) != c4:
            ok = False
        if ok and norm.normalize("NFKC", c3) != c4:
            ok = False
        if ok and norm.normalize("NFKC", c4) != c4:
            ok = False
        if ok and norm.normalize("NFKC", c5) != c4:
            ok = False
        # NFKD
        if ok and norm.normalize("NFKD", c1) != c5:
            ok = False
        if ok and norm.normalize("NFKD", c2) != c5:
            ok = False
        if ok and norm.normalize("NFKD", c3) != c5:
            ok = False
        if ok and norm.normalize("NFKD", c4) != c5:
            ok = False
        if ok and norm.normalize("NFKD", c5) != c5:
            ok = False

        total += 1
        part_total[cur_idx] = part_total[cur_idx] + 1
        if ok:
            total_pass += 1
            part_pass[cur_idx] = part_pass[cur_idx] + 1
        elif cur_part == detail_part and shown < 10:
            shown += 1
            print("FAIL", cur_part, "line", li + 1)
            print(
                "  c1..c5 codepoints:",
                cols[0],
                "|",
                cols[1],
                "|",
                cols[2],
                "|",
                cols[3],
                "|",
                cols[4],
            )
            print(
                "  NFC(c1) cps:",
                _dump(norm.normalize("NFC", c1)),
                " expected c2:",
                _dump(c2),
            )
            print(
                "  NFD(c1) cps:",
                _dump(norm.normalize("NFD", c1)),
                " expected c3:",
                _dump(c3),
            )
            print(
                "  NFKC(c1) cps:",
                _dump(norm.normalize("NFKC", c1)),
                " expected c4:",
                _dump(c4),
            )
            print(
                "  NFKD(c1) cps:",
                _dump(norm.normalize("NFKD", c1)),
                " expected c5:",
                _dump(c5),
            )

    print("Unicode NormalizationTest.txt conformance")
    print("-----------------------------------------")
    for k in range(len(part_names)):
        print(part_names[k], ":", part_pass[k], "/", part_total[k])
    print("-----------------------------------------")
    print("TOTAL:", total_pass, "/", total, "rows passing")

    # Real CI gate. Exit non-zero on any failure so a regression cannot ship
    # green, and verify the corpus is intact so coverage cannot silently shrink.
    var failed = False
    if total != EXPECTED_ROWS:
        print(
            "GATE FAIL: parsed",
            total,
            "rows but expected",
            EXPECTED_ROWS,
            "-- corpus is truncated, swapped, or misparsed.",
        )
        failed = True
    if total_pass != total:
        print("GATE FAIL:", total - total_pass, "row(s) failed conformance.")
        failed = True
    if failed:
        exit(1)


def _dump(s: String) -> String:
    """Hex codepoint dump of a string, for failure diagnostics."""
    var out = String()
    for cp in s.codepoints():
        if out.byte_length() > 0:
            out += " "
        out += hex(Int(cp))
    return out^
