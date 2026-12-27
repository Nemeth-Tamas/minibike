# PEDAL — single-checkout deployment

Keep one permanent clone on delta2 and one on Windows. The default branch is
`master`. No release ZIPs, staged copies, or worktrees are needed for routine updates.

## Existing server: one-time migration

Keep the live deployment until the migration is verified. From the existing
`~/pedal/minibike-source` Git checkout, fetch and fast-forward to the release, then:

```bash
./update --migrate "$HOME/pedal/pedal-telemetry"
```

This imports only the current ignored local `server/.env` and
`server/mosquitto/config/passwords`, refuses unexpected Compose/broker settings,
builds the image, snapshots the existing live database, and recreates the
two services in the existing **pedal-telemetry** Compose project. The Docker
volumes remain unchanged; the Mosquitto mount now points to the Git checkout.
No database reset, credential rotation, or volume removal.

Check the dashboard, current lifetime total, live revolutions, and /device-health.
Only then archive or delete the old deployment and staging ZIPs/directories.
Do not use `docker compose down -v`, `docker volume rm`, or volume pruning.
Keep the ignored database backups in `server/upgrade-backups`.

## Routine server upgrade

```bash
cd ~/pedal/minibike-source
git pull --ff-only origin master
./update
```

No new directories or copies of the project. Database snapshots are retained
in one ignored backup directory. If the script stops, inspect its error rather
than starting an empty deployment.

For brand-new installs only, use `cd server && bash scripts/init.sh` then
`docker compose up -d --build` before using the update command.

## Routine Windows firmware upgrade

Use the Git clone already created for the reliability update. Keep
`firmware/include/secrets.h` (ignored) in place. From the root of that clone:

```powershell
git pull --ff-only origin master
cd firmware
.\update.ps1
```

First run requests the device IP address (or default mDNS hostname), remembered
in ignored `ota-host.local` only after successful upload. Later runs automatically
use that host and the already configured OTA password; the helper builds and asks
for upload confirmation. To change the address, use
`.\update.ps1 -DeviceAddress 192.168.x.y`. To rotate OTA credentials, edit
`secrets.h` and use `.\update.ps1 -PromptPassword` to authenticate using the
previous password currently on the ESP. Never put secrets into Git or chat.
