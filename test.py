"""Run the small, offline S-PPU2 simulation suite."""
import os
from pathlib import Path
import random
import shutil
import subprocess

# Each layer has a map slot, plane-pair slots (low to high) and palette base.
LAYERS = [
    [(3, [7], 0), (2, [6], 32), (1, [5], 64), (0, [4], 96)],
    [(2, [6, 7], 0), (1, [4, 5], 0), (0, [3], 0)],
    [(1, [6, 7], 0), (0, [4, 5], 0)],
    [(1, [4, 5, 6, 7], 0), (0, [2, 3], 0)],
    [(1, [4, 5, 6, 7], 0), (0, [3], 0)],
    [(1, [4, 5], 0), (0, [2], 0)],
    [(1, [4, 5], 0)],
]


def scanline(stream, mode, layer, fine, palette, rng, scene=None):
    """Pack the desired pixels into a synthetic VRAM bus trace."""
    attr, slots, base = LAYERS[mode][layer]
    depth = len(slots) * 2
    width = 16 if mode in (5, 6) else 8
    words = [0] * 340
    pixels = []
    for tile in range(33):
        start = 3 + 8 * tile
        if scene is None:
            flip = rng.randrange(2)
            bank = rng.randrange(8)
            row = [rng.randrange(1 << depth) for _ in range(width)]
        else:
            flip = bank = 0
            row = scene[tile * 8:tile * 8 + 8] if tile < 32 else [0] * 8
        words[start + attr] = (flip << 14) | (bank << 10)
        offset = base + (bank << depth if depth < 8 else 0)
        for col, index in enumerate(row):
            pixels.append(palette[offset + index if index else 0])
            # PPU1 already supplies the two halves in display order.
            j = col ^ (7 if flip else 0)
            for bit in range(depth):
                if index & (1 << bit):
                    slot = slots[bit // 2] + (j // 8) * len(slots)
                    words[start + slot] |= 1 << ((bit % 2) * 8 + 7 - j % 8)

    print(mode, layer, fine, file=stream)
    for h, word in enumerate(words):
        x = (h + fine) * (width // 8)
        even = pixels[x] if h < 256 else 0
        odd = pixels[x + (width == 16)] if h < 256 else 0
        print(f"{word:x} {even:x} {odd:x}", file=stream)


def stimulus(stream):
    rng = random.Random(0x5C7803)
    palette = [i | (((i ^ 86) & 127) << 8) for i in range(256)]
    print(*palette, file=stream)
    for mode, layers in enumerate(LAYERS):
        for layer in range(len(layers)):
            for fine in range(8):
                scanline(stream, mode, layer, fine, palette, rng)

    # The first line holds RGB555 colors. Each following character is a pixel.
    colors, *rows = Path("tests/coast.txt").read_text(encoding="ascii").splitlines()
    palette = [int(c, 16) for c in colors.split()]
    if len(rows) != 112 or any(len(row) != 256 for row in rows):
        raise ValueError("Expected a 256 x 112 scene")
    print(*palette, *([0] * (256 - len(palette))), file=stream)
    keys = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz-_"
    for row in rows:
        scanline(stream, 3, 0, 0, palette, rng, [keys.index(c) for c in row])


def main():
    os.chdir(Path(__file__).resolve().parent)
    if not all(shutil.which(tool) for tool in ("iverilog", "vvp")):
        raise SystemExit("Install Icarus Verilog and put iverilog and vvp on PATH.")
    Path("build").mkdir(exist_ok=True)
    with open("build/stimulus.txt", "w", encoding="ascii") as stream:
        stimulus(stream)
    rtl = sorted(str(path) for path in Path("rtl").glob("*.sv"))
    for top, bench in [("ports", "ports"), ("windows", "ports"),
                       ("markers", "markers"), ("pixels", "pixels")]:
        binary = "build/" + top
        subprocess.run(["iverilog", "-g2012", "-s", top, "-o", binary,
                        *rtl, f"tests/{bench}.sv"], check=True)
        subprocess.run(["vvp", binary], check=True)


if __name__ == "__main__":
    main()
