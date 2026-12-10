# SysPet — \[Your Creature's Name\]

> **Course:** Operating Systems (Project 12th — SysPet)\
> **Institution:** Arab Academy for Science, Technology & Maritime Transport (CCIT)\
> **Creature Type & Concept:** \[e.g., A digital desert fennec fox that reacts to system health\]

---

## 1. Team & Part Ownership

| Member Name | Student ID | Git Branch | Owned Part / Responsibility | Mood Face(s) Drawn |
| :--- | :--- | :--- | :--- | :--- |
| \[Member 1\] | \[ID\] | `senses` | Collector scripts, metrics logging, collector container | Happy, Tired |
| \[Member 2\] | \[ID\] | `face` | Live web dashboard, CSS styling, `docker-compose.yml` | Hungry, Sleeping |
| \[Member 3\] | \[ID\] | `brain` | Prediction engine (`awk`/JS) & 30-minute trend analysis | Worried |
| \[Member 4\] | \[ID\] | `guard-dog` | Security checks, file hashes, container hardening | Scared |
| \[Member 5\] | \[ID\] | `docs-report` | Hourly HTML/CSS report, `DESIGN.md`, `evidence/` pack | Feverish |

---

## 2. How to Run (Clean Machine)

1. Clone the repository:

   ```bash
   git clone <your-repo-url>
   cd syspet
   ```
2. Start all services with Docker Compose:

   ```bash
   docker compose up --build -d
   ```
3. Open the live pet dashboard at `http://localhost:8080` and the hourly report at `http://localhost:8080/report.html`.

---

## 3. Moods & ASCII Art Gallery

| Mood | ASCII Face | Trigger Condition | Speech Bubble |
| :--- | :--- | :--- | :--- |
| **Happy** | `[Your ASCII]` | All metrics below warning thresholds | "\[e.g., Purring smoothly!\]" |
| **Tired** | `[Your ASCII]` | CPU usage or load average > threshold | "\[e.g., Need a nap, CPU is heavy...\]" |
| **Hungry** | `[Your ASCII]` | Free disk space < threshold | "\[e.g., Feed me more storage!\]" |
| **Feverish** | `[Your ASCII]` | CPU temperature (or VM extra metric) high | "\[e.g., Running too hot!\]" |
| **Scared** | `[Your ASCII]` | Guard dog detects a security event | "\[e.g., Who is knocking on my ports?!\]" |
| **Worried** | `[Your ASCII]` | Brain predicts threshold breach in 30 mins | "\[e.g., Things look stressful ahead...\]" |
| **Sleeping** | `[Your ASCII]` | Low system activity for N minutes | "\[e.g., Zzz...\]" |