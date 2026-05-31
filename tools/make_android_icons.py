from pathlib import Path
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "assets" / "images" / "startup.jpg"

SIZES = {
    "mipmap-mdpi": 48,
    "mipmap-hdpi": 72,
    "mipmap-xhdpi": 96,
    "mipmap-xxhdpi": 144,
    "mipmap-xxxhdpi": 192,
}


def center_crop_portrait(image: Image.Image) -> Image.Image:
    width, height = image.size
    side = min(width, height)
    # Bias the crop slightly downward so the child is visible, not only flowers.
    left = (width - side) // 2
    top = min(max(int(height * 0.34), 0), height - side)
    return image.crop((left, top, left + side, top + side))


def make_icon(size: int) -> Image.Image:
    source = Image.open(SRC).convert("RGB")
    crop = center_crop_portrait(source).resize((size, size), Image.LANCZOS)

    radius = int(size * 0.22)
    mask = Image.new("L", (size, size), 0)
    draw = ImageDraw.Draw(mask)
    draw.rounded_rectangle((0, 0, size, size), radius=radius, fill=255)

    icon = Image.new("RGBA", (size, size), (15, 118, 110, 255))
    icon.paste(crop.convert("RGBA"), (0, 0), mask)
    return icon


def main() -> None:
    for folder, size in SIZES.items():
        out = ROOT / "android" / "app" / "src" / "main" / "res" / folder / "ic_launcher.png"
        out.parent.mkdir(parents=True, exist_ok=True)
        make_icon(size).save(out)
        print(f"wrote {out}")


if __name__ == "__main__":
    main()
