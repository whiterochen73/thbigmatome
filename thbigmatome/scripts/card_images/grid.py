"""カード PDF の枠の座標（600dpi の画素）。3x3 で 1 ページ 9 枚。cut_cards.py / match_cards.py / make_sheet.py が共有する。"""
import argparse

# 版ごとの座標。--probe で測った値。新しい版は --probe で測って足すか、引数で直接渡す
PRESETS = {
    # THBIG2026.pdf（2026 版）: 枠 x=228+1501.67k、縦は 468 / 2493 / 4520 から約 2028
    "thbig2026": dict(x0=228.0, card_w=1501.67, tops=[468, 2493, 4520], card_h=2028),
    # PM2027.pdf（12/10 版）: 枠 x=215+1510k、縦は 425 / 2479 / 4534 から約 2054
    "pm2027": dict(x0=215.0, card_w=1510.0, tops=[425, 2479, 4534], card_h=2054),
    # hachinai6.3.pdf（ハチナイ 6.3 版）: 枠 x=224+1504k、縦は 479 / 2498 / 4517 から約 2020
    "hachinai63": dict(x0=224.0, card_w=1504.0, tops=[479, 2498, 4517], card_h=2020),
}
DPI = 600


def add_grid_args(ap: argparse.ArgumentParser) -> None:
    ap.add_argument("--preset", choices=sorted(PRESETS), help="枠の座標の既定値（版ごと）")
    ap.add_argument("--x0", type=float, help="左端の x（画素）")
    ap.add_argument("--card-w", type=float, help="カードの幅（画素）")
    ap.add_argument("--tops", help="3 行の上端の y（画素）。例 468,2493,4520")
    ap.add_argument("--card-h", type=float, help="カードの高さ（画素）")


def grid_from_args(a) -> dict:
    g = dict(PRESETS[a.preset]) if a.preset else {}
    if a.x0 is not None: g["x0"] = a.x0
    if a.card_w is not None: g["card_w"] = a.card_w
    if a.tops: g["tops"] = [int(t) for t in a.tops.split(",")]
    if a.card_h is not None: g["card_h"] = a.card_h
    missing = [k for k in ("x0", "card_w", "tops", "card_h") if k not in g]
    if missing:
        raise SystemExit(f"枠の座標が足りない: {missing}（--preset か引数で渡す。測るには cut_cards.py --probe）")
    return g


def cell(g: dict, row: int, col: int):
    """(x0, y0, x1, y1) の画素。row・col は 0 始まり"""
    x0 = round(g["x0"] + g["card_w"] * col)
    x1 = round(g["x0"] + g["card_w"] * (col + 1)) + 1
    y0 = g["tops"][row] - 1
    return x0, y0, x1, y0 + int(g["card_h"])
