"""Confirm the generated ICO has a matching image in each Windows PE file."""
import struct
import sys
from pathlib import Path

def icon_frames(data):
    reserved, kind, count = struct.unpack_from("<HHH", data)
    if reserved != 0 or kind != 1 or count == 0:
        raise ValueError("Invalid ICO header")
    result = []
    for i in range(count):
        size, offset = struct.unpack_from("<II", data, 6 + 16 * i + 8)
        if not size or offset + size > len(data):
            raise ValueError("Invalid ICO frame")
        result.append(data[offset:offset + size])
    return result

if len(sys.argv) < 3:
    raise SystemExit("Usage: verify-windows-icons.py icon.ico app.exe [installer.exe]")
frames = icon_frames(Path(sys.argv[1]).read_bytes())
for name in sys.argv[2:]:
    data = Path(name).read_bytes()
    if data[:2] != b"MZ" or not any(frame in data for frame in frames):
        raise SystemExit(f"No matching branded ICO image found in {name}")
    print(f"Verified branded ICO image embedded in {name}")
