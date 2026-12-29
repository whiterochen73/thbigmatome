"""合言葉の画面のブラウザの試験。本物の nginx に、画面側の app と試験用のデータを置いて Playwright を走らせる。

要るもの: cost-tool/app（画面側）と、cost-tool で `yarn install` と `yarn playwright install chromium` を済ませたもの。
どれかが無ければ失敗にする（skip しない）。GATE_SHOTS にフォルダーを渡すと画面の写真を書く。
"""
import hashlib
import json
import os
import shutil
import subprocess
import sys

import harness as h
from test_gate import TOKEN, word_conf

TOOL = h.SERVER.parent
CLI = TOOL / "node_modules/@playwright/test/cli.js"
WORD = "burauza-shiken-no-kotoba"


def main():
    for need in (TOOL / "app/index.html", TOOL / "test/fixtures/data/cards.json", CLI):
        if not need.is_file():
            print(f"NG: {need} が無いので、ブラウザの試験を走らせられない")
            return 1
    s = h.new_stack()
    s.up_dugout()
    s.install_tool()
    d = s.tool_dir
    shutil.rmtree(d / "app/releases/t1")
    shutil.copytree(TOOL / "app", d / "app/releases/t1")
    shutil.rmtree(d / "data/releases/d1")
    shutil.copytree(TOOL / "test/fixtures/data", d / "data/releases/d1")
    for e in json.loads((d / "data/releases/d1/cards.json").read_text())["entries"]:
        for c in e["cards"]:
            shutil.copy(TOOL / "test/fixtures/dummy-card.webp", d / "data/img" / c["image"])
    conf = d / "secret/word.conf"
    conf.write_text(word_conf(hashlib.sha256(WORD.encode()).hexdigest(), TOKEN))
    os.chmod(conf, 0o600)
    s.up_tool()

    total = {"expected": 0, "unexpected": 0, "skipped": 0, "flaky": 0}
    failed = False
    for project in ("sp390", "pc1440"):
        s.restart_tool()
        report = s.root / f"report-{project}.json"
        env = {**os.environ, "GATE_URL": f"https://thbig.fun:{s.ports[443]}/cost/", "GATE_WORD": WORD,
               "GATE_OUTPUT": str(s.root / "pw-output"), "PLAYWRIGHT_JSON_OUTPUT_NAME": str(report)}
        p = subprocess.run(["node", str(CLI), "test", "-c", str(h.TEST / "e2e/playwright.config.js"),
                            f"--project={project}", "--reporter=list,json"], cwd=TOOL, env=env, timeout=600)
        failed |= p.returncode != 0
        stats = json.loads(report.read_text())["stats"] if report.exists() else {}
        for k in total:
            total[k] += stats.get(k, 0)
    print("RESULT browser passed={expected} fail={unexpected} flaky={flaky} skip={skipped}".format(**total))
    ok = not failed and total["expected"] > 0 and not (total["unexpected"] or total["skipped"] or total["flaky"])
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
