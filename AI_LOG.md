# AI Usage Log

### 1. The Guard Dog (`guard/`)
- **Asked:** Generated `guard/guard.sh`, `guard/Dockerfile`, and the `guard` Compose service to inspect listening TCP/UDP ports (`ss -tuln`), high-CPU processes (`ps`), watched file hashes (`sha256sum`), and auth logs as `UID 1001`.
- **Modified & Verified:** Set CPU alert threshold to `80%`, mounted `./guard/watched:/watched:ro`, verified port detection with `nc -lk 9999`, and confirmed `[GUARD ALERT]` entries in `/data/alerts.log`.

### 2. The Brain (`brain/`)
- **Asked:** Generated `brain/brain.sh` (`Bash + awk`) to compute a 6-sample moving average and least-squares linear regression over 120 rows of `/data/history.csv` with a 30-minute forecast and $R^2 \ge 0.60$ filter.
- **Modified & Verified:** Added safe handling for `< 10` startup rows and `temp_c = 0` on WSL; verified with rising and flat synthetic datasets that `Worried` triggers only on sustained upward/downward trends.

### 3. The Face (`web/`)
- **Asked:** Generated zero-dependency `web/server.py`, `web/public/` (`index.html`, `style.css`, `app.js`), `web/Dockerfile`, and `web/test/make_samples.py` supporting all 7 moods and a print-ready 1-hour summary report.
- **Modified & Verified:** Verified whitelist path-traversal protection on `/data/<file>`, read-only volume mount `./data:/data:ro`, and live 5-second polling across all 7 mood scenarios at `http://localhost:8080`.

### 4. The Senses (`collector/`)
- **Asked:** Generated `collector/collector.sh` and `collector/Dockerfile` to sample `/proc/stat` deltas, `/proc/meminfo`, `df -Pk /data`, `/proc/loadavg`, thermal zones, zombie processes, and `guard_events.csv` every 5 seconds.
- **Modified & Verified:** Stripped CRLF line endings in `Dockerfile`, verified exact 8-column `history.csv` output (`date +%s` timestamps), and tested full 4-container integration with `brain` and `web`.
