---
name: Bug report
about: Report a string that normalizes or case-folds incorrectly
---

## Failing input

The input string (as literal text and/or a list of hex codepoints, e.g.
`U+00E9` or `0xe9`), and which operation you called (`normalize("NFC", ...)`,
`casefold(...)`, etc.).

## Expected output

What the codepoints should be. If comparing against Python, include the
`unicodedata.unidata_version` you used — mojo-unicodedata tracks the latest
UCD, which may be newer than your local CPython.

## Actual output

What mojo-unicodedata produced (a hex codepoint dump is ideal).

## Mojo version

Output of `mojo --version`.
