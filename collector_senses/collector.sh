#!/bin/bash
# =============================================================================
# SysPet - The Senses (collector/collector.sh)
# -----------------------------------------------------------------------------
# Samples system metrics every SAMPLE_INTERVAL seconds from /proc, /sys, df,
# and /data/guard_events.csv, then appends a row to /data/history.csv:
#   timestamp,cpu_pct,mem_pct,disk_free_gb,load_1m,temp_c,extra_metric,security_flag
# =============================================================================

set -u

DATA_DIR="${DATA_DIR:-/data}"
HISTORY="${HISTORY_FILE:-$DATA_DIR/history.csv}"
GUARD_EVENTS="${GUARD_FILE:-$DATA_DIR/guard_events.csv}"
ALERTS="${ALERTS_FILE:-$DATA_DIR/alerts.log}"

SAMPLE_INTERVAL="${SAMPLE_INTERVAL:-5}"
ALERT_COOLDOWN="${ALERT_COOLDOWN:-300}"
RUN_ONCE="${RUN_ONCE:-0}"

# Thresholds matching DESIGN.md / brain.sh / web
CPU_THRESHOLD="${CPU_THRESHOLD:-70}"
MEM_THRESHOLD="${MEM_THRESHOLD:-85}"
DISK_FREE_THRESHOLD_GB="${DISK_FREE_THRESHOLD_GB:-5}"
TEMP_THRESHOLD="${TEMP_THRESHOLD:-75}"

last_cpu_alert=0
last_mem_alert=0
last_disk_alert=0
last_temp_alert=0

log() { printf '[%s] %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*"; }

# Read cumulative CPU ticks (total and idle+iowait) from /proc/stat
read_cpu_ticks() {
  awk '/^cpu / {
    idle = $5 + $6
    total = 0
    for (i = 2; i <= 9 && i <= NF; i++) total += $i
    printf "%s %s\n", total, idle
    exit
  }' /proc/stat 2>/dev/null
}

# Calculate memory usage % from /proc/meminfo
read_mem_pct() {
  awk '
    /^MemTotal:/     { total = $2 }
    /^MemAvailable:/ { avail = $2; has_avail = 1 }
    /^MemFree:/      { free = $2 }
    /^Buffers:/      { buf = $2 }
    /^Cached:/       { cached = $2 }
    END {
      if (!has_avail) avail = free + buf + cached
      if (total > 0) printf "%.1f", ((total - avail) * 100.0) / total
      else printf "0.0"
    }
  ' /proc/meminfo 2>/dev/null
}

# Calculate free disk space in GiB on DATA_DIR
read_disk_free_gb() {
  df -Pk "$DATA_DIR" 2>/dev/null | awk 'NR==2 { printf "%.2f", $4 / 1048576.0 }'
}

# Read 1-minute load average from /proc/loadavg
read_load_1m() {
  awk '{ printf "%.2f", $1 }' /proc/loadavg 2>/dev/null
}

# Read max CPU temperature in Celsius (returns 0 on WSL/VMs with no sensor)
read_temp_c() {
  local max_milli=0 val f host_val
  # 1. Native Linux ACPI thermal zones
  for f in /sys/class/thermal/thermal_zone*/temp; do
    [ -r "$f" ] || continue
    val=$(cat "$f" 2>/dev/null)
    case "$val" in ""|*[!0-9]*) continue ;; esac
    if [ "$val" -gt "$max_milli" ] && [ "$val" -lt 150000 ]; then
      max_milli=$val
    fi
  done
  # 2. Native Linux hwmon temperature sensors
  if [ "$max_milli" -eq 0 ]; then
    for f in /sys/class/hwmon/hwmon*/temp*_input; do
      [ -r "$f" ] || continue
      val=$(cat "$f" 2>/dev/null)
      case "$val" in ""|*[!0-9]*) continue ;; esac
      if [ "$val" -gt "$max_milli" ] && [ "$val" -lt 150000 ]; then
        max_milli=$val
      fi
    done
  fi
  if [ "$max_milli" -gt 0 ]; then
    awk -v m="$max_milli" 'BEGIN { printf "%.1f", m / 1000.0 }'
    return
  fi
  # 3. WSL2 Windows host sensor bridge (/data/host_temp.txt)
  if [ -r "$DATA_DIR/host_temp.txt" ]; then
    host_val=$(tr -d " 
" < "$DATA_DIR/host_temp.txt" 2>/dev/null)
    if awk -v v="$host_val" 'BEGIN { exit !(v + 0 > 0 && v + 0 < 150) }'; then
      awk -v v="$host_val" 'BEGIN { printf "%.1f", v + 0 }'
      return
    fi
  fi
  # 4. Headless VM with no hardware sensor
  printf "0"
}

# Extra metric: count zombie (Z) processes from /proc/<pid>/stat
read_zombies() {
  awk '
    {
      sub(/^.*\) /, "")
      if ($1 ~ /^Z/) z++
    }
    END { print z + 0 }
  ' /proc/[0-9]*/stat 2>/dev/null
}

