#!/usr/bin/env python3
"""カード PDF を 600dpi で描き、3x3 の枠で 1 枚ずつ PNG に切る。出力は {out}/trimmed/p{ページ}_c{位置}.png（位置は 1〜9）。

  使い方:
    python3 cut_cards.py --probe 入力.pdf                      # 1 ページ目の長い線の位置を出す（枠の座標を測る）
    python3 cut_cards.py 入力.pdf 出力先 --preset pm2027       # 全ページを切る
    python3 cut_cards.py 入力.pdf 出力先 --x0 228 --card-w 1501.67 --tops 468,2493,4520 --card-h 2028
"""
import argparse, os, subprocess, sys, tempfile
import numpy as np
from PIL import Image
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import grid

Image.MAX_IMAGE_PIXELS = None


def render(pdf: str, page: int, tmp: str) -> Image.Image:
    prefix = os.path.join(tmp, "pg")
    subprocess.run(["pdftoppm", "-r", str(grid.DPI), "-f", str(page), "-l", str(page), "-png", pdf, prefix], check=True)
    f = [x for x in os.listdir(tmp) if x.startswith("pg-")][0]
    path = os.path.join(tmp, f)
    im = Image.open(path).convert("RGB")
    im.load()
    os.remove(path)
    return im


def page_count(pdf: str) -> int:
    out = subprocess.run(["pdfinfo", pdf], capture_output=True, text=True, check=True).stdout
    return int([l for l in out.splitlines() if l.startswith("Pages:")][0].split()[1])


def runs(profile, th):
    idx = np.where(profile > th)[0]
    if len(idx) == 0:
        return []
    out, s, pr = [], idx[0], idx[0]
    for i in idx[1:]:
        if i != pr + 1:
            out.append((int(s), int(pr))); s = i
        pr = i
    out.append((int(s), int(pr)))
    return out


def probe(pdf: str) -> None:
    with tempfile.TemporaryDirectory() as tmp:
        L = np.array(render(pdf, 1, tmp).convert("L")) < 128
    print("画像の大きさ(高さ, 幅):", L.shape)
    print("縦の長い線の x（カードの左右の枠。等間隔の 4 本が枠）:", [r[0] for r in runs(L.sum(0), L.shape[0] * 0.3)])
    print("横の帯・線の y（見出しの帯の上端が各カードの上端）:", runs(L.sum(1), L.shape[1] * 0.25))


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("pdf")
    ap.add_argument("out", nargs="?")
    ap.add_argument("--probe", action="store_true")
    ap.add_argument("--pages", type=int, help="切るページ数（既定は全ページ）")
    grid.add_grid_args(ap)
    a = ap.parse_args()
    if a.probe:
        return probe(a.pdf)
    if not a.out:
        ap.error("出力先が要る")
    g = grid.grid_from_args(a)
    n = a.pages or page_count(a.pdf)
    dst = os.path.join(a.out, "trimmed")
    os.makedirs(dst, exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        for p in range(1, n + 1):
            im = render(a.pdf, p, tmp)
            for r in range(3):
                for c in range(3):
                    im.crop(grid.cell(g, r, c)).save(os.path.join(dst, f"p{p}_c{r * 3 + c + 1}.png"))
            print(f"page {p}/{n}", flush=True)
    print(f"{n * 9} 枚 -> {dst}")


if __name__ == "__main__":
    main()
