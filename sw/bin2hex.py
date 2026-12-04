#!/usr/bin/env python3

import struct
import sys

if len(sys.argv) != 3:
    sys.exit("usage: bin2hex.py <input.bin> <output.hex>")

data = open(sys.argv[1], "rb").read()
data += b"\x00" * ((4 - len(data) % 4) % 4)   # pad to word boundary

with open(sys.argv[2], "w") as f:
    for i in range(0, len(data), 4):
        (word,) = struct.unpack("<I", data[i:i + 4])
        f.write(f"{word:08x}\n")

print(f"wrote {len(data)//4} words to {sys.argv[2]}")
