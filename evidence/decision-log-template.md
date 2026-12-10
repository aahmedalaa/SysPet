# Component Decision Log (`evidence/decisions.md`)

> Document the design options considered, final choice, and reasoning for each main component in your own words.

---

## 1. The Senses (`collector/`)

* **Options Considered:** \[e.g., Reading `/proc` directly with `awk` vs. parsing `top -bn1` and `free -m`\]
* **Our Choice:** \[Chosen approach\]
* **Why:** \[e.g., Parsing `/proc/loadavg` and `free -m` avoided locale formatting issues and kept container dependencies minimal.\]

## 2. The Face & Skeleton (`web/` & `docker-compose.yml`)

* **Options Considered:** \[e.g., Nginx serving static HTML/JS polling CSV vs. Python Flask backend\]
* **Our Choice:** \[Chosen approach\]
* **Why:** \[e.g., Vanilla HTML/CSS/JS served by lightweight Nginx meets the project requirements with zero extra frameworks.\]

## 3. The Brain (`brain/`)

* **Options Considered:** \[e.g., Simple moving average over last 10 samples vs. linear slope trend in `awk`\]
* **Our Choice:** \[Chosen approach\]
* **Why:** \[e.g., Moving average smoothed out brief 5-second CPU spikes while still catching sustained upward trends.\]

## 4. The Guard Dog (`guard/`)

* **Options Considered:** \[e.g., Checking `ss -tuln` listening ports + `sha256sum` on critical scripts vs. parsing `journalctl`\]
* **Our Choice:** \[Chosen approach\]
* **Why:** \[e.g., Works consistently across both native Ubuntu and WSL/VMs where `systemd` journals may differ.\]