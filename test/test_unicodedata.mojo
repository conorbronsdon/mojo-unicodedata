"""Unit tests for mojo-unicodedata normalization and case folding."""

from std.testing import (
    assert_equal,
    assert_true,
    assert_false,
    assert_raises,
    TestSuite,
)

from unicodedata import normalize, casefold, is_normalized, Normalizer


def _cps(s: String) -> String:
    """Space-separated hex codepoint dump, for readable assertions."""
    var out = String()
    for cp in s.codepoints():
        if out.byte_length() > 0:
            out += " "
        out += hex(Int(cp))
    return out^


def test_ascii_passthrough() raises:
    var s = String("Hello, World! 123")
    assert_equal(normalize("NFC", s), s)
    assert_equal(normalize("NFD", s), s)
    assert_equal(normalize("NFKC", s), s)
    assert_equal(normalize("NFKD", s), s)


def test_empty_string() raises:
    var e = String("")
    assert_equal(normalize("NFC", e), e)
    assert_equal(normalize("NFD", e), e)
    assert_equal(casefold(e), e)


def test_e_acute_decompose() raises:
    # U+00E9 -> U+0065 U+0301
    assert_equal(_cps(normalize("NFD", String("é"))), "0x65 0x301")


def test_e_acute_compose() raises:
    # U+0065 U+0301 -> U+00E9
    var decomposed = normalize("NFD", String("é"))
    assert_equal(_cps(normalize("NFC", decomposed)), "0xe9")


def test_e_acute_roundtrip() raises:
    var composed = String("é")
    assert_equal(normalize("NFC", normalize("NFD", composed)), composed)


def test_angstrom_singleton() raises:
    # U+212B ANGSTROM SIGN -> NFC U+00C5, NFD U+0041 U+030A
    assert_equal(_cps(normalize("NFC", String("Å"))), "0xc5")
    assert_equal(_cps(normalize("NFD", String("Å"))), "0x41 0x30a")


def test_ohm_singleton() raises:
    # U+2126 OHM SIGN -> U+03A9 GREEK CAPITAL OMEGA under NFC
    assert_equal(_cps(normalize("NFC", String("Ω"))), "0x3a9")


def test_compat_superscript() raises:
    # U+00B2 SUPERSCRIPT TWO -> NFKC '2' (U+0032), unchanged under NFC
    assert_equal(_cps(normalize("NFKC", String("²"))), "0x32")
    assert_equal(_cps(normalize("NFC", String("²"))), "0xb2")


def test_compat_ligature() raises:
    # U+FB01 LATIN SMALL LIGATURE FI -> NFKC 'f' 'i'
    assert_equal(_cps(normalize("NFKC", String("ﬁ"))), "0x66 0x69")


def test_compat_roman_numeral() raises:
    # U+2168 ROMAN NUMERAL NINE -> NFKC 'I' 'X'
    assert_equal(_cps(normalize("NFKC", String("Ⅸ"))), "0x49 0x58")


def test_circled_a_nfkd() raises:
    # U+24B6 CIRCLED LATIN CAPITAL LETTER A -> NFKD 'A'
    assert_equal(_cps(normalize("NFKD", String("Ⓐ"))), "0x41")


def test_hangul_decompose_lvt() raises:
    # U+AC01 (각) -> U+1100 U+1161 U+11A8 (L V T)
    assert_equal(_cps(normalize("NFD", String("각"))), "0x1100 0x1161 0x11a8")


def test_hangul_decompose_lv() raises:
    # U+AC00 (가) -> U+1100 U+1161 (L V, no trailing consonant)
    assert_equal(_cps(normalize("NFD", String("가"))), "0x1100 0x1161")


def test_hangul_compose() raises:
    var syllable = String("각")
    assert_equal(normalize("NFC", normalize("NFD", syllable)), syllable)
    # Compose L V T directly.
    assert_equal(
        _cps(normalize("NFC", normalize("NFD", String("한")))), "0xd55c"
    )


def test_canonical_ordering() raises:
    # Two combining marks with ccc 220 (below) then 230 (above) must sort
    # by combining class. U+0323 (ccc 220) and U+0301 (ccc 230) on 'a'.
    # Input order 0x0301 (230) then 0x0323 (220) reorders to 220, 230.
    var s = String("a") + String(chr(0x0301)) + String(chr(0x0323))
    assert_equal(_cps(normalize("NFD", s)), "0x61 0x323 0x301")


def test_casefold_sharp_s() raises:
    # U+00DF LATIN SMALL LETTER SHARP S -> "ss"
    assert_equal(casefold(String("ß")), String("ss"))


def test_casefold_ligature_ff() raises:
    # U+FB00 LATIN SMALL LIGATURE FF -> "ff"
    assert_equal(casefold(String("ﬀ")), String("ff"))


def test_casefold_sigma() raises:
    # U+03A3 GREEK CAPITAL LETTER SIGMA -> U+03C3
    assert_equal(_cps(casefold(String("Σ"))), "0x3c3")


def test_casefold_ascii() raises:
    assert_equal(casefold(String("Hello WORLD")), String("hello world"))


def test_idempotence() raises:
    var samples = [String("café"), String("각"), String("ﬁ²"), String("Å")]
    for form in [String("NFC"), String("NFD"), String("NFKC"), String("NFKD")]:
        for s in samples:
            var once = normalize(form, s)
            var twice = normalize(form, once)
            assert_equal(once, twice)


def test_is_normalized() raises:
    assert_true(is_normalized("NFC", String("é")))  # composed is NFC
    assert_false(is_normalized("NFD", String("é")))  # composed is not NFD
    assert_true(is_normalized("NFD", normalize("NFD", String("é"))))
    assert_true(is_normalized("NFKC", String("abc")))


def test_invalid_form() raises:
    with assert_raises():
        _ = normalize("NFX", String("abc"))


def test_normalizer_reuse() raises:
    var norm = Normalizer()
    assert_equal(
        norm.normalize("NFC", norm.normalize("NFD", String("ñ"))), String("ñ")
    )
    assert_equal(norm.casefold(String("ẞ")), String("ss"))


def test_conformance_corpus_intact() raises:
    """Regression guard for the conformance gate.

    The conformance harness (test/conformance.mojo) fails CI unless the corpus
    parses to exactly 20034 rows. This mirrors that row count here so a
    truncated, swapped, or misparsed NormalizationTest.txt -- which would
    silently shrink coverage while still showing 100% -- fails the unit suite
    too, independently of the harness.
    """
    var raw = open("test/data/normalization_test.txt", "r").read()
    var lines = raw.split("\n")
    var rows = 0
    for li in range(len(lines)):
        var line = String(StringSlice(lines[li]).strip())
        if line.byte_length() == 0:
            continue
        if line.startswith("@"):
            continue
        if len(line.split(";")) < 5:
            continue
        rows += 1
    assert_equal(rows, 20034)


def main() raises:
    TestSuite.discover_tests[__functions_in_module()]().run()
