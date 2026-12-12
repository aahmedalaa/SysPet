# Brain – setup, awk walkthrough, and AI_LOG entry

## 1. Things to check before you commit

1. **DESIGN.md is still the template.** The thresholds I used (CPU > 70 %, free disk < 5 GB, temp > 75 °C) are the *example* values in the template. Replace them with your stress-diary numbers in **both** `DESIGN.md` and the `brain` environment block.
2. **Memory has no threshold in DESIGN.md.** I used `MEM_THRESHOLD=85` as a placeholder. Add a memory row to section B, or the TA may ask where 85 came from.
3. **CPU threshold mismatch:** `guard` uses `CPU_THRESHOLD=80`, the template says 70. Pick one number, or be ready to explain why guard and brain differ.
4. **Extra metric:** set `EXTRA_THRESHOLD` once you know yours (e.g. zombies > 5). If it is empty, brain skips it. In a VM with no sensor, `temp_c` is all zeros and is skipped automatically.
5. **I could not see `guard/guard.sh` or `guard/Dockerfile`** (only the PDF, compose file and template were uploaded). I matched the compose conventions (uid 1001, read-only, tmpfs /tmp, cap_drop ALL, no-new-privileges, `DATA_DIR=/data`, `restart: unless-stopped`). The `alerts.log` line format (`<ISO time> [BRAIN] Worried: ...`) is my guess, so change the `printf` in `run_cycle()` if guard writes a different format.
6. **Permissions:** `./data` must be writable by uid 1001 (`sudo chown -R 1001:1001 data` or `chmod 777 data` for a quick test).

## 2. Run it

**Local test (WSL/Linux, no Docker):**
```bash
mkdir -p data && cp test/history_rising.csv data/history.csv
DATA_DIR=./data RUN_ONCE=1 bash brain/brain.sh
cat data/brain_prediction.csv data/alerts.log
cp test/history_stable.csv data/history.csv && DATA_DIR=./data RUN_ONCE=1 bash brain/brain.sh   # -> OK
```
Expected for the rising file: `Worried` – CPU predicted ≈ 96.6 % (limit 70), disk ≈ 1.8 GB (limit 5), temp ≈ 80 °C (limit 75); memory stays OK (74 % < 85).

**Docker:** add the block from `docker-compose.brain-snippet.yml` under `services:`, then `docker compose up --build brain`.

## 3. The awk calculation, line by line

The idea: *draw the best straight line through the recent samples, extend it 30 minutes into the future, and see if it ends beyond the threshold.*

`tail -n "$WINDOW_ROWS" history.csv | awk ...` – take only the last 120 rows (10 min at 5 s) so old behaviour does not drown out the current trend.

