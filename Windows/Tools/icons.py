"""Package original vector artwork as Windows ICO (requires Inkscape)."""
from pathlib import Path
import struct
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1] / "Assets"
sizes = (16, 20, 24, 28, 32, 40, 48, 64, 128, 256)
for name in ("Guard", "Attention"):
    fragments = []
    index = struct.pack("<HHH", 0, 1, len(sizes))
    offset = len(index) + 16 * len(sizes)
    with tempfile.TemporaryDirectory() as work:
        png = Path(work) / "icon.png"
        for size in sizes:
            subprocess.run(["inkscape", root / (name + ".svg"), "-w", str(size), "-o", png], check=True)
            data = png.read_bytes()
            assert data[:4] == b"\x89PNG" and struct.unpack_from(">II", data, 16) == (size, size)
            index += struct.pack("<BBBBHHII", size % 256, size % 256, 0, 0, 1, 32, len(data), offset)
            fragments.append(data)
            offset += len(data)
    (root / (name + ".ico")).write_bytes(index + b"".join(fragments))
