#!/bin/bash
# gpu-power.sh - read-only: average power draw of each Arc GPU
# over a few seconds, from the xe driver's energy counter.
# Usage: ./gpu-power.sh [seconds]     (default 2)

secs=${1:-2}
[[ $secs =~ ^[0-9]+$ ]] && [ "$secs" -gt 0 ] || secs=2

declare -A SLOT
while read -r a n; do SLOT[$a]=${n// /_}; done < <(
  sudo dmidecode -t slot 2>/dev/null |
  awk -F': ' '/Designation/{n=$2} /Bus Address/{print $2, n}')
slot_of() {
  local c
  for c in $(readlink -f "$1" | tr / ' '); do
    [ -n "${SLOT[$c]}" ] && { echo "${SLOT[$c]}"; return; }
  done
  echo "?"
}

found=0
declare -A E1
for h in /sys/class/hwmon/hwmon*; do
  [ "$(cat $h/name 2>/dev/null)" = xe ] || continue
  found=1
  E1[$h]=$(cat $h/energy1_input 2>/dev/null)
done
[ $found -eq 1 ] || { echo "No xe GPUs found."; exit 1; }

sleep "$secs"
echo "Average power over $secs s:"
for h in "${!E1[@]}"; do
  e2=$(cat $h/energy1_input 2>/dev/null)
  if [ -n "${E1[$h]}" ] && [ -n "$e2" ]; then
    w=$(( (e2 - ${E1[$h]}) / (secs * 1000000) ))
  else
    w="?"
  fi
  printf '%-16s %s  %s W\n' "$(slot_of $h/device)" \
    "$(basename "$(readlink -f $h/device)")" "$w"
done | sort -k2
