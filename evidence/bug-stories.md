# Debugging & Integration Bug Stories

## 1. Windows CRLF (`\r\n`) Line Endings Breaking Container Entrypoints
- **Symptom:** Containers exited immediately on startup with `exec /app/guard.sh: no such file or directory` after scripts were edited on Windows.
- **Root Cause:** Windows saved `.sh` files with CRLF line endings, causing Linux's kernel shebang loader to look for `/bin/bash\r`.
- **Fix:** Added `RUN sed -i 's/\r$//' /app/*.sh` inside every `Dockerfile` and normalized line endings before building.

## 2. Permission Denied on Shared `./data` Volume for `UID 1001`
- **Symptom:** Hardened containers running as `1001:1001` could not create `history.csv`, `guard_events.csv`, or `alerts.log` on a host-owned `./data` bind mount.
- **Root Cause:** Non-root container users lack write permission on directories owned by `root` or the Windows host UID unless explicitly granted.
- **Fix:** Standardized `chown -R 1001:1001 data` before `docker compose up` and added non-fatal error guards in all scripts so temporary write issues never crash the monitoring loop.

## 3. Missing Hardware Thermal Zones in WSL2 / Virtual Machines
- **Symptom:** `/sys/class/thermal/thermal_zone*/temp` is absent inside WSL2 and virtualized environments, risking division-by-zero or false `Feverish` triggers.
- **Root Cause:** Virtualized kernels do not expose physical CPU temperature sensors.
- **Fix:** `collector.sh` outputs `0` when no readable sensor exists, `brain.sh` skips temperature regression when all samples are `0`, and `app.js` displays `n/a` cleanly.

## 4. Hidden `.txt` File Extension on `Dockerfile` & Orphan Compose Networks
- **Symptom:** `docker compose up --build` failed with `unable to prepare context` when Windows Explorer saved `Dockerfile` as `Dockerfile.txt`, and switching branches left orphan containers holding `syspet_default`.
- **Fix:** Enabled file extensions in Explorer, renamed `Dockerfile.txt` to `Dockerfile`, and standardized `docker compose down --remove-orphans` between branch switches.
