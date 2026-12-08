#!/usr/bin/env bash
set -euo pipefail

# Default thresholds and options
CPU_WARN_THRESHOLD=90
MEM_WARN_THRESHOLD=85
DISK_WARN_THRESHOLD=80
CPU_CRIT_THRESHOLD=98
MEM_CRIT_THRESHOLD=95
DISK_CRIT_THRESHOLD=95

OUTPUT_JSON=false
LOG_FILE="${HEALTH_LOG_FILE:-health_log.txt}"
MAX_LOG_SIZE_BYTES="${MAX_LOG_SIZE_BYTES:-1048576}" # 1 MiB
MAX_LOG_ROTATIONS=3

usage() {
  cat <<'EOF'
Usage: system_health.sh [OPTIONS]

Collects CPU, memory, disk, load average, and top 5 memory-consuming processes,
appends a timestamped entry to health_log.txt, and exits with:
  0 = healthy, 1 = warning, 2 = critical

Options:
  --cpu <percent>       CPU warning threshold (default: 90)
  --mem <percent>       Memory warning threshold (default: 85)
  --disk <percent>      Disk warning threshold (default: 80)
  --log-file <path>     Log file path (default: health_log.txt)
  --json                Output and log entry in JSON format
  -h, --help            Show this help message and exit
EOF
}

