# Architectural & Operating Systems Decisions

## 1. Least-Privilege Non-Root Containers (`UID 1001`) & Read-Only Root Filesystems
- **Decision:** Every container (`collector`, `guard`, `brain`, `web`) runs as unprivileged user `1001:1001` with `read_only: true`, `tmpfs: [/tmp]`, `cap_drop: [ALL]`, and `no-new-privileges:true`.
- **Why:** Prevents privilege escalation and ensures a compromised process cannot alter container binaries or system files. `web` mounts `./data:/data:ro` read-only because it only displays data and never writes evidence.

## 2. Host PID & Network Namespace Inspection Without `--privileged`
- **Decision:** `guard` uses `network_mode: host` and `pid: host` (and `collector` uses `pid: host`) while still running as `UID 1001`.
- **Why:** Lets unprivileged scripts read real host listening sockets (`ss -tuln`), `/proc/stat`, and `/proc/<pid>/stat` directly without granting full root or `CAP_SYS_ADMIN` privileges.

## 3. Zero-Dependency Standard Tools (`Bash + awk` & Python `http.server`)
- **Decision:** Built `collector`, `guard`, and `brain` in pure `Bash + awk` and `web` using Python 3's standard library (`ThreadingHTTPServer`) + Vanilla JS.
- **Why:** Keeps container images minimal, eliminates third-party dependency bloat, and makes every metric calculation and parser auditable line-by-line.

## 4. Moving Average + Least-Squares Linear Regression with $R^2 \ge 0.60$ (`brain`)
- **Decision:** `brain.sh` smooths noise with a 6-sample moving average and fits a least-squares trend line over the last 120 samples (~10 minutes) to project 30 minutes ahead, triggering `Worried` only when $R^2 \ge 0.60$.
- **Why:** Catches steady resource leaks (like disk fill or sustained CPU load) before limits are breached while filtering out brief, harmless CPU spikes.
