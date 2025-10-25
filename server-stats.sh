#!/usr/bin/env bash
# server-stats.sh
# Purpose: show basic server performance stats:
#  - total CPU usage (instantaneous, measured over a short interval)
#  - memory usage (free vs used + percentage)
#  - disk usage (free vs used + percentage)
#  - top 5 processes by CPU
#  - top 5 processes by memory
#  - stretch: uptime, load avg, OS release, logged-in users

set -u
# set -e  # Uncomment if you want script to exit on first command error

# --- helper: human-readable header ---
print_header() {
  echo
  echo "=============================="
  echo "$1"
  echo "=============================="
}

# --- CPU usage: read /proc/stat twice and compute percent busy ---
get_cpu_usage() {
  # Reads the first "cpu" line from /proc/stat which contains cumulative counts
  # fields: user nice system idle iowait irq softirq steal guest guest_nice
  # We'll compute (1 - idle_delta/total_delta) * 100
  read -r cpu_line < /proc/stat
  # Extract fields (ignore the literal "cpu")
  # cpu  3357 0 4313 1362393 ...
  cpu_vals1=($cpu_line)
  # Sum all numeric fields after the first token
  total1=0
  for ((i=1; i<${#cpu_vals1[@]}; i++)); do
    total1=$(( total1 + cpu_vals1[i] ))
  done
  idle1=${cpu_vals1[4]}  # idle is the 5th token (index 4)

  # short sleep to get a delta
  sleep 0.5

  read -r cpu_line < /proc/stat
  cpu_vals2=($cpu_line)
  total2=0
  for ((i=1; i<${#cpu_vals2[@]}; i++)); do
    total2=$(( total2 + cpu_vals2[i] ))
  done
  idle2=${cpu_vals2[4]}

  # compute deltas
  total_diff=$(( total2 - total1 ))
  idle_diff=$(( idle2 - idle1 ))

  # Avoid division by zero
  if [ "$total_diff" -eq 0 ]; then
    echo "CPU Usage: calculation error (no time diff)"
    return
  fi

  # Calculate usage percentage with awk for floating points
  cpu_usage=$(awk -v t="$total_diff" -v i="$idle_diff" 'BEGIN { printf "%.2f", (1 - (i/t)) * 100 }')
  echo "$cpu_usage"
}

# --- Memory usage using /proc/meminfo (preferred) ---
get_mem_usage() {
  # We use MemTotal and MemAvailable (MemAvailable is better than MemFree)
  mem_total_kb=$(awk '/^MemTotal:/ {print $2}' /proc/meminfo)
  mem_available_kb=$(awk '/^MemAvailable:/ {print $2}' /proc/meminfo)

  if [ -z "$mem_total_kb" ] || [ -z "$mem_available_kb" ]; then
    echo "Memory: could not read /proc/meminfo"
    return
  fi

  mem_used_kb=$(( mem_total_kb - mem_available_kb ))
  # convert to MB with awk for nicer format
  mem_total_mb=$(awk -v k="$mem_total_kb" 'BEGIN { printf "%.2f", k/1024 }')
  mem_used_mb=$(awk -v k="$mem_used_kb" 'BEGIN { printf "%.2f", k/1024 }')
  mem_pct=$(awk -v used="$mem_used_kb" -v total="$mem_total_kb" 'BEGIN { printf "%.2f", (used/total)*100 }')

  echo "${mem_used_mb}MB / ${mem_total_mb}MB (${mem_pct}%)"
}

# --- Disk usage: use df; aggregate with --total if available ---
get_disk_usage() {
  # Prefer df --total if supported; fall back to root-only
  if df --total >/dev/null 2>&1; then
    # Show summary line for all filesystems (excluding tmpfs/devtmpfs may show separately)
    # We'll pick the 'total' line
    total_line=$(df -h --total | awk 'END{print}')
    # fields: Filesystem Size Used Avail Use% Mounted_on
    # Print Numbers: Used, Size, Use%
    used=$(echo "$total_line" | awk '{print $3}')
    size=$(echo "$total_line" | awk '{print $2}')
    pct=$(echo "$total_line" | awk '{print $5}')
    echo "${used} / ${size} (${pct})"
  else
    # Fallback: show root filesystem
    root_line=$(df -h / | awk 'END{print}')
    used=$(echo "$root_line" | awk '{print $3}')
    size=$(echo "$root_line" | awk '{print $2}')
    pct=$(echo "$root_line" | awk '{print $5}')
    echo "${used} / ${size} (${pct}) (root fs)"
  fi
}

# --- Top processes by CPU and memory ---
top_proc_cpu() {
  # Header
  echo "PID   %CPU  %MEM  RSS(kB)  CMD"
  # ps output sorted by -%cpu; show top 5
  # Using ps -eo to be portable; rss in KB
  ps -eo pid,%cpu,%mem,rss,cmd --sort=-%cpu | awk 'NR==1{next} NR<=6{printf "%-5s %-5s %-5s %-8s %s\n",$1,$2,$3,$4,$5}'
}

top_proc_mem() {
  echo "PID   %MEM  %CPU  RSS(kB)  CMD"
  ps -eo pid,%mem,%cpu,rss,cmd --sort=-%mem | awk 'NR==1{next} NR<=6{printf "%-5s %-5s %-5s %-8s %s\n",$1,$2,$3,$4,$5}'
}

# --- Stretch info: uptime, load avg, os version, logged-in users ---
get_stretch_info() {
  # uptime and load average
  uptime_info=$(uptime -p 2>/dev/null || echo "uptime not available")
  load_avg=$(awk '{print $1 " " $2 " " $3}' /proc/loadavg 2>/dev/null || echo "loadavg not available")

  # OS info (try /etc/os-release)
  if [ -f /etc/os-release ]; then
    . /etc/os-release
    os="${PRETTY_NAME:-$NAME $VERSION}"
  else
    os=$(uname -srv)
  fi

  users_logged=$(who | wc -l)

  echo "OS: $os"
  echo "Uptime: $uptime_info"
  echo "Load average (1m 5m 15m): $load_avg"
  echo "Logged in users: $users_logged"
}

# ---- MAIN ----

print_header "SERVER PERFORMANCE STATS - $(date '+%Y-%m-%d %H:%M:%S')"

# CPU
print_header "CPU Usage"
cpu_usage=$(get_cpu_usage)
echo "Total CPU usage (approx): ${cpu_usage}%"

# Memory
print_header "Memory Usage"
mem_usage=$(get_mem_usage)
echo "Memory used: $mem_usage"

# Disk
print_header "Disk Usage"
disk_usage=$(get_disk_usage)
echo "Disk usage: $disk_usage"

# Top processes
print_header "Top 5 processes by CPU"
top_proc_cpu

print_header "Top 5 processes by Memory"
top_proc_mem

# Stretch
print_header "Additional Info"
get_stretch_info

echo
