"""Normalize a string in all four forms and print a codepoint dump of each,
plus its full case fold — the "what does normalization actually do" demo.

Usage:
    mojo run -I src examples/normalize_demo.mojo "café ﬁ 각"
"""

from std.sys import argv

from unicodedata import Normalizer


def _dump(s: String) -> String:
    var out = String()
    for cp in s.codepoints():
        if out.byte_length() > 0:
            out += " "
        out += hex(Int(cp))
    return out^


def main() raises:
    var args = argv()
    var text: String
    if len(args) < 2:
        text = String("café ﬁ 각 Å ²")  # default sampler
    else:
        text = String(args[1])

    var norm = Normalizer()
    print("input   :", text)
    print("  codepoints:", _dump(text))
    print("NFC     :", _dump(norm.normalize("NFC", text)))
    print("NFD     :", _dump(norm.normalize("NFD", text)))
    print("NFKC    :", _dump(norm.normalize("NFKC", text)))
    print("NFKD    :", _dump(norm.normalize("NFKD", text)))
    print("casefold:", norm.casefold(text))
    print("  codepoints:", _dump(norm.casefold(text)))