| Code | Plain English |
|---|---|
| `-F,` | Fields are separated by commas (our CSV). |
| `-v cpu_thr=...` etc. | Pass the thresholds from bash into awk, so awk has no hard-coded numbers. |
| `function add(name,col,thr,dir,unit)` | Registers a metric: its name, CSV column, limit, and direction. `dir=+1` means bad when **above** the limit (CPU, mem, temp); `dir=-1` means bad when **below** (free disk). If `thr` is empty the metric is skipped. |
| `BEGIN { add(...) }` | Runs once before reading data and registers the five metrics. |
| `$1 ~ /^[0-9]+$/ && NF >= 8` | Only accept lines whose first field is a number and that have all 8 columns. This skips the header and a half-written last line. |
| `n++; ts[n]=$1` | Count the row and store its timestamp. |
| `v[m,n]=$(cl[m])+0` | Store that row's value for metric `m` (`+0` forces it to be a number). |
| `END {` | Runs after all rows are read. |
| `if (n < min_rows) ... exit` | Fewer than 10 rows: say "insufficient history" and stop. This keeps startup from crashing or guessing. |
| `H = horizon_min*60` | 30 min = 1800 s. |
| `xnow = ts[n]-ts[1]` | "Now" on our time axis, in seconds since the first row in the window. |
| `k = ...ma_rows` | Moving-average length (6 rows = 30 s), or fewer if the window is short. |
| `x = ts[i]-ts[1]; y = v[m,i]` | x = seconds since start, y = metric value. |
| `sx+=x; sy+=y; sxx+=x*x; sxy+=x*y; syy+=y*y` | Running sums for least-squares regression: Σx, Σy, Σx², Σxy, Σy². |
| `nz` | Remembers whether any value is non-zero (used to detect "no temperature sensor"). |
| `den = n*sxx - sx*sx` | n·Σx² − (Σx)². It is zero only if every timestamp is equal. |
| `b = (n*sxy - sx*sy)/den` | **Slope**: how many units the metric changes per second. |
| `a = (sy - b*sx)/n` | **Intercept**: the line's value at x = 0. |
| `vy = n*syy - sy*sy` | n·Σy² − (Σy)². It is zero if the metric never changes. |
| `r2 = (n*sxy-sx*sy)^2/(den*vy)` | **R²** (0 to 1): how well a straight line explains the data. 1 = perfect line, near 0 = noise. |
| `s = Σ last k values; ma = s/k` | **Moving average** of the last 6 samples: a smoothed "current" value, less jumpy than one reading. |
| `cur = a + b*xnow` | The line's value right now. |
| `pred = a + b*(xnow+H)` | The line's value **30 minutes from now**: the prediction. |
| `d = dr[m]` | +1 or −1 (direction of "bad"). |
| `worse = (d*b > 0)` | Is the metric moving toward trouble? (CPU rising, or disk falling.) Multiplying by `d` flips the sign for disk so one test handles both. |
| `crosses = (d*(pred-th) > 0)` | Does the prediction end up past the limit? |
| `already = (d*(ma-th) > 0)` | Is it past the limit already? (only used to word the message and set ETA = 0) |
| `trouble = worse && crosses && r2 >= min_r2` | **Worried only if all three hold**: heading the wrong way, will cross, and the trend is real (R² ≥ 0.6). The R² gate stops random noise from raising false alarms. |
| `eta = (th-cur)/b/60` | Minutes until the line reaches the limit: distance ÷ speed, in minutes. |
| `piece = sprintf(...)` | Builds the human-readable reason (MA, slope, predicted value, limit, R², ETA). |
| `rsn = rsn " \| " piece` | Joins reasons if several metrics are in trouble. |
| `printf "WORRIED\t..."` / `"OK\t..."` | First output line: mood and reason, separated by a tab. Bash splits it. `DETAIL` lines follow, one per metric. |

**Worked check (CPU, sample file):** slope 0.0239/s × 1800 s = +42.9 → 53.6 (line now) + 42.9 ≈ 96.6 predicted > 70, R² = 0.91 ≥ 0.6, so Worried.

**Why this model fits our data:** CPU, disk and temperature change smoothly and roughly linearly over a few minutes during stress (e.g. `fallocate` fills disk at a steady rate), so a linear trend over 10 min captures them. The moving average shows the current level, and the regression predicts the future. Limitations to be honest about in the discussion: a straight line extrapolates badly over very short windows (hence `MIN_ROWS` and the R² gate), and it cannot predict sudden spikes.

**Likely live-change tasks and where to edit:**
- Change horizon to 15 min → `HORIZON_MIN=15`
- Change interval → `BRAIN_INTERVAL`
- New metric (e.g. load_1m column 5) → one extra `add("load_1m",5,load_thr,1,"")` line in `BEGIN` plus `-v load_thr=...`
- More/less smoothing → `MA_ROWS`, `WINDOW_ROWS`

## 4. AI_LOG.md entry (edit "kept/changed" to reflect what you really did)

```markdown
### Brain component (brain branch)
- **Asked:** I gave Claude the SysPet project PDF, our docker-compose.yml and the DESIGN.md template and asked it to
  generate brain/brain.sh (Bash + awk) that reads /data/history.csv, predicts threshold crossings 30 minutes ahead
  using a moving average / linear trend, writes /data/brain_prediction.csv and /data/alerts.log, plus a Dockerfile,
  a compose service block, a sample history.csv, and a line-by-line explanation of the awk code.
- **Kept:** least-squares linear regression for the 30-minute prediction, the 6-row moving average, the R² gate,
  the OK/Worried output format, the non-root Dockerfile and the compose block matching guard's hardening.
- **Changed:** [thresholds replaced with our stress-diary values; memory threshold set to ...; alert line format
  matched to guard.sh; other edits ...].
- **Verified:** ran it on rising and stable sample files, on a missing file, an empty file and a 3-row file;
  I can explain every awk line (see BRAIN_NOTES.md).
```
