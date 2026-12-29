"""コンテナの試験の土台。本番の置き方（Dugout の compose と ~/cost-tool/）を一時フォルダーに作る。

環境変数 COST_TEST_SUFFIX で、コンテナ・ネットワーク・image の名前に付ける語を変える。
ホストのポートは 127.0.0.1 の空き番号だけを使う。
"""
import atexit
import http.client
import json
import os
import pathlib
import shutil
import socket
import ssl
import subprocess
import tempfile

TEST = pathlib.Path(__file__).resolve().parent
SERVER = TEST.parent
REPO = SERVER.parent.parent
FRONT = REPO / "thbigmatome-front"
FIX = TEST / "fixtures"
SUFFIX = os.environ.get("COST_TEST_SUFFIX", "costtest")
DUGOUT = f"dugout-{SUFFIX}"
TOOL = f"cost-tool-{SUFFIX}"
EDGE = f"cost_tool_edge_{SUFFIX}"
IMAGE = f"cost-test-frontend-{SUFFIX}"
RUBY = "ruby:3.4-alpine"


def run(args, check=True, env=None, input=None, cwd=None, timeout=300):
    p = subprocess.run([str(a) for a in args], capture_output=True, text=True, input=input, cwd=cwd,
                       env={**os.environ, **(env or {})}, timeout=timeout)
    if check and p.returncode != 0:
        raise AssertionError(f"{args} -> {p.returncode}\n{p.stdout}\n{p.stderr}")
    return p


def build_frontend(tag, stage, build_arg=None, check=True):
    """本番の Dockerfile.prod の配る段を作る。重い build の段は、ダミーの dist に差し替える。"""
    args = ["docker", "build", "-q", "-t", tag, "-f", FRONT / "Dockerfile.prod",
            "--build-context", f"build={stage}"]
    if build_arg is not None:
        args += ["--build-arg", f"COST_TOOL_PATH={build_arg}"]
    return run(args + [FRONT], check=check, timeout=600)


def make_stage(root):
    dist = root / "stage/app/dist"
    (dist / "assets").mkdir(parents=True)
    (dist / "index.html").write_text("<!doctype html><title>dugout</title>")
    (dist / "assets/index-abc.js").write_text("console.log('dugout')")
    return root / "stage"


def make_certs(root):
    live = root / "letsencrypt/live/dugout.thbig.fun"
    live.mkdir(parents=True)
    run(["openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "2", "-subj", "/CN=thbig.fun",
         "-keyout", live / "privkey.pem", "-out", live / "fullchain.pem"])
    return root / "letsencrypt"


class Response:
    def __init__(self, raw):
        self.status = raw.status
        self.headers = raw.headers
        self.body = raw.read()

    def header(self, name):
        return self.headers.get(name)


def request(port, path, host="thbig.fun", method="GET", headers=None, tls=True, body=None):
    """パスを整えずにそのまま送る。"""
    if tls:
        ctx = ssl._create_unverified_context()

        class Conn(http.client.HTTPSConnection):
            def connect(self):
                sock = socket.create_connection((self.host, self.port), 10)
                self.sock = ctx.wrap_socket(sock, server_hostname=host)

        conn = Conn("127.0.0.1", port, timeout=10)
    else:
        conn = http.client.HTTPConnection("127.0.0.1", port, timeout=10)
    try:
        conn.putrequest(method, path, skip_host=True, skip_accept_encoding=True)
        conn.putheader("Host", host)
        for k, v in (headers or {}).items():
            conn.putheader(k, v)
        if body is not None:
            conn.putheader("Content-Length", str(len(body)))
        conn.endheaders(body)
        return Response(conn.getresponse())
    finally:
        conn.close()


