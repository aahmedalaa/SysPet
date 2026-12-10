# SysPet Design Document (`DESIGN.md`)

> Complete and commit this file in **Stage 1** after registering your creature with your TA.

---

## A. Log Format (`history.csv`)

* **File Format:** CSV with header (or Pipe-separated / JSON Lines)
* **Sampling Interval:** Every `5` seconds
* **Field Order & Separator:**

  ```text
  timestamp,cpu_pct,mem_pct,disk_free_gb,load_1m,temp_c,extra_metric,security_flag
  ```
* **Example Log Line:**

  ```text
  1712345678,14.2,48.5,32.1,0.45,52.0,0,0
  ```

---

## B. Thresholds (Derived from Stress Diary)

| Metric | Idle Baseline | Stress Peak | Chosen Threshold | Resulting Mood | Justification |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **CPU Usage (%)** | \[e.g., 6%\] | \[e.g., 98%\] | `> 70%` | Tired | Avoids false alarms during normal browsing. |
| **Free Disk Space** | \[e.g., 25 GB\] | \[e.g., 1.8 GB\] | `< 5 GB` | Hungry | Gives early warning before disk fills up. |
| **Temp / Extra Metric** | \[e.g., 45°C\] | \[e.g., 82°C\] | `> 75°C` | Feverish | Safe upper bound for our laptops/VMs. |
| **Inactivity Window** | `< 5%` CPU | — | `5 mins` | Sleeping | Triggers when user steps away. |

---

## C. Pet Personality

* **Creature Name:** \[Name\]
* **Species / Theme:** \[Unique creature registered with TA\]
* **Voice & Tone:** \[e.g., Dramatic, polite, or sarcastic\]
* **Signature Habit:** \[e.g., "Twitches its ears whenever network packets spike" or "Takes a nap after midnight"\]

---

## D. Extra Metric (VM-Friendly Metric)

* **Chosen Metric:** \[e.g., Zombie processes count / Open file descriptors / Active SSH or user sessions\]
* **Command Used:** `[e.g., ps aux | awk '$8=="Z"' | wc -l]`
* **Mapped Mood & Rule:** \[Explain how this metric triggers or modifies a mood, especially when running inside a VM without hardware temperature sensors.\]

---

## E. Hourly Report Style (`report.html`)

* **Layout:** Clean single-page summary styled with custom CSS (`style.css`), featuring a top KPI summary bar, mood distribution breakdown, and an hourly metrics table/chart.
* **Visual Component:** \[e.g., CSS bar chart comparing average vs. peak CPU/Memory over the last 60 minutes + table of the last 10 alerts.\]