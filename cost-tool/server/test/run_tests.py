"""全部の試験を走らせて件数を出す。skip が 1 件でもあれば失敗にする。"""
import pathlib
import sys
import unittest

here = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(here))
pattern = sys.argv[1] if len(sys.argv) > 1 else "test_*.py"
suite = unittest.defaultTestLoader.discover(str(here), pattern=pattern, top_level_dir=str(here))
r = unittest.TextTestRunner(verbosity=2).run(suite)
print(f"RESULT run={r.testsRun} fail={len(r.failures)} error={len(r.errors)} skip={len(r.skipped)}")
sys.exit(0 if r.testsRun and r.wasSuccessful() and not r.skipped else 1)