class Stack:
    def __init__(self):
        self.root = pathlib.Path(tempfile.mkdtemp(prefix="cost-test-"))
        os.chmod(self.root, 0o755)
        self.tool_dir = self.root / "cost-tool"
        self.ctl = self.root / "stubctl"
        self.env = {"COST_TOOL_EDGE": EDGE, "DB_PASSWORD": "test-only", "RAILS_MASTER_KEY": "test-only",
                    "CORS_ALLOWED_ORIGIN": "https://dugout.thbig.fun", "INITIAL_PASSWORD": "test-only",
                    "APP_HOST": "dugout.thbig.fun", "VITE_API_BASE_URL": "/api/v1"}
        self.certs = make_certs(self.root)
        self.stage = make_stage(self.root)
        override = self.root / "override.yml"
        override.write_text(f"""
services:
  db:
    image: nginx:alpine
    volumes: !reset []
    healthcheck:
      test: ["CMD", "true"]
      interval: 1s
  rails:
    build: !reset null
    image: {RUBY}
    command: ["ruby", "/stub/rails_server.rb"]
    environment:
      PATH: /stub:/usr/local/bundle/bin:/usr/local/bin:/usr/bin:/bin
    volumes:
      - {TEST}/stub:/stub:ro
      - {self.ctl}:/stubctl:ro
  frontend:
    build: !reset null
    image: {IMAGE}
    ports: !override
      - "127.0.0.1::80"
      - "127.0.0.1::443"
    volumes: !override
      - {self.certs}:/etc/letsencrypt:ro
networks:
  cost_tool_edge:
    name: {EDGE}
""")
        self.dugout_dc = ["docker", "compose", "-p", DUGOUT, "-f", str(REPO / "docker-compose.prod.yml"),
                          "-f", str(override)]
        tool_override = self.root / "tool-override.yml"
        tool_override.write_text("""
services:
  cost-tool:
    healthcheck:
      interval: 1s
      start_period: 1s
""")
        self.tool_override = tool_override
        self.tool_dc = ["docker", "compose", "-p", TOOL, "-f", str(self.tool_dir / "compose.yml"),
                        "-f", str(tool_override)]
        self.ports = {}

    # --- Dugout 側 ---
    def dugout(self, *args, **kw):
        return run(self.dugout_dc + list(args), env=self.env, **kw)

    def tool(self, *args, **kw):
        return run(self.tool_dc + list(args), env=self.env, **kw)

    def up_dugout(self):
        self.ctl.mkdir(exist_ok=True)
        (self.ctl / "src/costs").mkdir(parents=True, exist_ok=True)
        shutil.copy(FIX / "cards.json", self.ctl / "src/cards.json")
        shutil.copy(FIX / "costs/pennant.json", self.ctl / "src/costs/pennant.json")
        build_frontend(IMAGE, self.stage)
        self.dugout("up", "-d", "--wait")
        self.read_ports()

    def read_ports(self):
        for p in (80, 443):
            out = self.dugout("port", "frontend", str(p)).stdout.strip()
            self.ports[p] = int(out.rsplit(":", 1)[1])

    # --- ツール側 ---
    def install_tool(self):
        """サーバーの ~/cost-tool/ の形を作り、試験用の画面とデータを置く。"""
        d = self.tool_dir
        for name in ("nginx", "gate"):
            shutil.copytree(SERVER / name, d / name)
        shutil.copy(SERVER / "compose.yml", d / "compose.yml")
        for sub in ("secret", "app/releases/t1/js", "app/releases/t1/competitions",
                    "data/releases/d1/costs", "data/img"):
            (d / sub).mkdir(parents=True, exist_ok=True)
        os.chmod(d / "secret", 0o700)
        app = d / "app/releases/t1"
        (app / "index.html").write_text("<!doctype html><title>cost tool</title>TOOL-INDEX")
        (app / "app.css").write_text("body{}/*TOOL-CSS*/")
        (app / "js/main.js").write_text("// TOOL-JS")
        (app / "version.json").write_text('{"version":"1.0.0","dataFormat":1}')
        shutil.copy(FIX / "competition.json", app / "competitions/pennant.json")
        data = d / "data/releases/d1"
        shutil.copy(FIX / "cards.json", data / "cards.json")
        shutil.copy(FIX / "costs/pennant.json", data / "costs/pennant.json")
        (data / "meta.json").write_text('{"format":1,"note":"TOOL-META"}')
        cards = json.loads((FIX / "cards.json").read_text())
        for e in cards["entries"]:
            for c in e["cards"]:
                (d / "data/img" / c["image"]).write_text("TOOL-IMG " + c["image"])
        (d / "app/current").symlink_to("releases/t1")
        (d / "data/current").symlink_to("releases/d1")

    def up_tool(self):
        self.tool("up", "-d", "--wait")

    def restart_tool(self):
        """回数の制限の記憶を消す（reload では消えない）。"""
        self.tool("restart", "cost-tool")
        self.tool("up", "-d", "--wait")

    def down(self):
        if (self.tool_dir / "compose.yml").exists():
            run(self.tool_dc + ["down", "-v", "--remove-orphans"], env=self.env, check=False)
        run(self.dugout_dc + ["down", "-v", "--remove-orphans"], env=self.env, check=False)
        run(["docker", "rmi", IMAGE], check=False)
        shutil.rmtree(self.root, ignore_errors=True)

    def logs(self):
        out = {}
        for name, dc in (("dugout", self.dugout_dc), ("tool", self.tool_dc)):
            p = run(dc + ["logs", "--no-color", "--no-log-prefix"], env=self.env, check=False)
            out[name] = (p.stdout + p.stderr).splitlines()
        return out


_stacks = []


def new_stack():
    s = Stack()
    _stacks.append(s)
    atexit.register(s.down)
    return s
