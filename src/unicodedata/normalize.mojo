"""Unicode normalization (NFC/NFD/NFKC/NFKD) and full case folding.

Mirrors Python's ``unicodedata.normalize(form, s)`` signature and
``str.casefold()`` semantics. The four normalization forms and the
canonical/compatibility decomposition, canonical ordering and canonical
composition algorithms follow UAX #15. Hangul syllables are decomposed
and composed algorithmically (UAX #15 section 16), not via tables.

The tables are parsed once into a `Normalizer`; the free functions
`normalize`, `casefold` and `is_normalized` build a `Normalizer` per
call for convenience. Code that normalizes in bulk should construct one
`Normalizer` and reuse it.
"""

from unicodedata.tables import Tables, load_tables

# Hangul algorithmic constants (UAX #15).
comptime _SBASE: UInt32 = 0xAC00
comptime _LBASE: UInt32 = 0x1100
comptime _VBASE: UInt32 = 0x1161
comptime _TBASE: UInt32 = 0x11A7
comptime _LCOUNT: UInt32 = 19
comptime _VCOUNT: UInt32 = 21
comptime _TCOUNT: UInt32 = 28
comptime _NCOUNT: UInt32 = 588  # VCOUNT * TCOUNT
comptime _SCOUNT: UInt32 = 11172  # LCOUNT * NCOUNT


def _is_hangul_syllable(cp: UInt32) -> Bool:
    return cp >= _SBASE and cp < _SBASE + _SCOUNT


def _to_codepoints(s: String) -> List[UInt32]:
    var out = List[UInt32]()
    for cp in s.codepoints():
        out.append(UInt32(Int(cp)))
    return out^


def _encode_cp(cp: UInt32, mut bytes: List[UInt8]):
    """Append the UTF-8 encoding of `cp` to `bytes`."""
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


def _from_codepoints(codes: List[UInt32]) -> String:
    var bytes = List[UInt8]()
    for cp in codes:
        _encode_cp(cp, bytes)
    return String(StringSlice(unsafe_from_utf8=Span(bytes)))


struct Normalizer(Copyable, Movable):
    """Reusable Unicode normalizer holding the parsed UCD tables."""

    var tables: Tables

    def __init__(out self):
        self.tables = load_tables()

    def _decompose_into(
        self, cp: UInt32, compat: Bool, mut out: List[UInt32]
    ):
        """Recursively (full-)decompose `cp`, appending starters/marks."""
        if _is_hangul_syllable(cp):
            var s = cp - _SBASE
            var l = _LBASE + s // _NCOUNT
            var v = _VBASE + (s % _NCOUNT) // _TCOUNT
            var t = s % _TCOUNT
            out.append(l)
            out.append(v)
            if t != 0:
                out.append(_TBASE + t)
            return
        if compat:
            var ci = self.tables.compat_index(cp)
            if ci != -1:
                var start = Int(self.tables.compat_off[ci])
                var end = Int(self.tables.compat_off[ci + 1])
                for j in range(start, end):
                    self._decompose_into(
                        self.tables.compat_data[j], compat, out
                    )
                return
        var idx = self.tables.canon_index(cp)
        if idx != -1:
            self._decompose_into(self.tables.canon_a[idx], compat, out)
            var b = self.tables.canon_b[idx]
            if b != 0:
                self._decompose_into(b, compat, out)
            return
        out.append(cp)

    def _canonical_order(self, mut codes: List[UInt32]):
        """Stable-sort combining marks by combining class (UAX #15 D109)."""
        var n = len(codes)
        for i in range(1, n):
            var ccci = self.tables.ccc(codes[i])
            if ccci == 0:
                continue
            var j = i
            while j > 0:
                var ccc_prev = self.tables.ccc(codes[j - 1])
                if ccc_prev == 0 or ccc_prev <= ccci:
                    break
                var tmp = codes[j - 1]
                codes[j - 1] = codes[j]
                codes[j] = tmp
                j -= 1

    def _compose(self, codes: List[UInt32]) -> List[UInt32]:
        """Canonical composition (UAX #15 D117), incl. Hangul L/V/T."""
        var n = len(codes)
        var out = List[UInt32]()
        var starter_idx = -1  # index in `out` of the active starter
        var last_ccc: UInt32 = 0  # ccc of last mark appended after starter
        for i in range(n):
            var cp = codes[i]
            var cc = self.tables.ccc(cp)
            var did_compose = False
            if starter_idx != -1 and (
                starter_idx == len(out) - 1 or last_ccc < cc
            ):
                var base = out[starter_idx]
                var comp = self._compose_pair(base, cp)
                if comp != 0:
                    out[starter_idx] = comp
                    did_compose = True
            if not did_compose:
                out.append(cp)
                if cc == 0:
                    starter_idx = len(out) - 1
                    last_ccc = 0
                else:
                    last_ccc = cc
        return out^

    def _compose_pair(self, a: UInt32, b: UInt32) -> UInt32:
        """Primary composite of (a, b), Hangul first, else the table. 0 = none."""
        # Hangul L + V -> LV
        if (
            a >= _LBASE
            and a < _LBASE + _LCOUNT
            and b >= _VBASE
            and b < _VBASE + _VCOUNT
        ):
            var li = a - _LBASE
            var vi = b - _VBASE
            return _SBASE + (li * _VCOUNT + vi) * _TCOUNT
        # Hangul LV + T -> LVT
        if (
            a >= _SBASE
            and a < _SBASE + _SCOUNT
            and (a - _SBASE) % _TCOUNT == 0
            and b > _TBASE
            and b < _TBASE + _TCOUNT
        ):
            return a + (b - _TBASE)
        return self.tables.compose_pair(a, b)

    def normalize(self, form: String, s: String) raises -> String:
        var compat = form == "NFKC" or form == "NFKD"
        var compose_after = form == "NFC" or form == "NFKC"
        if not (compat or form == "NFC" or form == "NFD"):
            raise Error("unicodedata: invalid normalization form: " + form)
        var codes = _to_codepoints(s)
        var decomposed = List[UInt32]()
        for cp in codes:
            self._decompose_into(cp, compat, decomposed)
        self._canonical_order(decomposed)
        if not compose_after:
            return _from_codepoints(decomposed)
        var composed = self._compose(decomposed)
        return _from_codepoints(composed)

    def casefold(self, s: String) -> String:
        """Full Unicode case folding (CaseFolding.txt C+F mappings)."""
        var codes = _to_codepoints(s)
        var out = List[UInt32]()
        for cp in codes:
            var fi = self.tables.fold_index(cp)
            if fi == -1:
                out.append(cp)
            else:
                var start = Int(self.tables.fold_off[fi])
                var end = Int(self.tables.fold_off[fi + 1])
                for j in range(start, end):
                    out.append(self.tables.fold_data[j])
        return _from_codepoints(out)

    def is_normalized(self, form: String, s: String) raises -> Bool:
        return self.normalize(form, s) == s


def normalize(form: String, s: String) raises -> String:
    """Return `s` in Unicode normalization `form` (NFC/NFD/NFKC/NFKD).

    Mirrors Python's ``unicodedata.normalize``. Builds a `Normalizer`
    per call; reuse a `Normalizer` for bulk work.
    """
    var norm = Normalizer()
    return norm.normalize(form, s)


def casefold(s: String) -> String:
    """Return the full case fold of `s` (like Python's ``str.casefold``)."""
    var norm = Normalizer()
    return norm.casefold(s)


def is_normalized(form: String, s: String) raises -> Bool:
    """Whether `s` is already in normalization `form`."""
    var norm = Normalizer()
    return norm.is_normalized(form, s)
