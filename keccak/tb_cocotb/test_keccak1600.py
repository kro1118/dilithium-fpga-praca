import ctypes
from pathlib import Path

_lib = ctypes.CDLL(str(Path(__file__).with_name("libfips202.so")))

_shake = {
    True:  _lib.pqcrystals_dilithium_fips202_ref_shake128,
    False: _lib.pqcrystals_dilithium_fips202_ref_shake256,
}
for f in _shake.values():
    #            uint8_t *out,    size_t outlen,   const uint8_t *in, size_t inlen
    f.argtypes = [ctypes.c_void_p, ctypes.c_size_t, ctypes.c_char_p,   ctypes.c_size_t]
    f.restype  = None

def golden(msg: bytes, out_bytes: int, mode128: bool) -> bytes:
    out = ctypes.create_string_buffer(out_bytes)
    _shake[mode128](out, out_bytes, msg, len(msg))
    return out.raw
    
def to_words(data: bytes) -> list[int]:
    return [int.from_bytes(data[i:i+8], "little") for i in range(0, len(data), 8)]

expected = to_words(golden(msg, out_words * 8, mode128))