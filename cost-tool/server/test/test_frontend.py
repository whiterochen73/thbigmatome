"""Dugout 側の Dockerfile.prod と docker-compose.prod.yml。"""
import json
import pathlib
import shutil
import tempfile
import unittest

import harness as h


class DockerfileTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.root = pathlib.Path(tempfile.mkdtemp(prefix="cost-build-"))
        cls.stage = h.make_stage(cls.root)
        cls.tag = f"{h.IMAGE}-arg"
        cls.addClassCleanup(shutil.rmtree, cls.root)
        cls.addClassCleanup(h.run, ["docker", "rmi", cls.tag], check=False)

    def conf(self, build_arg=None):
        h.build_frontend(self.tag, self.stage, build_arg)
        return h.run(["docker", "run", "--rm", "--entrypoint", "cat", self.tag, "/etc/nginx/conf.d/default.conf"]).stdout

    def test_arg_unset_empty_and_renamed(self):
        """§1.3・§8.3 の 4: 未指定と空は cost、別の名前は URL と Cookie の Path の両方が変わる"""
        for arg, name in ((None, "cost"), ("", "cost"), ("kensaku-2", "kensaku-2")):
            conf = self.conf(arg)
            self.assertNotIn("__COST_TOOL_PATH__", conf)
            for line in (f"location ^~ /{name}/ {{", f"location = /{name} {{",
                         f"proxy_cookie_path / /{name}/;", f"rewrite ^/{name}/(.*)$ /$1 break;"):
                self.assertIn(line, conf, f"ARG={arg!r}")
            if name != "cost":
                self.assertNotIn("/cost/", conf)

    def test_arg_rejects_unsafe_names(self):
        for bad in ("a/b", "a b", "a;b", "a.b", "-x", "A", "cost/", "#"):
            p = h.build_frontend(self.tag, self.stage, bad, check=False)
            self.assertNotEqual(p.returncode, 0, bad)

    def test_prod_compose(self):
        """§1.1 の 2: 専用の internal のネットワークに、frontend だけを足す"""
        p = h.run(["docker", "compose", "-f", h.REPO / "docker-compose.prod.yml", "config", "--format", "json"],
                  env={"DB_PASSWORD": "x", "VITE_API_BASE_URL": "x"})
        cfg = json.loads(p.stdout)
        self.assertEqual(sorted(cfg["services"]["frontend"]["networks"]), ["cost_tool_edge", "default"])
        for name in ("db", "rails"):
            self.assertEqual(list(cfg["services"][name]["networks"]), ["default"], name)
        net = cfg["networks"]["cost_tool_edge"]
        self.assertEqual((net["name"], net["internal"]), ("cost_tool_edge", True))
        self.assertNotIn("COST_TOOL_PATH", cfg["services"]["frontend"]["build"].get("args", {}))


if __name__ == "__main__":
    unittest.main()
