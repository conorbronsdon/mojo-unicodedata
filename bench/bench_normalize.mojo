"""Throughput benchmark for Unicode normalization over the conformance corpus.

Decodes every data row of `test/data/normalization_test.txt` (all five hex
codepoint columns) into one real Unicode string, then normalizes it under
each of the four forms, reporting wall-clock per pass and MB/s. Decoding the
columns matters: the raw file is pure ASCII, which would only exercise the
ASCII fast path. Run compiled for meaningful numbers:
`mojo build -I src bench/bench_normalize.mojo -o .bench_normalize && ./.bench_normalize`
(or `pixi run bench`).
"""
from std.time import perf_counter_ns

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


def _corpus_text(path: String) raises -> String:
    """Decode all hex codepoint columns of every data row into one String."""
    var raw = open(path, "r").read()
    var bytes = List[UInt8]()
    for line_slice in raw.split("\n"):
        var line = StringSlice(line_slice).strip()
        if line.byte_length() == 0 or line.startswith("@"):
            continue
        var data = line.as_bytes()
        var n = len(data)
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


def bench(
    norm: Normalizer, form: String, source: String, iterations: Int
) raises:
    var size_mb = Float64(source.byte_length()) / (1024.0 * 1024.0)
    # Warmup + correctness anchor: output length must be stable.
    var warm = norm.normalize(form, source)
    var n = warm.byte_length()
    var start = perf_counter_ns()
    for _ in range(iterations):
        var out = norm.normalize(form, source)
        if out.byte_length() != n:
            raise Error("inconsistent normalization")
    var elapsed_ns = perf_counter_ns() - start
    var per_pass_ms = Float64(elapsed_ns) / Float64(iterations) / 1e6
    var mb_per_s = size_mb / (per_pass_ms / 1000.0)
    print(t"{form}: {source.byte_length()} bytes -> {n} bytes")
    print(t"  {per_pass_ms} ms/pass, {mb_per_s} MB/s")


def main() raises:
    var source = _corpus_text("test/data/normalization_test.txt")
    var norm = Normalizer()
    bench(norm, "NFC", source, 3)
    bench(norm, "NFD", source, 3)
    bench(norm, "NFKC", source, 3)
    bench(norm, "NFKD", source, 3)
