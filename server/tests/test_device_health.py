import sys
import unittest
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "backend"))
from app.device_health import DeviceHealth


class DeviceHealthTest(unittest.TestCase):
    def setUp(self):
        self.now = 0
        self.health = DeviceHealth(lambda: self.now)
        self.health.connection(True)
        self.valid = {"v": 1, "status": "online", "eeprom_ok": True,
                      "watchdog": True, "uptime_ms": 32 * 86400000}

    def state(self):
        return self.health.snapshot("bike-001")["status"]

    def test_expiry(self):
        self.assertEqual(self.state(), "awaiting_heartbeat")
        self.assertTrue(self.health.ingest("bike-001", self.valid))
        self.assertEqual(self.state(), "online")
        self.now = 90
        self.assertEqual(self.state(), "stale")
        self.now = 180
        self.assertEqual(self.state(), "offline")

    def test_fault_and_recovery(self):
        self.health.ingest("bike-001", dict(self.valid, eeprom_ok=False))
        self.assertEqual(self.state(), "degraded")
        self.health.ingest("bike-001", self.valid)
        self.assertEqual(self.state(), "online")
        self.health.ingest("bike-001", {"v": 1, "status": "offline"})
        self.assertEqual(self.state(), "offline")

    def test_reconnect_and_retained(self):
        self.assertFalse(self.health.ingest("bike-001", self.valid, retained=True))
        self.health.ingest("bike-001", self.valid)
        self.health.connection(False)
        self.assertEqual(self.state(), "broker_disconnected")
        self.health.connection(True)
        self.assertEqual(self.state(), "awaiting_heartbeat")

    def test_malformed(self):
        self.assertFalse(self.health.ingest("bike-001", {"v": 1, "status": "online"}))
        self.assertEqual(self.state(), "awaiting_heartbeat")


if __name__ == "__main__":
    unittest.main()
