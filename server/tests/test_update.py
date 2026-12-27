"""Exercise the deployment guard and sequencing without a real Docker daemon."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]

MOCK = """#!/usr/bin/env python3
import os, sys
from pathlib import Path
a=sys.argv[1:]
with open(os.environ['MOCK_LOG'],'a') as f: f.write(' '.join(a)+'\\n')
if a[:2] == ['volume','inspect']:
    sys.exit(1 if os.environ.get('MISSING_VOLUME') else 0)
if a[0]=='inspect':
    if '/mosquitto/config' in a[2]: print(str(Path.cwd()/'mosquitto/config'))
    elif '/mosquitto/data' in a[2]: print('pedal-telemetry_mqtt-data')
    else: print('pedal-telemetry_pedal-data')
    sys.exit(0)
assert a[:2]==['compose','--project-name'] and a[2]=='pedal-telemetry', a
args=a[7:]
if args[:2]==['ps','-q']: print(args[2]+'-id')
elif args[0]=='cp': Path(args[2]).write_bytes(b'simulated SQLite snapshot')
elif args[:4]==['exec','-T','backend','python'] and '-' in args: sys.stdin.read()
sys.exit(0)
"""


@unittest.skipUnless(shutil.which("flock"), "Linux flock required")
class UpdateTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        base = Path(self.temp.name)
        self.root = base / "checkout"
        self.root.mkdir()
        shutil.copy2(ROOT / "update", self.root)
        (self.root / "update").chmod(0o755)
        self.server = self.root / "server"
        self.old = base / "old"
        for directory in (self.server, self.old):
            (directory / "mosquitto/config").mkdir(parents=True)
            for path in ("compose.yaml", "mosquitto/config/acl", "mosquitto/config/mosquitto.conf"):
                (directory / path).write_text("identical\n")
        (self.old / ".env").write_text("WEB_PORT=30926\n")
        (self.old / "mosquitto/config/passwords").write_text("dummy hash\n")
        self.bin = base / "bin"
        self.bin.mkdir()
        docker = self.bin / "docker"
        docker.write_text(MOCK)
        docker.chmod(0o755)
        self.log = base / "docker.log"
        self.env = dict(os.environ, PATH=str(self.bin)+os.pathsep+os.environ["PATH"],
                        MOCK_LOG=str(self.log))

    def run_update(self, *args, **env):
        return subprocess.run([str(self.root / "update"), *map(str,args)],
                              env=dict(self.env, **env), text=True, capture_output=True)

    def test_migrate_and_update_in_place(self):
        result = self.run_update("--migrate", self.old)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((self.server / ".env").read_text(), (self.old / ".env").read_text())
        self.assertEqual((self.server / ".env").stat().st_mode & 0o777, 0o600)
        self.assertTrue(list((self.server / "upgrade-backups").glob("*.sqlite3")))
        log = self.log.read_text()
        self.assertLess(log.index("build backend"), log.index("up -d"))
        self.assertNotIn(" down", log)
        self.assertEqual(self.run_update().returncode, 0)

    def test_mismatched_credentials_refused(self):
        (self.server / ".env").write_text("different")
        result = self.run_update("--migrate", self.old)
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual((self.server / ".env").read_text(), "different")
        self.assertFalse(self.log.exists())

    def test_custom_acl_refused(self):
        (self.old / "mosquitto/config/acl").write_text("custom")
        self.assertNotEqual(self.run_update("--migrate", self.old).returncode, 0)
        self.assertFalse(self.log.exists())

    def test_missing_volume_refused(self):
        result = self.run_update("--migrate", self.old, MISSING_VOLUME="1")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("refusing to create an empty database", result.stderr)
        self.assertNotIn("up -d", self.log.read_text())


if __name__ == "__main__":
    unittest.main()
