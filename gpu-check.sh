#!/bin/bash
# gpu-check.sh - read-only check of Arc Pro GPU links,
# PCIe errors and cooling. Changes nothing.
# Usage: ./gpu-check.sh [label]    e.g. ./gpu-check.sh morning
# Saves a report in ~/baseline. Compare two with gpu-compare.sh.

label=${1:-check}
label=${label//[^A-Za-z0-9_-]/_}
out=~/baseline/$(hostname)-$label-$(date +%Y%m%d-%H%M%S).txt
mkdir -p ~/baseline
S=/sys/bus/pci
[ "$EUID" -eq 0 ] && echo "Note: running as root, so the report goes to /root/baseline. Run it without sudo."
sudo -v || exit 1

rd() { cat "$1" 2>/dev/null || echo "?"; }
fans() { local f=$(rd $1/fan1_input); [ -r $1/fan2_input ] && f="$f/$(rd $1/fan2_input)"; echo "$f"; }
c2() { local v; v=$(cat "$1" 2>/dev/null) && echo "$((v/1000))C" || echo "?"; }

# Physical slot names from the BIOS, keyed by the slot's PCI address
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

{
for t in lspci dmidecode journalctl; do
  command -v $t >/dev/null || echo "Missing tool: $t (report will be incomplete)"
done
echo "== $(hostname)   $(date '+%a %b %d %H:%M')"
echo "Booted: $(uptime -s)   BIOS: $(sudo dmidecode -s bios-version 2>/dev/null)"

echo
echo "== Link speed and error count per card"
cards=$(lspci -Dn -d 8086:e2ff 2>/dev/null | cut -d' ' -f1)
[ -n "$cards" ] || echo "No Arc card ports (8086:e2ff) found. Check that every card is seen!"
for d in $cards; do
  p=$S/devices/$d
  u=$(dirname "$(readlink -f $p)")
  c=$(awk '/TOTAL/{print $2}' $p/aer_dev_correctable 2>/dev/null)
  h=$(awk '/TOTAL/{print $2}' $u/aer_dev_correctable 2>/dev/null)
  spd=$(rd $p/current_link_speed)
  printf '%-16s %s  %-4s GT/s x%-2s  card err %-5s host err %s\n' \
    "$(slot_of $p)" "$d" "${spd%% *}" "$(rd $p/current_link_width)" \
    "${c:-?}" "${h:-?}"
done

echo
echo "== PCIe errors in kernel log since boot"
log=$(sudo journalctl -k -b 2>/dev/null)
echo "Total: $(grep -cE 'aer_cor_status|severity=Correctable' <<<"$log")"
grep -oE 'device_id: [0-9a-f]{4}:[0-9a-f]{2}:[0-9a-f]{2}\.[0-9]' <<<"$log" \
  | sort | uniq -c

echo
echo "== GPU temperature and fan (3 reads, 10 s apart)"
for n in 1 2 3; do
  for h in /sys/class/hwmon/hwmon*; do
    [ "$(rd $h/name)" = xe ] || continue
    printf '%-16s %s  gpu %-4s mem %-4s fan %s rpm\n' \
      "$(slot_of $h/device)" "$(basename "$(readlink -f $h/device)")" \
      "$(c2 $h/temp2_input)" "$(c2 $h/temp3_input)" "$(fans $h)"
  done
  [ $n -lt 3 ] && { echo; sleep 10; }
done
} 2>&1 | tee "$out"

echo
echo "Saved to $out"
