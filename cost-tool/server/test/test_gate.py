"""URL の動きと合言葉。Test Basis の節番号は context/thbig-team-builder-design.md のもの。"""
import hashlib
import json
import os
import pathlib
import re
import time
import unittest

import harness as h

WORD_HASH = hashlib.sha256("しけんよう-あいことば".encode()).hexdigest()
OTHER_HASH = hashlib.sha256(b"wrong-test-word").hexdigest()
TOKEN = "a1" * 32
TOKEN2 = "b2" * 32
SECRETS = ("TOOL-INDEX", "TOOL-CSS", "TOOL-JS", "TOOL-META", "TOOL-IMG", '"entries"', '"dataFormat"', '"uniqueCharacter"')


def word_conf(word_hash, token):
    return (f'map $http_x_word $word_ok {{ default 0; "{word_hash}" 1; }}\n'
            f'map $cookie_cost_tool_pass $pass {{ default 0; "{token}" 1; }}\n'
            f'map $word_ok $set_cookie {{ 0 ""; 1 "cost_tool_pass={token}; Path=/; Max-Age=7776000; '
            f'Secure; HttpOnly; SameSite=Lax"; }}\n')


class GateTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.s = h.new_stack()
        cls.s.up_dugout()
        cls.s.install_tool()
        cls.write_word(WORD_HASH, TOKEN)
        cls.s.up_tool()
        cls.addClassCleanup(cls.s.down)

    @classmethod
    def write_word(cls, word_hash, token):
        conf = cls.s.tool_dir / "secret/word.conf"
        conf.write_text(word_conf(word_hash, token))
        os.chmod(conf, 0o600)

    def get(self, path, token=None, **kw):
        headers = dict(kw.pop("headers", {}))
        if token is not None:
            headers["Cookie"] = f"cost_tool_pass={token}"
        return h.request(self.s.ports[443], path, headers=headers, **kw)

    def http(self, path, **kw):
        return h.request(self.s.ports[80], path, tls=False, **kw)

    def enter(self, word=WORD_HASH, **kw):
        headers = dict(kw.pop("headers", {}))
        if word is not None:
            headers["X-Word"] = word
        return self.get("/cost/enter", headers=headers, **kw)

    def wait_for_reload(self, old, new, in_a_row=5, timeout=15):
        """reload は非同期で、古い worker がしばらく受けることがある。
        古い値が 403・新しい値が 200 の組が続けて返るまで、要求を送り直す（期限つき）。"""
        deadline = time.monotonic() + timeout
        seen, got = 0, None
        while seen < in_a_row and time.monotonic() < deadline:
            got = (self.get("/cost/data/cards.json", token=old).status,
                   self.get("/cost/data/cards.json", token=new).status)
            seen = seen + 1 if got == (403, 200) else 0
        self.assertEqual((seen, got), (in_a_row, (403, 200)))

    def assert_no_content(self, r, msg):
        text = r.body.decode("utf-8", "replace")
        for s in SECRETS:
            self.assertNotIn(s, text, msg)

    def all_tool_files(self):
        d = self.s.tool_dir
        out = []
        for base, prefix in ((d / "app/current", ""), (d / "data/current", "data/"), (d / "data/img", "img/")):
            root = base.resolve()
            out += [prefix + str(p.relative_to(root)) for p in sorted(root.rglob("*")) if p.is_file()]
        return out

    # --- §1.2 URL ごとの動き ---
    def test_cost_without_slash_is_301(self):
        """§1.2 2 行目"""
        for r in (self.get("/cost"), self.http("/cost")):
            self.assertEqual((r.status, r.header("Location")), (301, "https://thbig.fun/cost/"))

    def test_http_cost_path_is_301_to_https(self):
        """§1.2 3 行目"""
        r = self.http("/cost/data/cards.json?x=1")
        self.assertEqual((r.status, r.header("Location")), (301, "https://thbig.fun/cost/data/cards.json?x=1"))

    def test_others_are_302_to_dugout(self):
        """§1.2 4 行目"""
        for path in ("/", "/team/", "/costs", "/costs/", "/Cost/", "/COST/data/cards.json", "/cos", "/a?b=1",
                     "/index.html"):
            for r in (self.get(path), self.http(path)):
                self.assertEqual((r.status, r.header("Location")), (302, "https://dugout.thbig.fun" + path), path)

    def test_acme_challenge_is_kept(self):
        """§1.2 5 行目: 転送せず、webroot を見る（代役には置いていないので 404）"""
        r = self.http("/.well-known/acme-challenge/x")
        self.assertEqual((r.status, r.header("Location")), (404, None))

    def test_dugout_host_is_unchanged(self):
        """§8.3 の 3: dugout.thbig.fun 側"""
        r = self.get("/cost/", host="dugout.thbig.fun")
        self.assertIn(b"<title>dugout</title>", r.body)
        r = self.get("/api/v1/x", host="dugout.thbig.fun")
        got = json.loads(r.body)
        self.assertEqual((got["path"], got["headers"]["x-forwarded-proto"]), ("/api/v1/x", "https"))

    # --- §2.5 と §8.3 の 2: 合言葉が無いと何も取れない ---
    def test_no_cookie_shows_gate_on_same_url(self):
        """§2.5 1 行目"""
        r = self.get("/cost/")
        self.assertEqual(r.status, 200)
        self.assertIn("コスト検索・チーム編成", r.body.decode())
        self.assertIn(b'src="./gate.js"', r.body)
        self.assert_no_content(r, "/cost/")

    def test_no_cookie_cannot_get_any_file(self):
        """§8.3 の 2: app/・data/・img/ の全ファイル"""
        files = self.all_tool_files()
        self.assertGreaterEqual(len(files), 25)
        for f in files:
            for token in (None, "", "0" * 64):
                r = self.get("/cost/" + f, token=token)
                self.assertEqual(r.status, 403, f)
                self.assert_no_content(r, f)

    def test_gate_parts_are_available(self):
        """§8.3 の 2: 合言葉の画面の部品"""
        self.assertIn(b'<link rel="icon" href="./gate.svg" type="image/svg+xml">', self.get("/cost/").body)
        for f, mime in (("gate.js", "javascript"), ("gate.css", "text/css"), ("gate.svg", "image/svg+xml")):
            r = self.get("/cost/" + f)
            self.assertEqual(r.status, 200, f)
            self.assertIn(mime, r.header("Content-Type"))
        for f in ("gate.html", "enter-ok/1", "favicon.svg", "word.conf", "secret/word.conf", "compose.yml"):
            self.assertIn(self.get("/cost/" + f).status, (403, 404), f)

    def test_path_tricks(self):
        """§2.5 2 行目: //・..・%2e・%2f・大文字小文字・末尾の /"""
        paths = ["//cost/data/cards.json", "/cost//data/cards.json", "/cost/data//cards.json",
                 "/cost/./data/cards.json", "/cost/js/../data/cards.json", "/cost/%2e%2e/cost/data/cards.json",
                 "/cost/gate.js/../data/cards.json", "/cost/gate.js%2f..%2fdata/cards.json",
                 "/cost%2fdata%2fcards.json", "/cost/%64ata/cards.json", "/cost/Data/cards.json",
                 "/cost/DATA/CARDS.JSON", "/cost/data/cards.json/", "/cost/index.html/", "/cost/enter/../index.html",
                 "/cost/../cost/index.html", "/cost/img/../data/meta.json", "/cost/img/..%2fdata/meta.json",
                 "/cost/data/..%2f..%2fsecret/word.conf", "/cost/img../secret/word.conf",
                 "/cost/data%0a/cards.json", "/cost/%0a/data/cards.json", "/Cost/data/cards.json"]
        for p in paths:
            r = self.get(p)
            self.assertNotIn(WORD_HASH.encode(), r.body, p)
            self.assertNotIn(TOKEN.encode(), r.body, p)
            self.assert_no_content(r, p)
            self.assertIn(r.status, (200, 302, 400, 403, 404), p)
        for p in ("/cost/%2e%2e/secret/word.conf", "/cost/../../etc/nginx/secret/word.conf"):
            r = self.get(p, token=TOKEN)
            self.assertNotIn(TOKEN.encode(), r.body, p)

    def test_methods_other_than_get(self):
        """§2.2: 要求は GET。ほかのメソッドでは中身も Cookie も返さない"""
        for method in ("POST", "PUT", "DELETE", "OPTIONS", "PATCH", "TRACE"):
            for path in ("/cost/", "/cost/data/cards.json", "/cost/index.html", "/cost/gate.js"):
                for token in (None, TOKEN):
                    r = self.get(path, method=method, token=token)
                    self.assertIn(r.status, (403, 405), f"{method} {path}")
                    self.assert_no_content(r, f"{method} {path}")
        self.s.restart_tool()
        for method in ("POST", "PUT", "DELETE"):
            r = self.enter(method=method)
            self.assertEqual((r.status, r.header("Set-Cookie")), (403, None), method)

    # --- §2.2 /enter ---
    def test_correct_word(self):
        """§2.5 3 行目と §2.2 の Cookie の属性"""
        self.s.restart_tool()
        r = self.enter()
        self.assertEqual((r.status, r.body.strip()), (200, b"ok"))
        cookies = r.headers.get_all("Set-Cookie")
        self.assertEqual(cookies, [f"cost_tool_pass={TOKEN}; Path=/cost/; Max-Age=7776000; Secure; HttpOnly; SameSite=Lax"])
        self.assertNotIn("Domain", cookies[0])

    def test_wrong_and_empty_word(self):
        """§2.5 4 行目"""
        self.s.restart_tool()
        for word in (OTHER_HASH, "", None, "1", "enter-ok/1"):
            r = self.enter(word)
            self.assertEqual((r.status, r.header("Set-Cookie")), (401, None), repr(word))

    def test_cookie_opens_every_file(self):
        """§2.1 の 3・4"""
        for f in self.all_tool_files():
            self.assertEqual(self.get("/cost/" + f, token=TOKEN).status, 200, f)
        self.assertIn(b"TOOL-INDEX", self.get("/cost/", token=TOKEN).body)
        self.assertEqual(self.get("/cost/js/", token=TOKEN).status, 404)
        self.assertEqual(self.get("/cost/nothing", token=TOKEN).status, 404)

    def test_tampered_cookie(self):
        """§2.1: 通行用の値が 1 文字でも違えば通さない"""
        for bad in (TOKEN[:-1] + "0", TOKEN[:-1], TOKEN + "0", " ", '"' + TOKEN + 'x"'):
            self.assertEqual(self.get("/cost/data/cards.json", token=bad).status, 403, repr(bad))
        r = self.get("/cost/data/cards.json", headers={"Cookie": f"other_pass={TOKEN}"})
        self.assertEqual(r.status, 403)

    # --- §2.4・§2.5 回数の制限 ---
    def test_limit_per_client(self):
        """§2.5 5 行目: 6 回まで受け付け、X-Real-IP を偽っても変わらない。制限中は正しい合言葉でも Cookie を出さない"""
        self.s.restart_tool()
        got = [self.enter(OTHER_HASH, headers={"X-Real-IP": f"10.1.1.{i}"}).status for i in range(8)]
        self.assertEqual(got, [401] * 6 + [429] * 2)
        for method in ("GET", "HEAD", "POST"):
            r = self.enter(WORD_HASH, method=method)
            self.assertEqual((r.status, r.header("Set-Cookie")), (429, None), method)
        self.assertEqual(self.get("/cost/data/cards.json", token=TOKEN).status, 200, "Cookie を持つ人は影響なし")

    def test_limit_overall(self):
        """§2.5 6 行目: 接続元を毎回変えても 21 回まで"""
        self.s.restart_tool()
        args = []
        for i in range(24):
            args += ["-o", "/dev/null", "-w", "%{http_code}\\n", "-H", f"X-Real-IP: 10.2.0.{i}",
                     "-H", f"X-Word: {OTHER_HASH}", "http://cost-tool:8080/enter", "--next", "-sS"]
        out = self.s.dugout("exec", "-T", "frontend", "curl", "-sS", *args[:-2]).stdout.split()
        self.assertEqual(out, ["401"] * 21 + ["429"] * 3)

    # --- §2.3・§2.5 変更と壊れた設定 ---
    def test_new_token_invalidates_old_cookie(self):
        """§2.5 7 行目"""
        try:
            self.write_word(OTHER_HASH, TOKEN2)
            self.s.tool("exec", "-T", "cost-tool", "nginx", "-c", "/etc/nginx/cost/nginx.conf", "-s", "reload")
            self.wait_for_reload(TOKEN, TOKEN2)
        finally:
            self.write_word(WORD_HASH, TOKEN)
            self.s.restart_tool()

    def test_broken_config_keeps_previous(self):
        """§2.5 8 行目"""
        conf = self.s.tool_dir / "secret/word.conf"
        try:
            conf.write_text("map $http_x_word $word_ok {\n")
            p = self.s.tool("exec", "-T", "cost-tool", "nginx", "-c", "/etc/nginx/cost/nginx.conf", "-s", "reload",
                            check=False)
            self.assertNotEqual(p.returncode, 0)
            self.assertEqual(self.get("/cost/data/cards.json", token=TOKEN).status, 200)
        finally:
            self.write_word(WORD_HASH, TOKEN)

    def test_unset_word_lets_nobody_in(self):
        """§8.3: word.conf が無くても起動し、誰も入れない"""
        conf = self.s.tool_dir / "secret/word.conf"
        try:
            conf.unlink()
            self.s.restart_tool()
            self.assertIn("コスト検索・チーム編成", self.get("/cost/").body.decode())
            for token in (None, "", "0", "1", TOKEN):
                self.assertEqual(self.get("/cost/data/cards.json", token=token).status, 403, repr(token))
            for word in (None, "", "0", "1", WORD_HASH):
                r = self.enter(word)
                self.assertEqual((r.status, r.header("Set-Cookie")), (401, None), repr(word))
        finally:
            self.write_word(WORD_HASH, TOKEN)
            self.s.restart_tool()

    # --- §5・§6 ヘッダー ---
    def test_security_headers(self):
        """§5: CSP・noindex・no-referrer は、拒否の応答にも付く"""
        csp = ("default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self'; connect-src 'self'; "
               "form-action 'none'; base-uri 'none'; frame-ancestors 'none'")
        cases = [("/cost/", None), ("/cost/", TOKEN), ("/cost/index.html", TOKEN), ("/cost/gate.js", None),
                 ("/cost/gate.css", None), ("/cost/data/cards.json", None), ("/cost/data/cards.json", TOKEN),
                 ("/cost/img/x.webp", None), ("/cost/img/x.webp", TOKEN), ("/cost/nothing", TOKEN), ("/cost/enter", None)]
        self.s.restart_tool()
        for path, token in cases:
            r = self.get(path, token=token)
            self.assertEqual(r.header("Content-Security-Policy"), csp, path)
            self.assertEqual(r.header("X-Robots-Tag"), "noindex", path)
            self.assertEqual(r.header("Referrer-Policy"), "no-referrer", path)
            self.assertEqual(r.header("X-Content-Type-Options"), "nosniff", path)

    def test_cache_headers(self):
        """§6: 画像は長く保存、index.html は保存させない、ほかは毎回確かめさせる"""
        img = sorted((self.s.tool_dir / "data/img").iterdir())[0].name
        r = self.get("/cost/img/" + img, token=TOKEN)
        self.assertEqual(r.header("Cache-Control"), "private, max-age=31536000, immutable")
        self.assertEqual(r.header("Content-Type"), "image/webp")
        for path in ("/cost/", "/cost/index.html"):
            self.assertEqual(self.get(path, token=TOKEN).headers.get_all("Cache-Control"), ["no-store"], path)
        self.assertEqual(self.get("/cost/").header("Cache-Control"), "no-store")
        for path in ("/cost/app.css", "/cost/js/main.js", "/cost/data/cards.json", "/cost/data/meta.json"):
            r = self.get(path, token=TOKEN)
            self.assertEqual(r.headers.get_all("Cache-Control"), ["no-cache"], path)
        self.assertNotIn("immutable", self.get("/cost/img/" + img).header("Cache-Control") or "")

    def test_switching_links_changes_data(self):
        """§6: current の付け替えだけで新しいデータが返る"""
        d = self.s.tool_dir / "data"
        (d / "releases/d2").mkdir(exist_ok=True)
        (d / "releases/d2/meta.json").write_text('{"new":true}')
        try:
            (d / "next").symlink_to("releases/d2")
            os.replace(d / "next", d / "current")
            self.assertEqual(self.get("/cost/data/meta.json", token=TOKEN).body, b'{"new":true}')
        finally:
            (d / "next").symlink_to("releases/d1")
            os.replace(d / "next", d / "current")

    # --- §1.1 コンテナ ---
    def test_nginx_config_passes_check(self):
        """nginx -t（cost-tool と Dugout の frontend）"""
        self.s.tool("exec", "-T", "cost-tool", "nginx", "-t", "-c", "/etc/nginx/cost/nginx.conf")
        self.s.dugout("exec", "-T", "frontend", "nginx", "-t")

    def test_tool_cannot_reach_rails_or_db(self):
        """§1.1 の 2・§8.3 の 3"""
        for target in ("http://rails:80/", "http://db:80/", "http://1.1.1.1/"):
            p = self.s.tool("exec", "-T", "cost-tool", "wget", "-T", "3", "-qO-", target, check=False)
            self.assertNotEqual(p.returncode, 0, target)
        for name in ("rails", "db"):
            ip = self.s.dugout("exec", "-T", "frontend", "getent", "hosts", name).stdout.split()[0]
            p = self.s.tool("exec", "-T", "cost-tool", "wget", "-T", "3", "-qO-", f"http://{ip}/", check=False)
            self.assertNotEqual(p.returncode, 0, f"{name} の IP")
        self.s.tool("exec", "-T", "cost-tool", "wget", "-qO", "/dev/null", "http://127.0.0.1:8080/gate.css")

    def test_container_is_locked_down(self):
        """§1.1 の 3・5"""
        cid = self.s.tool("ps", "-q", "cost-tool").stdout.strip()
        info = json.loads(h.run(["docker", "inspect", cid]).stdout)[0]
        self.assertTrue(info["HostConfig"]["ReadonlyRootfs"])
        self.assertEqual(info["HostConfig"]["Memory"], 64 * 1024 * 1024)
        self.assertEqual([m["Destination"] for m in info["Mounts"] if m.get("RW") and m["Type"] != "tmpfs"], [])
        self.assertEqual(info["NetworkSettings"]["Ports"].get("8080/tcp"), None)
        self.assertEqual(list(info["NetworkSettings"]["Networks"]), [h.EDGE])

    # --- §5・§8.3 の 7 ログ ---
    def test_logs_keep_no_client_cookie_or_image(self):
        self.s.restart_tool()
        before = self.s.logs()
        img = sorted((self.s.tool_dir / "data/img").iterdir())[0].name
        sent = 0
        for word in (WORD_HASH, OTHER_HASH):
            self.enter(word)
            sent += 1
        for _ in range(8):
            self.enter(OTHER_HASH)
            sent += 1
        for token in (None, TOKEN):
            self.get("/cost/img/" + img, token=token)
            self.get("/cost/img/missing-" + img, token=token)
            self.get("/cost/data/cards.json", token=token)
            self.get("/cost/img/" + img, token=token, method="POST")
            self.http("/cost/img/" + img)
        self.get("/cost")
        after = self.s.logs()
        new = {k: after[k][len(before[k]):] for k in after}
        self.assertEqual(new["dugout"], [], "Dugout 側のログに /cost/ の行が出た")
        enter_lines = [line for line in new["tool"] if re.fullmatch(r"\d{4}-\d\d-\d\dT[\d:+]+ \d{3}", line)]
        self.assertEqual(new["tool"], enter_lines, "合言葉の試行のほかの行が出た")
        self.assertEqual(len(enter_lines), sent)
        self.assertEqual({line.split()[1] for line in enter_lines}, {"200", "401", "429"})
        everything = "\n".join(after["tool"] + new["dugout"])
        for secret in (WORD_HASH, OTHER_HASH, TOKEN, TOKEN2, img):
            self.assertNotIn(secret, everything)

    # --- §8.3 の 3 ツールが無い時 ---
    def test_tool_stopped_or_absent(self):
        img = sorted((self.s.tool_dir / "data/img").iterdir())[0].name
        try:
            for how in (("stop",), ("down",)):
                self.s.tool(*how)
                self.s.dugout("restart", "frontend")
                self.s.dugout("up", "-d", "--wait")
                self.s.read_ports()
                before = self.s.logs()["dugout"]
                self.assertEqual(self.get("/cost/img/" + img, token=TOKEN).status, 502)
                self.assertEqual(self.s.logs()["dugout"][len(before):], [], "502 の記録が出た")
                r = self.get("/", host="dugout.thbig.fun")
                self.assertIn(b"<title>dugout</title>", r.body)
                self.assertEqual(json.loads(self.get("/up", host="dugout.thbig.fun").body)["path"], "/up")
                self.assertEqual(self.get("/").status, 302)
        finally:
            self.s.up_tool()


if __name__ == "__main__":
    unittest.main()
