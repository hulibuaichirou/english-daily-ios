#!/usr/bin/env python3
"""从 iOS 气球图标生成安卓 mipmap 各尺寸 + adaptive icon 前景。

用法（本地）:
    python3 tools/make_icons.py --png /path/icon-1024.png
用法（CI，仓库文本推送，图标只有 b64）:
    python3 tools/make_icons.py --b64 ../Assets.xcassets/AppIcon.appiconset/icon-1024.png.b64
需要 Pillow: pip install pillow
"""
import argparse, base64, io, pathlib, sys

try:
    from PIL import Image
except ImportError:
    sys.exit("需要 Pillow: pip install pillow")

# 密度 -> (普通图标 px, adaptive 前景 px=108dp)
DENSITIES = {
    "mdpi": (48, 108),
    "hdpi": (72, 162),
    "xhdpi": (96, 216),
    "xxhdpi": (144, 324),
    "xxxhdpi": (192, 432),
}

def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--png", help="1024x1024 图标 PNG 路径")
    ap.add_argument("--b64", help="图标 PNG 的 base64 文本文件路径")
    ap.add_argument("--res", default=str(pathlib.Path(__file__).resolve().parent.parent / "app/src/main/res"),
                    help="res 目录（默认项目内 app/src/main/res）")
    args = ap.parse_args()
    if args.b64:
        data = base64.b64decode(pathlib.Path(args.b64).read_text())
        src = Image.open(io.BytesIO(data)).convert("RGB")
    elif args.png:
        src = Image.open(args.png).convert("RGB")
    else:
        sys.exit("必须给 --png 或 --b64")
    res = pathlib.Path(args.res)
    for density, (icon_px, fg_px) in DENSITIES.items():
        folder = res / f"mipmap-{density}"
        folder.mkdir(parents=True, exist_ok=True)
        icon = src.resize((icon_px, icon_px), Image.LANCZOS)
        icon.save(folder / "ic_launcher.png")
        icon.save(folder / "ic_launcher_round.png")
        # adaptive 前景：原图缩到画布 72% 居中，四周透明，系统裁切不切掉狐狸和 Hi
        inner = int(fg_px * 0.72)
        fg = Image.new("RGBA", (fg_px, fg_px), (0, 0, 0, 0))
        fg.paste(src.resize((inner, inner), Image.LANCZOS), ((fg_px - inner) // 2, (fg_px - inner) // 2))
        fg.save(folder / "ic_launcher_foreground.png")
        print(density, "done")
    print("icons generated into", res)

if __name__ == "__main__":
    main()
