"""Pack an asphalt manifest as RGBA8 mip chains for the native Vulkan viewer."""
import json
import struct
import sys
from pathlib import Path

from PIL import Image

manifest = Path(sys.argv[1])
settings = json.loads(manifest.read_text())
size = settings["resolution_px"]
if size <= 0 or size & (size - 1):
    raise ValueError("The material dimensions must be a positive power of two")
with Path(sys.argv[2]).open("wb") as target:
    target.write(struct.pack("<4sIff", b"OGA1", size, settings["tile_metres"], settings["visual_relief_metres"]))
    for channel in ("albedo_srgb", "normal_gl_linear", "roughness_linear", "height_linear"):
        with Image.open(manifest.parent / settings["maps"][channel]) as source:
            if source.size != (size, size):
                raise ValueError(f"{channel}: dimensions differ from the manifest")
            image = source.convert("RGBA")
            for level in range(size.bit_length()):
                dim = size >> level
                target.write(image.resize((dim, dim), Image.Resampling.BOX).tobytes() if level else image.tobytes())
