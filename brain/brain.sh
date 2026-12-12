#!/bin/bash
# =============================================================================
# SysPet - The Brain  (brain/brain.sh)
# -----------------------------------------------------------------------------
# Reads /data/history.csv, fits a straight line (least squares) to the recent
# samples of each metric, extrapolates it 30 minutes ahead and checks whether
# the result crosses a DESIGN.md threshold.
#
# history.csv columns (DESIGN.md section A):
#   timestamp,cpu_pct,mem_pct,disk_free_gb,load_1m,temp_c,extra_metric,security_flag
#       1         2       3         4           5       6        7            8
#
# Outputs:
#   stdout                    one status line per cycle (+ per-metric details)
#   /data/brain_prediction.csv  header + latest row:  timestamp,mood,reason
#   /data/alerts.log          appended ONLY when the mood becomes Worried
#                             (and again every ALERT_COOLDOWN s while it lasts)
# =============================================================================

# No "set -e": a bad cycle must never kill the container. We handle errors.
set -u

# ---------- Configuration (all overridable from docker-compose environment) --
DATA_DIR="${DATA_DIR:-/data}"
HISTORY="${HISTORY_FILE:-$DATA_DIR/history.csv}"
ALERTS="${ALERTS_FILE:-$DATA_DIR/alerts.log}"
PRED="${PRED_FILE:-$DATA_DIR/brain_prediction.csv}"

BRAIN_INTERVAL="${BRAIN_INTERVAL:-10}"      # seconds between predictions
HORIZON_MIN="${HORIZON_MIN:-30}"            # how far ahead we predict (minutes)
WINDOW_ROWS="${WINDOW_ROWS:-120}"           # rows used for the fit (120 x 5 s = 10 min)
MA_ROWS="${MA_ROWS:-6}"                     # rows used for the moving average (30 s)
MIN_ROWS="${MIN_ROWS:-10}"                  # below this we do not predict
MIN_R2="${MIN_R2:-0.60}"                    # trend must explain >=60% of variation
ALERT_COOLDOWN="${ALERT_COOLDOWN:-300}"     # seconds between repeated alerts
BRAIN_VERBOSE="${BRAIN_VERBOSE:-1}"         # 1 = print per-metric details
RUN_ONCE="${RUN_ONCE:-0}"                   # 1 = single cycle (for testing)

# Thresholds (DESIGN.md section B). Leave EXTRA_THRESHOLD empty to skip it.
CPU_THRESHOLD="${CPU_THRESHOLD:-70}"                  # Tired   : cpu  > 70 %
MEM_THRESHOLD="${MEM_THRESHOLD:-85}"                  # (not in DESIGN.md yet - edit!)
DISK_FREE_THRESHOLD_GB="${DISK_FREE_THRESHOLD_GB:-5}" # Hungry  : free < 5 GB
TEMP_THRESHOLD="${TEMP_THRESHOLD:-75}"                # Feverish: temp > 75 C
EXTRA_THRESHOLD="${EXTRA_THRESHOLD:-}"                # e.g. zombie count > 5

TAB=$'\t'
last_mood="OK"
last_alert_ts=0

