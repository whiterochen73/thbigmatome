"""set-word.sh と publish.sh。Test Basis の節番号は context/thbig-team-builder-design.md のもの。"""
import hashlib
import itertools
import json
import os
import pty
import shutil
import subprocess
import unittest

import harness as h

SET_WORD = h.SERVER / "bin/set-word.sh"
PUBLISH = h.SERVER / "bin/publish.sh"
PLAIN = "Shikenyou-Aikotoba-7781"


def type_words(env, first, second):
    """端末から打つのと同じ形で set-word.sh を動かし、終了コードと画面の出力を返す。"""
    pid, fd = pty.fork()
    if pid == 0:
        os.execvpe("bash", ["bash", str(SET_WORD)], {**os.environ, **env})
    out = b""

    def read_until(marker):
        nonlocal out
        while marker not in out:
            try:
                chunk = os.read(fd, 4096)
            except OSError:
                return False
            if not chunk:
                return False
            out += chunk
        return True

    for prompt, word in (("新しい合言葉: ", first), ("もう一度: ", second)):
        if not read_until(prompt.encode()):
            break
        os.write(fd, word.encode() + b"\n")
    read_until(b"\0never\0")
    _, status = os.waitpid(pid, 0)
    os.close(fd)
    return os.waitstatus_to_exitcode(status), out.decode("utf-8", "replace")


def snapshot(root):
    out = {}
    for sub in ("app", "data", "nginx", "gate", "secret"):
        for base, dirs, files in os.walk(root / sub):
            for n in dirs + files:
                p = os.path.join(base, n)
                rel = os.path.relpath(p, root)
                if os.path.islink(p):
                    out[rel] = "-> " + os.readlink(p)
                elif os.path.isfile(p):
                    with open(p, "rb") as f:
                        out[rel] = hashlib.sha256(f.read()).hexdigest()
    return out


