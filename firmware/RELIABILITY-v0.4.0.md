# PEDAL firmware v0.4.0: reliability release candidate

No EEPROM record or event MQTT format migration. Journal recovery retains the existing
64-bit lifetime sequence. The new health topic is separate from events and ACKs.
Do not pedal during deployment. A physical power failure cannot be repaired by firmware.

## Rollout
1. On delta2, from the Git source checkout run `bash server/scripts/upgrade_reliability.sh`.
   This checks for local customizations, backs up live backend/ACL and SQLite, then updates
   backend and Mosquitto ACL while preserving .env, passwords and Docker volumes. Manual equivalent:
   `docker compose up -d --build backend; docker compose restart mqtt`.
   Confirm existing dashboard and /health work. Do not run simulator or reset data.
2. On the Windows firmware checkout, preserve include/secrets.h and build
   `pio run -e pedal_c6`. Check the image fits the OTA partition in the build output.
3. Identify the existing ESP32's IP from the router DHCP leases; the previous firmware
   advertises pedal-bike-001.local if ArduinoOTA was enabled with a password of >=12 chars.
   Test reachability from the same LAN; UDP 3232 and the upload callback TCP port must
   be permitted. No public WAN exposure. USB recovery may still be necessary.
4. Preferred: run `.\Upload-OTA.ps1` from the PlatformIO terminal; supply the current IP
   and unchanged OTA password, then confirm only after the build passes. Manual option:
   Create an untracked copy of platformio.ini named platformio.ota.ini, append:
   ```ini
   [env:pedal_c6_ota]
   extends = env:pedal_c6
   upload_protocol = espota
   upload_port = ${sysenv.PEDAL_OTA_HOST}
   upload_flags =
       --auth=${sysenv.PEDAL_OTA_PASSWORD}
   ```
   Set PEDAL_OTA_HOST to the DHCP IP and PEDAL_OTA_PASSWORD to the exact existing
   OTA_PASSWORD locally (never commit). Run:
   `pio run -c platformio.ota.ini -e pedal_c6_ota` then
   `pio run -c platformio.ota.ini -e pedal_c6_ota -t upload`.
   Password can appear in verbose process output; do not share logs containing it.
   Delete the temporary environment variables and config after upload.
5. On the backend, GET /device-health (200 online, 503 all other states); authenticated
   GET /api/v1/devices/bike-001/health includes diagnostics. Add a Uptime Kuma HTTP(s)
   monitor on /device-health (interval 30s and notifications; expected status 200).
   The separate /health remains a container liveness check.
6. Confirm firmware=0.4.0, EEPROM OK, watchdog true, lifetime unchanged and new revolutions
   increment correctly. Check subsequent heartbeats while idle. Don't ride until verified.

## Failure behavior
- A missing EEPROM no longer blocks Wi-Fi/OTA at boot. Up to 64 pulses may be held in RAM;
  power loss or queue saturation can lose uncommitted pulses. No fabricated durable ACKs.
- I2C recovery is attempted every five seconds while unhealthy; idle probes detect a
  missing EEPROM. Recovery after an ambiguous write retries the existing sequence rather
  than rescanning the RAM journal and potentially counting the same pulse again.
- Persistent EEPROM outages remain degraded instead of reboot-looping and losing RAM.
- The task watchdog is configured for 60s and paused on OTA start (restored on OTA error).
- Nonretained heartbeat at most every 60s, plus state changes; broker last will on disconnect.
  Health uses monotonic receipt time; stale at 90s, offline at 180s. Non-online -> HTTP 503.
- Boot counter and EEPROM fault episode count are in internal NVS, not the external journal.
  Current reset reason is reported with each heartbeat. This is not a full persistent crash log.
- Backend restart waits for a new heartbeat; no database migration. Detailed telemetry is
  in memory and will not persist across backend restarts.
- No forced scheduled restarts. No guarantee of recovery from loss of rail power or loose wiring.

## Tests
Run firmware/tests/run.sh and python server/tests/test_device_health.py.
These host tests do not compile ESP32 code. Compile the actual target before upload; verify
OTA, disconnect/reconnect, EEPROM recovery and watchdog on hardware before merging.
