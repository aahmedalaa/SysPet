#!/usr/bin/env bash
# ==============================================================================
# SysPet - The Guard Dog (guard/guard.sh)
# Defensive checks:
#   1. New listening ports (ss -tuln)
#   2. Changed critical files (sha256sum)
#   3. Unknown high-CPU processes (ps aux --sort=-%cpu)
#   4. Failed login attempts (auth.log)
# ==============================================================================

set -u

# Configurable parameters (override via docker-compose.yml environment)
CHECK_INTERVAL="${CHECK_INTERVAL:-10}"
CPU_THRESHOLD="${CPU_THRESHOLD:-80}"
DATA_DIR="${DATA_DIR:-/data}"
WATCH_FILE="${WATCH_FILE:-/watched/target.conf}"
AUTH_LOG="${AUTH_LOG:-/host/var/log/auth.log}"

# Allowed processes that will NOT trigger the unknown high-CPU alert
ALLOWLIST_REGEX="^(bash|sh|awk|sleep|ps|ss|sha256sum|dockerd|containerd|systemd)$"

# Temporary baseline files stored in /tmp (compatible with read_only: true + tmpfs)
PORTS_BASE="/tmp/ports.base"
HASH_BASE="/tmp/files.sha256"
AUTH_OFFSET="/tmp/auth.offset"

ALERTS_LOG="${DATA_DIR}/alerts.log"
GUARD_CSV="${DATA_DIR}/guard_events.csv"

mkdir -p "${DATA_DIR}"
touch "${ALERTS_LOG}"

# Initialize guard_events.csv header if missing
if [ ! -f "${GUARD_CSV}" ]; then
    echo "timestamp,security_event,mood,reason" > "${GUARD_CSV}"
fi

log_alert() {
    local reason="$1"
    local ts
    ts=$(date "+%Y-%m-%d %H:%M:%S")
    local msg="[${ts}] [GUARD ALERT] ${reason}"
    # Print to screen (stdout) AND append to alerts.log
    echo "${msg}"
    echo "${msg}" >> "${ALERTS_LOG}"
}

# --- 1. Capture Initial Baselines on Startup ---
# Baseline listening ports (local address:port column)
ss -tuln | awk 'NR>1 {print $5}' | sort -u > "${PORTS_BASE}"

# Baseline SHA-256 checksums for watched files
: > "${HASH_BASE}"
if [ -f "/etc/passwd" ]; then
    sha256sum /etc/passwd >> "${HASH_BASE}"
fi
if [ -f "${WATCH_FILE}" ]; then
    sha256sum "${WATCH_FILE}" >> "${HASH_BASE}"
fi

# Baseline line count of auth.log (if mounted)
if [ -r "${AUTH_LOG}" ]; then
    wc -l < "${AUTH_LOG}" > "${AUTH_OFFSET}"
else
    echo "0" > "${AUTH_OFFSET}"
fi

echo "[GUARD] Baseline initialized. Monitoring every ${CHECK_INTERVAL}s..."

# --- 2. Continuous Monitoring Loop ---
while true; do
    SECURITY_EVENT=0
    REASONS=()

    # CHECK 1: New listening ports
    CURRENT_PORTS=$(ss -tuln | awk 'NR>1 {print $5}' | sort -u)
    NEW_PORTS=$(comm -13 "${PORTS_BASE}" <(echo "${CURRENT_PORTS}"))
    if [ -n "${NEW_PORTS}" ]; then
        SECURITY_EVENT=1
        CLEAN_PORTS=$(echo "${NEW_PORTS}" | tr '\n' ' ')
        REASONS+=("New listening port detected: ${CLEAN_PORTS}")
        log_alert "New listening port detected: ${CLEAN_PORTS}"
    fi

    # CHECK 2: File integrity via sha256sum
    if [ -s "${HASH_BASE}" ]; then
        if ! sha256sum -c --status "${HASH_BASE}" 2>/dev/null; then
            SECURITY_EVENT=1
            REASONS+=("Watched file modified (sha256sum mismatch)")
            log_alert "Watched file modified (sha256sum mismatch)"
        fi
    fi

    # CHECK 3: Unknown high-CPU processes
    # Inspect top 5 CPU-consuming processes excluding header
    HIGH_CPU_PROC=$(ps -eo comm,%cpu --sort=-%cpu --no-headers | head -n 5 | awk -v thresh="${CPU_THRESHOLD}" -v allow="${ALLOWLIST_REGEX}" '
        $2 + 0 > thresh && $1 !~ allow { printf "%s(%.1f%%) ", $1, $2 }
    ')
    if [ -n "${HIGH_CPU_PROC}" ]; then
        SECURITY_EVENT=1
        REASONS+=("Unknown high-CPU process: ${HIGH_CPU_PROC}")
        log_alert "Unknown high-CPU process: ${HIGH_CPU_PROC}"
    fi

    # CHECK 4: Failed login attempts in auth.log
    if [ -r "${AUTH_LOG}" ]; then
        LAST_LINE=$(cat "${AUTH_OFFSET}")
        TOTAL_LINES=$(wc -l < "${AUTH_LOG}")
        if [ "${TOTAL_LINES}" -gt "${LAST_LINE}" ]; then
            START_LINE=$((LAST_LINE + 1))
            FAILED_COUNT=$(sed -n "${START_LINE},${TOTAL_LINES}p" "${AUTH_LOG}" | grep -Ec "Failed password|authentication failure" || true)
            echo "${TOTAL_LINES}" > "${AUTH_OFFSET}"
            if [ "${FAILED_COUNT}" -gt 0 ]; then
                SECURITY_EVENT=1
                REASONS+=("Failed login attempts detected (${FAILED_COUNT})")
                log_alert "Failed login attempts detected (${FAILED_COUNT})"
            fi
        fi
    fi

    # Write status row for web UI / brain integration
    TS=$(date "+%Y-%m-%d %H:%M:%S")
    if [ "${SECURITY_EVENT}" -eq 1 ]; then
        COMBINED_REASON=$(IFS="; "; echo "${REASONS[*]}")
        echo "${TS},1,Scared,${COMBINED_REASON}" >> "${GUARD_CSV}"
    else
        echo "${TS},0,OK,No security threats" >> "${GUARD_CSV}"
    fi

    sleep "${CHECK_INTERVAL}"
done