# Read latest security_event flag (0 or 1) from guard_events.csv
read_security_flag() {
  if [ ! -r "$GUARD_EVENTS" ]; then
    printf '0'
    return
  fi
  awk -F, '
    $2 == "0" || $2 == "1" { flag = $2 }
    END { print (flag == "1" ? 1 : 0) }
  ' "$GUARD_EVENTS" 2>/dev/null
}

append_alert() {
  local msg="$1"
  printf '[%s] [SENSES] %s\n' "$(date -u '+%Y-%m-%d %H:%M:%S')" "$msg" \
    >> "$ALERTS" 2>/dev/null || echo "WARN: cannot write $ALERTS" >&2
}

ensure_header() {
  if [ ! -s "$HISTORY" ]; then
    printf 'timestamp,cpu_pct,mem_pct,disk_free_gb,load_1m,temp_c,extra_metric,security_flag\n' \
      > "$HISTORY" 2>/dev/null || echo "WARN: cannot create $HISTORY" >&2
  fi
}

# ---------- Main loop ---------------------------------------------------------
trap 'log "collector stopping"; exit 0' TERM INT
log "collector started: data=$DATA_DIR interval=${SAMPLE_INTERVAL}s"

read -r prev_total prev_idle <<< "$(read_cpu_ticks)"
prev_total="${prev_total:-0}"
prev_idle="${prev_idle:-0}"

while true; do
  sleep "$SAMPLE_INTERVAL" &
  wait $!

  read -r cur_total cur_idle <<< "$(read_cpu_ticks)"
  cur_total="${cur_total:-0}"
  cur_idle="${cur_idle:-0}"

  cpu_pct=$(awk -v t1="$prev_total" -v i1="$prev_idle" -v t2="$cur_total" -v i2="$cur_idle" '
    BEGIN {
      dt = t2 - t1
      di = i2 - i1
      if (dt > 0) {
        pct = ((dt - di) * 100.0) / dt
        if (pct < 0) pct = 0
        if (pct > 100) pct = 100
        printf "%.1f", pct
      } else {
        printf "0.0"
      }
    }
  ')
  prev_total="$cur_total"
  prev_idle="$cur_idle"

  now=$(date +%s)
  mem_pct=$(read_mem_pct);           mem_pct="${mem_pct:-0.0}"
  disk_free_gb=$(read_disk_free_gb); disk_free_gb="${disk_free_gb:-0.00}"
  load_1m=$(read_load_1m);           load_1m="${load_1m:-0.00}"
  temp_c=$(read_temp_c);             temp_c="${temp_c:-0}"
  extra_metric=$(read_zombies);      extra_metric="${extra_metric:-0}"
  security_flag=$(read_security_flag); security_flag="${security_flag:-0}"

  ensure_header
  row="${now},${cpu_pct},${mem_pct},${disk_free_gb},${load_1m},${temp_c},${extra_metric},${security_flag}"
  if printf '%s\n' "$row" >> "$HISTORY" 2>/dev/null; then
    log "sample: $row"
  else
    echo "WARN: cannot append to $HISTORY (check ./data permissions for uid 1001)" >&2
  fi

  # Threshold alerts (with cooldown)
  if awk -v v="$cpu_pct" -v t="$CPU_THRESHOLD" 'BEGIN { exit !(v > t) }'; then
    if [ $((now - last_cpu_alert)) -ge "$ALERT_COOLDOWN" ]; then
      append_alert "High CPU usage: ${cpu_pct}% (limit ${CPU_THRESHOLD}%)"
      last_cpu_alert=$now
    fi
  fi

  if awk -v v="$mem_pct" -v t="$MEM_THRESHOLD" 'BEGIN { exit !(v > t) }'; then
    if [ $((now - last_mem_alert)) -ge "$ALERT_COOLDOWN" ]; then
      append_alert "High memory usage: ${mem_pct}% (limit ${MEM_THRESHOLD}%)"
      last_mem_alert=$now
    fi
  fi

  if awk -v v="$disk_free_gb" -v t="$DISK_FREE_THRESHOLD_GB" 'BEGIN { exit !(v < t) }'; then
    if [ $((now - last_disk_alert)) -ge "$ALERT_COOLDOWN" ]; then
      append_alert "Low free disk space: ${disk_free_gb} GB (limit ${DISK_FREE_THRESHOLD_GB} GB)"
      last_disk_alert=$now
    fi
  fi

  if [ "$temp_c" != "0" ] && awk -v v="$temp_c" -v t="$TEMP_THRESHOLD" 'BEGIN { exit !(v > t) }'; then
    if [ $((now - last_temp_alert)) -ge "$ALERT_COOLDOWN" ]; then
      append_alert "High temperature: ${temp_c} C (limit ${TEMP_THRESHOLD} C)"
      last_temp_alert=$now
    fi
  fi

  [ "$RUN_ONCE" = "1" ] && break
done
