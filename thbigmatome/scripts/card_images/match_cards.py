#!/usr/bin/env python3
"""PDF の各カードの文字（背番号・名前・付記）を player_cards.csv の 1 行に突き合わせ、PDF の位置が card_seq の並びと合うかを調べる。
合わない時は --slot-dir で、切った画像を card_seq の位置（rake の式の位置）へ付け直したファイル名で写す。

  使い方（PDF の文字は pdftotext で読む。文字層が無い PDF では使えない）:
    python3 match_cards.py 入力.pdf player_cards.csv PM2027 --preset pm2027 --cut-dir 切った先 --slot-dir 付け直し先
  出力: 並びが一致したか・CSV に当たらない PDF のカード・PDF に無い CSV の行・曖昧な当たり。--map-out で対応を JSON に残す
  付け直し先は {slot-dir}/trimmed/p{..}_c{..}.png（card_seq の位置）と manifest.csv。PDF に無い行は欠番になる（旧版の画像を手で足す）
"""
import argparse, csv, json, os, re, shutil, subprocess, sys, unicodedata
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import grid


def norm(s: str) -> str:
    return re.sub(r"[\s()（）]", "", unicodedata.normalize("NFKC", s))


def heads(pdf, g, pages):
    k = 72 / grid.DPI
    out = []
    for p in range(1, pages + 1):
        for r in range(3):
            for c in range(3):
                x0, y0, x1, y1 = grid.cell(g, r, c)
                t = subprocess.run(["pdftotext", "-f", str(p), "-l", str(p), "-x", str(round(x0 * k)), "-y", str(round(y0 * k)),
                                    "-W", str(round((x1 - x0) * k)), "-H", str(round((y1 - y0) * k)), "-layout", pdf, "-"],
                                   capture_output=True, text=True, check=True).stdout
                lines = [l.strip() for l in t.splitlines() if l.strip()]
                out.append({"p": p, "c": r * 3 + c + 1, "head": lines[:5]})
    return out


def number_and_name(head):
    """見出しの行から（背番号, 名前＋付記の正規化）を取る。取れなければ (None, None)"""
    for i, l in enumerate(head):
        l = unicodedata.normalize("NFKC", l)
        m = re.match(r"^(\d+)\s+(\S+(?:\s\S)?)\s+(.*)$", l)
        if m and i >= 1 and not l.startswith("(") and "オリジナル" not in l:
            return str(int(m.group(1))), norm(m.group(3))
    return None, None


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("pdf"); ap.add_argument("csv"); ap.add_argument("card_source")
    ap.add_argument("--cut-dir", help="cut_cards.py の出力先（--slot-dir を使う時に要る）")
    ap.add_argument("--slot-dir")
    ap.add_argument("--map-out")
    grid.add_grid_args(ap)
    a = ap.parse_args()
    g = grid.grid_from_args(a)
    rows = [r for r in csv.DictReader(open(a.csv, encoding="utf-8")) if r["card_source"] == a.card_source]
    rows.sort(key=lambda r: int(r["card_seq"]))
    base = int(rows[0]["card_seq"])
    pages = int(re.search(r"Pages:\s+(\d+)", subprocess.run(["pdfinfo", a.pdf], capture_output=True, text=True, check=True).stdout).group(1))
    cells = heads(a.pdf, g, pages)
    print(f"PDF {len(cells)} 枚 / CSV {len(rows)} 行（{a.card_source}・先頭 card_seq={base}）")

    used, assign, problems = set(), {}, []
    for cell in cells:
        num, h = number_and_name(cell["head"])
        cand = []
        for r in rows:
            if num is None or str(int(r["number"])) != num:
                continue
            nm, var = r["name"], r.get("variant", "")
            b = norm(r["base_player_name"]) if r.get("base_player_name") else norm(re.sub(r"\s*\([^)]*\)\s*$", "", nm))
            ok = b in h and (not var or norm(var) in h)
            if ok and not var and re.search(r"\((\d)\)\s*$", nm):
                ok = norm(nm) in h
            if ok:
                cand.append(r)
        if len(cand) > 1:
            free = [r for r in cand if int(r["card_seq"]) not in used]
            cand = sorted(free or cand, key=lambda r: -len(norm(r["name"])))[:1]
        if len(cand) == 1 and int(cand[0]["card_seq"]) not in used:
            assign[(cell["p"], cell["c"])] = int(cand[0]["card_seq"]); used.add(int(cand[0]["card_seq"]))
        else:
            problems.append((cell, num, h))
    # 2 回目: 背番号が同じで未使用の行がちょうど 1 つなら当てる（付記の印字が PDF と CSV で違う行）。必ず画像を目で確かめる
    second = {}
    for cell, num, h in problems:
        free = [r for r in rows if num is not None and str(int(r["number"])) == num and int(r["card_seq"]) not in used]
        if len(free) == 1:
            seq = int(free[0]["card_seq"]); second[(cell["p"], cell["c"])] = seq; used.add(seq)
    assign.update(second)
    unresolved = [(c["p"], c["c"], n, h) for c, n, h in problems if (c["p"], c["c"]) not in second]

    shifted = [(k, s) for k, s in assign.items() if s != base + (k[0] - 1) * 9 + (k[1] - 1)]
    print(f"当たった: {len(assign)}（うち背番号だけで当てた 2 回目: {len(second)}）")
    for k, s in sorted(second.items()):
        print(f"  2 回目 p{k[0]}_c{k[1]} -> {s}（画像で名前を確かめること）")
    print("PDF の並び = card_seq の並び:", "はい（付け直し不要）" if not shifted and len(assign) == len(cells) else f"いいえ（位置が違うカード {len(shifted)} 枚）")
    print("CSV に当たらない PDF のカード（重複して載っている・CSV に行が無い）:", [(p, c, n, h) for p, c, n, h in unresolved])
    print("PDF に無い CSV の行:", [(r["card_seq"], r["number"], r["name"]) for r in rows if int(r["card_seq"]) not in used])
    if a.map_out:
        json.dump({f"{p},{c}": s for (p, c), s in assign.items()}, open(a.map_out, "w"), ensure_ascii=False, indent=1)
    if a.slot_dir:
        if not a.cut_dir:
            ap.error("--slot-dir には --cut-dir が要る")
        dst = os.path.join(a.slot_dir, "trimmed"); os.makedirs(dst, exist_ok=True)
        by = {r["card_seq"]: r for r in rows}
        w = csv.writer(open(os.path.join(a.slot_dir, "manifest.csv"), "w", newline="", encoding="utf-8"))
        w.writerow(["card_seq", "file", "pdf_position", "csv_name", "csv_variant"])
        for (p, c), s in sorted(assign.items(), key=lambda t: t[1]):
            i = s - base; f = f"p{i // 9 + 1}_c{i % 9 + 1}.png"
            shutil.copy(os.path.join(a.cut_dir, "trimmed", f"p{p}_c{c}.png"), os.path.join(dst, f))
            w.writerow([s, f, f"p{p}_c{c}", by[str(s)]["name"], by[str(s)].get("variant", "")])
        print(f"{len(assign)} 枚を card_seq の位置で {dst} へ写した")


if __name__ == "__main__":
    main()
