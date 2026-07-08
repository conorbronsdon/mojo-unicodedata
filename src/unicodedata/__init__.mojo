"""Unicode normalization and case folding for Mojo (mojo-unicodedata).

Public API mirrors Python's ``unicodedata`` where sensible:
``normalize("NFC"|"NFD"|"NFKC"|"NFKD", s)``, ``casefold(s)`` and
``is_normalized(form, s)``. Reuse a `Normalizer` for bulk work.
"""

from unicodedata.normalize import (
    Normalizer,
    normalize,
    casefold,
    is_normalized,
)
