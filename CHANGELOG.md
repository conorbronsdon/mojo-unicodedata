# Changelog

## 0.2.0 — 2026-08-11

- **Builds on released Mojo 1.0.** The pixi channel moved from
  `max-nightly` to `max` and the dependency pin from `>=1.0.0b3.dev…` to
  `>=1.0,<2`; CI installs `mojo==1.0.0` from PyPI instead of the nightly
  index with `--prerelease allow`. The weekly drift check still runs
  against the latest nightly, so the repo still reports when the language
  moves under it. No source changes were needed.
- README test count corrected: 23 → 24. The official
  `NormalizationTest.txt` run is unchanged at 20,034/20,034 rows.

## 0.1.0 — 2026-07-05

Initial release. Unicode normalization in all four forms (NFC, NFD, NFKC,
NFKD) plus full case folding (`casefold`), mirroring Python's
`unicodedata.normalize` signature and `str.casefold` semantics. Canonical
and compatibility decomposition, canonical ordering, and canonical
composition follow UAX #15; Hangul syllables are handled algorithmically.
Tables are code-generated from the Unicode Character Database (latest) by
`scripts/generate_tables.py`. Passes 20,034 / 20,034 rows of the official
`NormalizationTest.txt` conformance corpus (100%), plus 23 unit tests.