validate_percent() {
  local name="$1"
  local val="$2"
  if ! [[ "$val" =~ ^[0-9]+$ ]] || (( val < 1 || val > 100 )); then
    printf 'Error: %s must be an integer between 1 and 100 (got "%s")\n' "$name" "$val" >&2
    exit 2
  fi
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --cpu)
      [[ $# -ge 2 ]] || { printf 'Error: --cpu requires a value\n' >&2; exit 2; }
      CPU_WARN_THRESHOLD="$2"
      validate_percent "--cpu" "$CPU_WARN_THRESHOLD"
      shift 2
      ;;
    --mem)
      [[ $# -ge 2 ]] || { printf 'Error: --mem requires a value\n' >&2; exit 2; }
      MEM_WARN_THRESHOLD="$2"
      validate_percent "--mem" "$MEM_WARN_THRESHOLD"
      shift 2
      ;;
    --disk)
      [[ $# -ge 2 ]] || { printf 'Error: --disk requires a value\n' >&2; exit 2; }
      DISK_WARN_THRESHOLD="$2"
      validate_percent "--disk" "$DISK_WARN_THRESHOLD"
      shift 2
      ;;
    --log-file)
      [[ $# -ge 2 ]] || { printf 'Error: --log-file requires a path\n' >&2; exit 2; }
      LOG_FILE="$2"
      shift 2
      ;;
    --json)
      OUTPUT_JSON=true
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      printf 'Error: Unknown option "%s"\n' "$1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

rotate_logs() {
  if [[ ! -f "$LOG_FILE" ]]; then
    return 0
  fi

  local file_size
  file_size=$(wc -c < "$LOG_FILE")
  if (( file_size < MAX_LOG_SIZE_BYTES )); then
    return 0
  fi

  local i
  for (( i = MAX_LOG_ROTATIONS; i >= 1; i-- )); do
    if (( i == MAX_LOG_ROTATIONS )) && [[ -f "${LOG_FILE}.${i}" ]]; then
      rm -f "${LOG_FILE}.${i}"
    elif [[ -f "${LOG_FILE}.${i}" ]]; then
      mv -f "${LOG_FILE}.${i}" "${LOG_FILE}.$((i + 1))"
    fi
  done
  mv -f "$LOG_FILE" "${LOG_FILE}.1"
}

get_cpu_usage_pct() {
  if [[ -r /proc/stat ]]; then
    local cpu_line1 cpu_line2
    read -r cpu_line1 < /proc/stat
    sleep 0.2
    read -r cpu_line2 < /proc/stat

    awk -v l1="$cpu_line1" -v l2="$cpu_line2" 'BEGIN {
      split(l1, a, /[[:space:]]+/);
      split(l2, b, /[[:space:]]+/);
      idle1 = a[5] + a[6];
      idle2 = b[5] + b[6];
      total1 = a[2] + a[3] + a[4] + a[5] + a[6] + a[7] + a[8];
      total2 = b[2] + b[3] + b[4] + b[5] + b[6] + b[7] + b[8];
      dt = total2 - total1;
      di = idle2 - idle1;
      if (dt <= 0) { printf "0"; } else { printf "%.0f", ((dt - di) / dt) * 100; }
    }'
  else
    printf '0'
  fi
}

get_mem_usage_pct() {
  if [[ -r /proc/meminfo ]]; then
    awk '
      /^MemTotal:/ { total = $2 }
      /^MemAvailable:/ { avail = $2 }
      END {
        if (total > 0) {
          printf "%.0f", ((total - avail) / total) * 100;
        } else {
          printf "0";
        }
      }
    ' /proc/meminfo
  else
    free | awk '/^Mem:/ { printf "%.0f", ($3 / $2) * 100 }'
  fi
}

get_load_average() {
  if [[ -r /proc/loadavg ]]; then
    awk '{ printf "%s %s %s", $1, $2, $3 }' /proc/loadavg
  else
    uptime | awk -F'load average:' '{ gsub(/^[ \t]+/, "", $2); print $2 }'
  fi
}

get_disk_usage_lines() {
  df -P -x tmpfs -x devtmpfs 2>/dev/null | awk 'NR > 1 { gsub(/%/, "", $5); printf "%s|%s|%s\n", $6, $5, $4 }'
}

get_top5_mem_processes() {
  ps -eo pid,comm,%mem --sort=-%mem 2>/dev/null | awk 'NR > 1 && NR <= 6 { printf "%s:%s:%.1f%%\n", $1, $2, $3 }'
}

json_escape() {
  local s="$1"
  s="${s//\\/\\\\}"
  s="${s//\"/\\\"}"
  s="${s//$'\n'/\\n}"
  printf '%s' "$s"
}

main() {
  local timestamp cpu_pct mem_pct load_avg
  timestamp=$(date -u +"%Y-%m-%dT%H:%M:%SZ")
  cpu_pct=$(get_cpu_usage_pct)
  mem_pct=$(get_mem_usage_pct)
  load_avg=$(get_load_average)

  local max_disk_pct=0
  local disk_lines=()
  local line mount pct avail
  while IFS= read -r line; do
    [[ -n "$line" ]] || continue
    disk_lines+=("$line")
    mount="${line%%|*}"
    pct="${line#*|}"
    pct="${pct%%|*}"
    if [[ "$pct" =~ ^[0-9]+$ ]] && (( pct > max_disk_pct )); then
      max_disk_pct="$pct"
    fi
  done < <(get_disk_usage_lines)

  local top_procs=()
  while IFS= read -r line; do
    [[ -n "$line" ]] || continue
    top_procs+=("$line")
  done < <(get_top5_mem_processes)

  local exit_code=0
  local warnings=()

  if (( cpu_pct >= CPU_CRIT_THRESHOLD )); then
    exit_code=2
    warnings+=("[CRITICAL] CPU usage ${cpu_pct}% >= ${CPU_CRIT_THRESHOLD}%")
  elif (( cpu_pct >= CPU_WARN_THRESHOLD )); then
    (( exit_code < 1 )) && exit_code=1
    warnings+=("[WARNING] CPU usage ${cpu_pct}% >= ${CPU_WARN_THRESHOLD}%")
  fi

  if (( mem_pct >= MEM_CRIT_THRESHOLD )); then
    exit_code=2
    warnings+=("[CRITICAL] Memory usage ${mem_pct}% >= ${MEM_CRIT_THRESHOLD}%")
  elif (( mem_pct >= MEM_WARN_THRESHOLD )); then
    (( exit_code < 1 )) && exit_code=1
    warnings+=("[WARNING] Memory usage ${mem_pct}% >= ${MEM_WARN_THRESHOLD}%")
  fi

  if (( max_disk_pct >= DISK_CRIT_THRESHOLD )); then
    exit_code=2
    warnings+=("[CRITICAL] Disk usage ${max_disk_pct}% >= ${DISK_CRIT_THRESHOLD}%")
  elif (( max_disk_pct >= DISK_WARN_THRESHOLD )); then
    (( exit_code < 1 )) && exit_code=1
    warnings+=("[WARNING] Disk usage ${max_disk_pct}% >= ${DISK_WARN_THRESHOLD}%")
  fi

  local status="healthy"
  if (( exit_code == 2 )); then
    status="critical"
  elif (( exit_code == 1 )); then
    status="warning"
  fi

  rotate_logs

  local output=""
  if [[ "$OUTPUT_JSON" == true ]]; then
    local disk_json="" first=true
    for line in "${disk_lines[@]}"; do
      mount="${line%%|*}"
      pct="${line#*|}"
      avail="${pct#*|}"
      pct="${pct%%|*}"
      [[ "$first" == true ]] && first=false || disk_json+=","
      disk_json+="{\"mount\":\"$(json_escape "$mount")\",\"used_pct\":${pct},\"avail_kb\":${avail}}"
    done

    local proc_json="" p_pid p_cmd p_mem
    first=true
    for line in "${top_procs[@]}"; do
      p_pid="${line%%:*}"
      p_cmd="${line#*:}"
      p_mem="${p_cmd##*:}"
      p_cmd="${p_cmd%:*}"
      [[ "$first" == true ]] && first=false || proc_json+=","
      proc_json+="{\"pid\":${p_pid},\"command\":\"$(json_escape "$p_cmd")\",\"mem\":\"$(json_escape "$p_mem")\"}"
    done

    local warn_json=""
    first=true
    for line in "${warnings[@]}"; do
      [[ "$first" == true ]] && first=false || warn_json+=","
      warn_json+="\"$(json_escape "$line")\""
    done

    output="{\"timestamp\":\"${timestamp}\",\"status\":\"${status}\",\"cpu_pct\":${cpu_pct},\"mem_pct\":${mem_pct},\"max_disk_pct\":${max_disk_pct},\"load_average\":\"$(json_escape "$load_avg")\",\"disks\":[${disk_json}],\"top_processes\":[${proc_json}],\"warnings\":[${warn_json}]}"
  else
    local disk_summary=""
    for line in "${disk_lines[@]}"; do
      mount="${line%%|*}"
      pct="${line#*|}"
      pct="${pct%%|*}"
      disk_summary+=" ${mount}=${pct}%"
    done

    local proc_summary=""
    for line in "${top_procs[@]}"; do
      proc_summary+=" ${line}"
    done

    output="[${timestamp}] status=${status} cpu=${cpu_pct}% mem=${mem_pct}% max_disk=${max_disk_pct}% load=\"${load_avg}\" disks=[${disk_summary# }] top_mem=[${proc_summary# }]"
    if (( ${#warnings[@]} > 0 )); then
      for line in "${warnings[@]}"; do
        output+=$'\n'"${line}"
      done
    fi
  fi

  mkdir -p "$(dirname "$LOG_FILE")"
  printf '%s\n' "$output" >> "$LOG_FILE"
  printf '%s\n' "$output"

  exit "$exit_code"
}

main