log() { printf '[%s] %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*"; }

# ---------- The prediction engine (awk) ---------------------------------------
# Prints first line:  MOOD<TAB>reason     then:  DETAIL<TAB>text   (one per metric)
predict() {
  tail -n "$WINDOW_ROWS" "$HISTORY" 2>/dev/null | awk -F, \
    -v cpu_thr="$CPU_THRESHOLD" -v mem_thr="$MEM_THRESHOLD" \
    -v disk_thr="$DISK_FREE_THRESHOLD_GB" -v temp_thr="$TEMP_THRESHOLD" \
    -v extra_thr="$EXTRA_THRESHOLD" -v horizon_min="$HORIZON_MIN" \
    -v ma_rows="$MA_ROWS" -v min_rows="$MIN_ROWS" -v min_r2="$MIN_R2" '
  # Register one metric: name, CSV column, threshold, direction (+1 = bad when
  # ABOVE the threshold, -1 = bad when BELOW it), unit text.
  function add(name, col, thr, dir, unit) {
    if (thr == "") return
    M++; nm[M] = name; cl[M] = col; th[M] = thr + 0; dr[M] = dir; un[M] = unit
  }
  BEGIN {
    add("cpu_pct",      2, cpu_thr,  1, "%")
    add("mem_pct",      3, mem_thr,  1, "%")
    add("disk_free_gb", 4, disk_thr, -1, " GB")
    add("temp_c",       6, temp_thr, 1, " C")
    add("extra_metric", 7, extra_thr, 1, "")
  }
  # Keep only complete, numeric data rows (skips header + half-written lines).
  $1 ~ /^[0-9]+$/ && NF >= 8 {
    n++; ts[n] = $1 + 0
    for (m = 1; m <= M; m++) v[m, n] = $(cl[m]) + 0
  }
  END {
    if (n < min_rows) {
      printf "OK\tinsufficient history (%d of %d rows needed)\n", n, min_rows
      exit
    }
    if (ts[n] - ts[1] <= 0) { print "OK\tinvalid timestamps in history"; exit }

    H    = horizon_min * 60                 # horizon in seconds
    xnow = ts[n] - ts[1]                    # "now" on our time axis
    k    = (ma_rows < n) ? ma_rows : n      # moving-average length

    for (m = 1; m <= M; m++) {
      # --- sums needed by least-squares regression ---------------------------
      sx = sy = sxx = sxy = syy = 0; nz = 0
      for (i = 1; i <= n; i++) {
        x = ts[i] - ts[1]; y = v[m, i]
        sx += x; sy += y; sxx += x*x; sxy += x*y; syy += y*y
        if (y != 0) nz = 1
      }
      if (nm[m] == "temp_c" && !nz) {       # VM without a temperature sensor
        dt[m] = "temp_c: skipped (no sensor; all zeros)"; continue
      }
      den = n*sxx - sx*sx                   # n * variance of time
      if (den <= 0) continue
      b  = (n*sxy - sx*sy) / den            # slope  (units per second)
      a  = (sy - b*sx) / n                  # intercept
      vy = n*syy - sy*sy                    # n * variance of the metric
      r2 = (vy > 0) ? (n*sxy - sx*sy)^2 / (den*vy) : 0   # fit quality 0..1

      s = 0; for (i = n-k+1; i <= n; i++) s += v[m, i]
      ma   = s / k                          # moving average of last k rows
      cur  = a + b*xnow                     # fitted value right now
      pred = a + b*(xnow + H)               # fitted value in 30 minutes

      d       = dr[m]                       # +1 or -1
      worse   = (d*b > 0)                   # is it moving toward trouble?
      crosses = (d*(pred - th[m]) > 0)      # will it be past the limit?
      already = (d*(ma   - th[m]) > 0)      # is it past the limit already?
      trouble = (worse && crosses && r2 >= min_r2)

      dt[m] = sprintf("%s: MA%d=%.1f slope=%+.4f/s pred%d=%.1f limit=%.1f R2=%.2f -> %s", \
                      nm[m], k, ma, b, horizon_min, pred, th[m], r2, trouble ? "TROUBLE" : "ok")

      if (trouble) {
        if (already) eta = 0; else { eta = (th[m] - cur) / b / 60; if (eta < 0) eta = 0 }
        piece = sprintf("%s MA%d=%.1f%s rising %+.1f per %d min (slope %+.4f/s); " \
                        "trend line predicts %.1f%s vs limit %.1f%s (R2=%.2f; ETA ~%.0f min%s)", \
                        nm[m], k, ma, un[m], b*H, horizon_min, b, \
                        pred, un[m], th[m], un[m], r2, eta, already ? "; already past limit" : "")
        if (d < 0) sub(/rising/, "falling", piece)
        rsn = (rsn == "" ? "" : rsn " | ") piece
        worried = 1
      }
    }

    if (worried) printf "WORRIED\t%s\n", rsn
    else printf "OK\tall metrics stable or trend too weak (n=%d rows; %ds window)\n", n, ts[n]-ts[1]
    for (m = 1; m <= M; m++) if (dt[m] != "") printf "DETAIL\t%s\n", dt[m]
  }'
}

# ---------- One full cycle: predict, print, write, alert ----------------------
run_cycle() {
  local now out first rest mood reason safe tmp d
  now=$(date +%s)

  if [ ! -r "$HISTORY" ]; then
    out="OK${TAB}waiting for $HISTORY to appear"
  else
    out=$(predict 2>/dev/null)
    [ -z "$out" ] && out="OK${TAB}no prediction output (history unreadable or empty)"
  fi

  first=${out%%$'\n'*}
  rest=""; [ "$out" != "$first" ] && rest=${out#*$'\n'}
  case "${first%%$TAB*}" in WORRIED) mood="Worried" ;; *) mood="OK" ;; esac
  reason=${first#*$TAB}
  safe=${reason//,/;}                       # keep CSV one-column-per-field

  # 1) stdout
  log "mood=$mood reason=$reason"
  if [ "$BRAIN_VERBOSE" = "1" ] && [ -n "$rest" ]; then
    while IFS= read -r d; do printf '    %s\n' "${d#DETAIL$TAB}"; done <<< "$rest"
  fi

  # 2) latest prediction row (written to a temp file in /data, then renamed)
  tmp="$PRED.tmp.$$"
  if printf 'timestamp,mood,reason\n%s,%s,%s\n' "$now" "$mood" "$safe" > "$tmp" 2>/dev/null \
     && mv -f "$tmp" "$PRED" 2>/dev/null; then :
  else
    rm -f "$tmp" 2>/dev/null
    echo "WARN: cannot write $PRED (check ./data permissions for uid 1001)" >&2
  fi

  # 3) alert on transition to Worried, then at most once per cooldown
  if [ "$mood" = "Worried" ]; then
    if [ "$last_mood" != "Worried" ] || [ $((now - last_alert_ts)) -ge "$ALERT_COOLDOWN" ]; then
      printf '%s [BRAIN] Worried: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$reason" \
        >> "$ALERTS" 2>/dev/null || echo "WARN: cannot append to $ALERTS" >&2
      last_alert_ts=$now
    fi
  fi
  last_mood=$mood
}

# ---------- Main loop ---------------------------------------------------------
trap 'log "brain stopping"; exit 0' TERM INT
log "brain started: data=$DATA_DIR interval=${BRAIN_INTERVAL}s horizon=${HORIZON_MIN}min window=${WINDOW_ROWS} rows"

while true; do
  run_cycle
  [ "$RUN_ONCE" = "1" ] && break
  sleep "$BRAIN_INTERVAL" &
  wait $!
done