class ScriptsTest(unittest.TestCase):
    image_names = itertools.count(1)

    @classmethod
    def setUpClass(cls):
        cls.s = h.new_stack()
        cls.s.up_dugout()
        cls.addClassCleanup(cls.s.down)
        cls.make_repo()
        d = cls.s.tool_dir
        dc = " ".join(["docker", "compose", "-p", h.TOOL, "-f", "compose.yml", "-f", str(cls.s.tool_override)])
        cls.env = {**cls.s.env, "COST_TOOL_DIR": str(d), "PROJ_DIR": str(h.REPO), "REPO_DIR": str(cls.work),
                   "DC_CMD": " ".join(cls.s.dugout_dc), "COST_DC_CMD": dc, "COST_TOOL_SSH": "local",
                   "DUGOUT_VERSION": "v9.9.9"}
        cls.ok(cls.publish("setup", "cost-tool-v1.0.0"))
        cls.ok(cls.publish("publish-app", "cost-tool-v1.0.0"))
        rc, out = type_words(cls.env, "shikenyou-no-kotoba", "shikenyou-no-kotoba")
        assert rc == 0, out

    @classmethod
    def git(cls, *args):
        return h.run(["git", "-C", cls.work, "-c", "user.name=t", "-c", "user.email=t@example.invalid", *args])

    @classmethod
    def make_repo(cls):
        """本番の checkout と GitHub の代わり。"""
        origin = cls.s.root / "origin.git"
        cls.work = cls.s.root / "repo"
        h.run(["git", "init", "-q", "--bare", origin])
        h.run(["git", "init", "-q", cls.work])
        cls.git("remote", "add", "origin", str(origin))
        for n in ("nginx", "gate"):
            shutil.copytree(h.SERVER / n, cls.work / "cost-tool/server" / n)
        shutil.copy(h.SERVER / "compose.yml", cls.work / "cost-tool/server/compose.yml")
        app = cls.work / "cost-tool/app"
        (app / "competitions").mkdir(parents=True)

        def tag(name, version, data_format=1, total=200, extra=None):
            (app / "index.html").write_text(f"<!doctype html>APP {name}")
            (app / "version.json").write_text(json.dumps({"version": version, "dataFormat": data_format}))
            comp = json.loads((h.FIX / "competition.json").read_text())
            comp["totalCap"] = total
            (app / "competitions/pennant.json").write_text(json.dumps(comp, ensure_ascii=False))
            if extra:
                extra()
            cls.git("add", "cost-tool")
            cls.git("commit", "-qm", name)
            cls.git("tag", "-a", name, "-m", name)

        # Dugout の版のタグ。この後に cost-tool のタグが並ぶ
        cls.git("add", "cost-tool")
        cls.git("commit", "-qm", "dugout")
        cls.git("tag", "-a", "v1.2.4", "-m", "v1.2.4")
        tag("cost-tool-v1.0.0", "1.0.0")
        tag("cost-tool-v1.0.1", "1.0.1")
        tag("cost-tool-v2.0.0", "2.0.0", data_format=2)
        tag("cost-tool-v1.1.0", "1.1.0", total=210)
        tag("cost-tool-v1.2.0", "1.2.0", extra=lambda: (app / "leak").symlink_to("../../secret/word.conf"))
        (app / "leak").unlink()
        cls.git("add", "-u", "cost-tool")
        cls.git("commit", "-qm", "after")
        cls.git("push", "-q", "origin", "HEAD:main", "--tags")
        cls.git("tag", "-a", "cost-tool-local-only", "-m", "x")

    @classmethod
    def publish(cls, *args, env=None):
        with open(PUBLISH) as f:
            return subprocess.run(["bash", "-s", "--", *args], stdin=f, capture_output=True, text=True,
                                  env={**os.environ, **cls.env, **(env or {})}, timeout=600)

    @staticmethod
    def ok(p):
        if p.returncode != 0:
            raise AssertionError(f"rc={p.returncode}\n{p.stdout}\n{p.stderr}")
        return p.stdout + p.stderr

    def ng(self, p, pattern):
        self.assertNotEqual(p.returncode, 0, p.stdout + p.stderr)
        self.assertRegex(p.stdout + p.stderr, pattern)

    def setUp(self):
        (self.s.ctl / "mode").write_text("ok")
        shutil.copy(h.FIX / "cards.json", self.s.ctl / "src/cards.json")
        shutil.copy(h.FIX / "costs/pennant.json", self.s.ctl / "src/costs/pennant.json")

    def published(self):
        d = self.s.tool_dir / "data/current"
        return (d / "cards.json").read_bytes(), (d / "costs/pennant.json").read_bytes()

    def served(self, path="data/meta.json"):
        """コンテナの中から、通行用の値を付けて取る。"""
        conf = (self.s.tool_dir / "secret/word.conf").read_text()
        token = conf.split("cost_tool_pass $pass")[1].split('"')[1]
        return self.s.tool("exec", "-T", "cost-tool", "wget", "-qO-", "--header", f"Cookie: cost_tool_pass={token}",
                           f"http://127.0.0.1:8080/{path}").stdout

    def change_source(self):
        cards = json.loads((self.s.ctl / "src/cards.json").read_text())
        costs = json.loads((self.s.ctl / "src/costs/pennant.json").read_text())
        gone = cards["entries"].pop()
        del costs["entries"][gone["id"]]
        first = cards["entries"][0]
        first["cards"][0]["image"] = f"{first['cards'][0]['seq']}-{next(self.image_names):012x}.webp"
        costs["entries"][first["id"]]["contracts"]["two"] = 99
        (self.s.ctl / "src/cards.json").write_text(json.dumps(cards, ensure_ascii=False))
        (self.s.ctl / "src/costs/pennant.json").write_text(json.dumps(costs, ensure_ascii=False))
        return gone, first

    # --- set-word.sh ---
    def set_word(self, first, second=None, env=None):
        return type_words({**self.env, **(env or {})}, first, first if second is None else second)

    def conf(self):
        return (self.s.tool_dir / "secret/word.conf")

    def test_set_word_matches_words_json(self):
        """§8.3 の 5・§2.3"""
        words = json.loads((h.FIX / "words.json").read_text())
        tokens = set()
        for w in words:
            rc, out = self.set_word(w["input"])
            self.assertEqual(rc, 0, out)
            text = self.conf().read_text()
            self.assertIn(f'"{w["sha256"]}" 1;', text, w["input"])
            tokens.add(text.split("cost_tool_pass $pass")[1].split('"')[1])
            self.assertEqual(os.stat(self.conf()).st_mode & 0o777, 0o600)
        self.assertEqual(len(tokens), len(words), "乱数は毎回作り直す")
        self.s.restart_tool()
        r = h.request(self.s.ports[443], "/cost/enter", headers={"X-Word": words[-1]["sha256"]})
        self.assertEqual(r.status, 200)

    def test_set_word_and_gate_js_agree_on_odd_spaces(self):
        """§2.2: 画面と同じ表記の統一"""
        text = "Ａ\u3000b\ufeffＣ\u2028d\u00a0E\u200bﾞ"
        js = h.run(["node", "-e", "const {normalizeWord}=require(process.argv[1]);"
                    "process.stdout.write(normalizeWord(process.argv[2]))", h.SERVER / "gate/gate.js", text]).stdout
        rc, out = self.set_word(text)
        self.assertEqual(rc, 0, out)
        self.assertIn(hashlib.sha256(js.encode()).hexdigest(), self.conf().read_text())

    def test_set_word_leaves_no_plain_text(self):
        """§2.3・§8.3 の 5: 画面・ログ・サーバーのファイルに残らない"""
        rc, out = self.set_word(PLAIN)
        self.assertEqual(rc, 0, out)
        logs = "\n".join(sum(self.s.logs().values(), []))
        for needle in (PLAIN, PLAIN.lower()):
            self.assertNotIn(needle, out)
            self.assertNotIn(needle, logs)
            p = h.run(["grep", "-rIl", needle, self.s.tool_dir], check=False)
            self.assertEqual(p.stdout, "")
        self.assertNotRegex(out, r"[0-9a-f]{64}")

    def test_set_word_sends_only_the_hash(self):
        """§2.3: ssh の引数にも入力にも合言葉は無い。ハッシュは引数に出さない"""
        stub = self.s.root / "ssh-stub"
        stub.mkdir(exist_ok=True)
        (stub / "ssh").write_text('#!/bin/sh\nprintf "%s\\n" "$*" > "$SSH_LOG.argv"\ncat > "$SSH_LOG.stdin"\n')
        (stub / "ssh").chmod(0o755)
        log = stub / "log"
        rc, out = self.set_word(PLAIN, env={"COST_TOOL_SSH": "test-host", "SSH_LOG": str(log),
                                            "PATH": f"{stub}:{os.environ['PATH']}"})
        self.assertEqual(rc, 0, out)
        argv = (stub / "log.argv").read_text()
        body = (stub / "log.stdin").read_text()
        digest = hashlib.sha256(PLAIN.lower().encode()).hexdigest()
        self.assertEqual(argv.strip(), "test-host bash -s")
        self.assertIn(digest, body)
        self.assertNotIn(PLAIN, body)
        self.assertNotIn(PLAIN.lower(), body)

    def test_set_word_rejects_and_keeps_previous(self):
        """§2.3: 2 回の不一致・空・点検の失敗では前の設定を残す"""
        self.assertEqual(self.set_word("mae-no-kotoba")[0], 0)
        before = self.conf().read_bytes()
        self.assertNotEqual(self.set_word("abc-def-ghi", "abc-def-ghj")[0], 0)
        self.assertNotEqual(self.set_word(" \u3000 ")[0], 0)
        nginx = self.s.tool_dir / "nginx/nginx.conf"
        saved = nginx.read_text()
        try:
            nginx.write_text(saved + "\nbroken;\n")
            rc, out = self.set_word("tsugi-no-kotoba")
            self.assertNotEqual(rc, 0, out)
        finally:
            nginx.write_text(saved)
        self.assertEqual(self.conf().read_bytes(), before)
        self.assertEqual(sorted(p.name for p in self.conf().parent.iterdir()), ["word.conf"])

    # --- publish.sh ---
    def test_check_changes_nothing(self):
        """§4.6 check"""
        self.ok(self.publish("publish"))
        gone, first = self.change_source()
        before = snapshot(self.s.tool_dir)
        out = self.ok(self.publish("check"))
        self.assertEqual(snapshot(self.s.tool_dir), before)
        self.assertIn(f"減ったカード {len(gone['cards'])}\n", out)
        self.assertIn(gone["name"], out)
        self.assertRegex(out, "two [0-9]+ → 99")
        self.assertRegex(out, "コスト無し 1 人")
        out = self.ok(self.publish())
        self.assertEqual(snapshot(self.s.tool_dir), before, "指定なしは check")

    def test_publish_and_rollback(self):
        """§4.6 publish・rollback data、§6 current の付け替え"""
        self.ok(self.publish("publish"))
        old = self.published()
        old_link = os.readlink(self.s.tool_dir / "data/current")
        self.change_source()
        out = self.ok(self.publish("publish"))
        self.assertIn("new_images=1", out)
        new = self.published()
        self.assertNotEqual(old, new)
        self.assertEqual(json.loads(self.served())["dugoutVersion"], "v9.9.9")
        self.assertIn('"two":99', self.served("data/costs/pennant.json"))
        self.ok(self.publish("rollback", "data"))
        self.assertEqual(self.published(), old)
        self.assertEqual(os.readlink(self.s.tool_dir / "data/current"), old_link)
        self.assertEqual(self.served("data/cards.json").encode(), old[0])
        self.ok(self.publish("publish"))
        self.assertEqual(self.published(), new)
        self.ok(self.publish("rollback", "data"))
        self.assertEqual(self.published(), old, "戻した版を飛ばして 1 つ前に戻る")

    def test_broken_export_keeps_published(self):
        """§4.6 の点検・§8.3 の 6: SHA-256・format・上限・画像・書き出しの失敗"""
        self.ok(self.publish("publish"))
        self.change_source()
        before = snapshot(self.s.tool_dir)
        served = self.served("data/cards.json")
        for mode, why in (("sha", "SHA-256"), ("format", "format"), ("limit", "上限.*totalCap"),
                          ("noimage", "画像が無い"), ("fail", "EXPORT NG: 区分の欠け")):
            (self.s.ctl / "mode").write_text(mode)
            for cmd in ("publish",) if mode == "noimage" else ("check", "publish"):
                self.ng(self.publish(cmd), why)
                self.assertEqual(snapshot(self.s.tool_dir), before, f"{mode} {cmd}")
        self.assertEqual(self.served("data/cards.json"), served)
        self.assertEqual(list((self.s.tool_dir / "tmp").iterdir()), [])

    def test_failure_while_writing_keeps_published(self):
        """§8.3 の 6: 途中で失敗しても公開中のデータは変わらない"""
        self.ok(self.publish("publish"))
        self.change_source()
        before = self.published(), os.readlink(self.s.tool_dir / "data/current")
        releases = self.s.tool_dir / "data/releases"
        releases.chmod(0o555)
        try:
            self.ng(self.publish("publish"), "停止")
        finally:
            releases.chmod(0o755)
        self.assertEqual((self.published(), os.readlink(self.s.tool_dir / "data/current")), before)

    def test_low_memory_stops(self):
        """§4.6: 空きメモリ 400MB 以上"""
        before = snapshot(self.s.tool_dir)
        for cmd in ("check", "publish"):
            self.ng(self.publish(cmd, env={"MIN_FREE_MB": "99999999"}), "メモリ")
        self.assertEqual(snapshot(self.s.tool_dir), before)

    def test_publish_app_and_rollback_app(self):
        """§4.6 publish-app・rollback app、§1.4 の外の物を載せない"""
        self.ok(self.publish("publish"))
        app = self.s.tool_dir / "app/current"
        # ほかの試験で公開した版の記録を消して、今の版だけにする
        (self.s.tool_dir / "app/history").write_text("cost-tool-v1.0.0\n")
        self.ok(self.publish("publish-app", "cost-tool-v1.0.1"))
        self.assertIn("v1.0.1", (app / "index.html").read_text())
        self.assertIn("v1.0.1", self.served("index.html"))
        before = snapshot(self.s.tool_dir)
        for tag, why in (("cost-tool-v2.0.0", "format"), ("cost-tool-v1.1.0", "上限"),
                         ("cost-tool-v1.2.0", "リンク"), ("cost-tool-local-only", "GitHub"),
                         ("cost-tool-v0.0.0", "無い"), ("../x", "タグの名前"), ("cost-tool-v1.0.1", "公開中")):
            self.ng(self.publish("publish-app", tag), why)
            self.assertEqual(snapshot(self.s.tool_dir), before, tag)
        self.ok(self.publish("rollback", "app"))
        self.assertIn("v1.0.0", (app / "index.html").read_text())
        self.ng(self.publish("rollback", "app"), "戻り先が無い")
        self.assertIn("v1.0.0", (app / "index.html").read_text())

    def test_format_change_needs_explicit_allow(self):
        """§3: format を上げる時は、画面を先に差し替えてから公開する"""
        self.ok(self.publish("publish"))
        self.ok(self.publish("publish-app", "cost-tool-v2.0.0", env={"ALLOW_MISMATCH": "1"}))
        try:
            self.ng(self.publish("publish"), "format")
            (self.s.ctl / "mode").write_text("format")
            self.ok(self.publish("publish"))
            self.ng(self.publish("rollback", "data"), "format")
        finally:
            (self.s.ctl / "mode").write_text("ok")
            self.ok(self.publish("publish-app", "cost-tool-v1.0.0", env={"ALLOW_MISMATCH": "1"}))
            self.ok(self.publish("publish"))

    def test_dugout_version_skips_tool_tags(self):
        """§3.4 dugoutVersion: DUGOUT_VERSION を指定しない時は Dugout のタグだけを見る"""
        self.ok(self.publish("publish", env={"DUGOUT_VERSION": ""}))
        self.assertRegex(json.loads(self.served())["dugoutVersion"], r"^v1\.2\.4-\d+-g[0-9a-f]+$")

    def test_image_read_lines_are_hidden(self):
        """§4.1: 画像の読み出しの記録は省き、失敗の理由は出す"""
        self.ok(self.publish("publish"))
        self.change_source()
        out = self.ok(self.publish("publish"))
        self.assertNotIn("Downloaded file", out)
        self.assertIn("EXPORT OK", out)
        self.assertIn("画像の読み出しの記録 1 行は省いた", out)
        (self.s.ctl / "mode").write_text("fail")
        p = self.publish("publish")
        self.ng(p, "EXPORT NG: 区分の欠け")
        self.assertNotIn("Downloaded file", p.stdout + p.stderr)

    def test_no_cost_increase_is_noticed(self):
        """§4.6 check: コスト無しの人数。前回から増えた時は終わりにもう一度出す"""
        self.ok(self.publish("publish"))
        out = self.ok(self.publish("check"))
        self.assertIn("コスト無し 1 人（前回 1 人）", out)
        self.assertNotIn("!!! 注意", out)
        costs = json.loads((self.s.ctl / "src/costs/pennant.json").read_text())
        costs["entries"]["164"] = {"contracts": {}, "fieldCost": None}
        (self.s.ctl / "src/costs/pennant.json").write_text(json.dumps(costs, ensure_ascii=False))
        for cmd in ("check", "publish"):
            p = self.publish(cmd)
            self.ok(p)
            self.assertIn("コスト無し 2 人（前回 1 人）", p.stdout)
            last = p.stdout.strip().splitlines()[-1]
            self.assertRegex(last, r"^!!! 注意: コスト無しになった選手 1 人: 164 有原 翼", cmd)
        self.assertNotIn("!!! 注意", self.ok(self.publish("check")))

    def definitions(self):
        return {k: v for k, v in snapshot(self.s.tool_dir).items() if k.startswith(("nginx/", "gate/"))}

    def mv_stub(self, *fail_patterns):
        """mv を、引数が型に合う時だけ失敗させる。"""
        stub = self.s.root / "mv-stub"
        stub.mkdir(exist_ok=True)
        cases = "".join(f'case "$*" in {p}) exit 1 ;; esac\n' for p in fail_patterns)
        (stub / "mv").write_text(f'#!/bin/sh\n{cases}exec /bin/mv "$@"\n')
        (stub / "mv").chmod(0o755)
        return {"PATH": f"{stub}:{os.environ['PATH']}"}

    def test_setup_failure_restores_definitions(self):
        """setup の途中の失敗では、前の定義に戻す。戻せない時は退避先を残して場所を出す"""
        before = self.definitions()
        compose = (self.s.tool_dir / "compose.yml").read_bytes()
        p = self.publish("setup", "cost-tool-v1.0.0", env=self.mv_stub('*"src/cost-tool/server/gate "*'))
        self.ng(p, "gate を置けない。前の定義に戻した")
        self.assertEqual(self.definitions(), before)
        self.assertEqual((self.s.tool_dir / "compose.yml").read_bytes(), compose)
        self.assertEqual(list(self.s.tool_dir.glob("setup-backup*")), [])

        env = self.mv_stub('*"src/cost-tool/server/gate "*', '*"setup-backup."*"/nginx "*"/nginx"')
        p = self.publish("setup", "cost-tool-v1.0.0", env=env)
        kept = list(self.s.tool_dir.glob("setup-backup*"))
        try:
            self.ng(p, "setup-backup")
            self.assertEqual(len(kept), 1)
            self.assertTrue((kept[0] / "nginx/nginx.conf").is_file(), "退避した定義が残る")
        finally:
            for d in kept:
                shutil.rmtree(self.s.tool_dir / "nginx", ignore_errors=True)
                shutil.move(d / "nginx", self.s.tool_dir / "nginx")
                shutil.rmtree(d)
        self.ok(self.publish("setup", "cost-tool-v1.0.0"))

    def test_first_setup_failure_says_what_happened(self):
        """初回の setup の途中の失敗: 戻す定義は無いので、置きかけた定義を消してそう伝える"""
        for n, gate in enumerate(("compose.yml", "nginx", "gate")):
            d = self.s.root / f"first-{n}"
            env = {**self.mv_stub(f'*"src/cost-tool/server/{gate} "*'), "COST_TOOL_DIR": str(d)}
            p = self.publish("setup", "cost-tool-v1.0.0", env=env)
            self.ng(p, "初回なので戻す定義は無い。置きかけた定義は消した")
            self.assertNotIn("前の定義", p.stdout + p.stderr, gate)
            for left in ("compose.yml", "nginx", "gate"):
                self.assertFalse((d / left).exists(), f"{gate} で失敗した後に {left} が残る")
            self.assertEqual(list(d.glob("setup-backup*")), [], gate)

    def test_wrong_usage(self):
        before = snapshot(self.s.tool_dir)
        for args in (("delete",), ("rollback",), ("rollback", "all"), ("publish-app",), ("setup",)):
            self.ng(self.publish(*args), "停止")
        self.assertEqual(snapshot(self.s.tool_dir), before)


if __name__ == "__main__":
    unittest.main()
