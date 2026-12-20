#!/usr/bin/env python3
"""切った画像の名前欄の帯に、CSV の（card_seq・背番号・名前・variant）を書き込んだ一覧画像を作る。目で見て名前を照合するための道具。
画像の位置は rake と同じ式（先頭 card_seq + (ページ-1)*9 + (位置-1)）で CSV の行へ結ぶ。1 枚に 3 ページ分（27 枚）。

  python3 make_sheet.py 画像のあるディレクトリ(trimmed の親) player_cards.csv PM2027 出力の接頭辞 [--font 日本語フォント.ttf]
"""
import argparse, csv, glob, os
from PIL import Image, ImageDraw, ImageFont

FONTS = ["/usr/share/fonts/opentype/ipafont-gothic/ipag.ttf", "/usr/share/fonts/truetype/noto/NotoSansCJK-Regular.ttc"]


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("img_dir"); ap.add_argument("csv"); ap.add_argument("card_source"); ap.add_argument("out_prefix")
    ap.add_argument("--font")
    a = ap.parse_args()
    font = a.font or next((f for f in FONTS if os.path.exists(f)), None)
    if not font:
        raise SystemExit("日本語フォントが見つからない。--font で渡す")
    rows = {int(r["card_seq"]): r for r in csv.DictReader(open(a.csv, encoding="utf-8")) if r["card_source"] == a.card_source}
    base = min(rows)
    pages = max(int(os.path.basename(f).split("_")[0][1:]) for f in glob.glob(os.path.join(a.img_dir, "trimmed", "p*_c*.png")))
    f = ImageFont.truetype(font, 22)
    W, H, L = 600, 170, 30
    for s0 in range(1, pages + 1, 3):
        ps = range(s0, min(s0 + 3, pages + 1))
        sh = Image.new("RGB", (W * 3, (H + L) * 3 * len(ps)), "white"); dr = ImageDraw.Draw(sh)
        for pi, p in enumerate(ps):
            for c in range(1, 10):
                seq = base + (p - 1) * 9 + c - 1; r = rows.get(seq)
                x = ((c - 1) % 3) * W; y = (pi * 3 + (c - 1) // 3) * (H + L)
                path = os.path.join(a.img_dir, "trimmed", f"p{p}_c{c}.png")
                if os.path.exists(path):
                    im = Image.open(path)
                    sh.paste(im.crop((0, 0, im.width, int(im.height * 0.2))).resize((W, H)), (x, y + L))
                dr.rectangle((x, y, x + W, y + L), fill=(255, 255, 200))
                dr.text((x + 4, y + 2), f"{seq} #{r['number']} {r['name']} {r['variant']}" if r else f"{seq} (CSV に行なし)", font=f, fill="black")
        sh.save(f"{a.out_prefix}_{s0:02d}.png")
        print(f"{a.out_prefix}_{s0:02d}.png")


if __name__ == "__main__":
    main()
