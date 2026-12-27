"""Fresh (non-retained) device heartbeats; never confuse server health with device health."""
import threading
import time


class DeviceHealth:
    def __init__(self, clock=time.monotonic):
        self.clock = clock
        self.lock = threading.Lock()
        self.latest = {}
        self.broker_connected = False

    def connection(self, connected):
        with self.lock:
            self.broker_connected = connected
            # A broker reconnect needs a fresh heartbeat, not stale cached health.
            self.latest.clear()

    def ingest(self, device, payload, retained=False):
        if retained or not isinstance(payload, dict) or payload.get("v") != 1:
            return False
        state = payload.get("status")
        if state not in ("online", "degraded", "offline"):
            return False
        if state != "offline" and (
            type(payload.get("eeprom_ok")) is not bool
            or type(payload.get("watchdog")) is not bool
            or type(payload.get("uptime_ms")) is not int
            or payload["uptime_ms"] < 0
        ):
            return False
        with self.lock:
            self.latest[device] = (self.clock(), dict(payload), time.time())
        return True

    def snapshot(self, device):
        with self.lock:
            entry = self.latest.get(device)
            connected = self.broker_connected
        age = max(0, self.clock() - entry[0]) if entry else None
        payload = entry[1] if entry else {}
        if not connected:
            state = "broker_disconnected"
        elif not entry:
            state = "awaiting_heartbeat"
        elif payload["status"] == "offline" or age >= 180:
            state = "offline"
        elif age >= 90:
            state = "stale"
        elif payload["status"] != "online" or not payload["eeprom_ok"] or not payload["watchdog"]:
            state = "degraded"
        else:
            state = "online"
        return {"status": state, "age_seconds": round(age, 1) if age is not None else None,
                "received_at": entry[2] if entry else None, "telemetry": payload}
