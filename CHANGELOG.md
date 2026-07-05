# Changelog

## 0.1.0 — 2026-07-05

Initial release. Unicode normalization in all four forms (NFC, NFD, NFKC,
NFKD) plus full case folding (`casefold`), mirroring Python's
`unicodedata.normalize` signature and `str.casefold` semantics. Canonical
and compatibility decomposition, canonical ordering, and canonical
composition follow UAX #15; Hangul syllables are handled algorithmically.
Tables are code-generated from the Unicode Character Database (latest) by
`scripts/generate_tables.py`. Passes 20,034 / 20,034 rows of the official
`NormalizationTest.txt` conformance corpus (100%), plus 23 unit tests.
