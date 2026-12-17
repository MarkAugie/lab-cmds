#!/bin/bash
# gpu-check.sh - read-only check of Arc Pro GPU links,
# PCIe errors and cooling. Changes nothing.
# Usage: ./gpu-check.sh [label]    e.g. ./gpu-check.sh morning

label=${1:-check}
out=~/baseline/$(hostname)-$label-$(date +%m%d-%H%M).txt
mkdir -p ~/baseline
S=/sys/bus/pci
sudo -v || exit 1

rd() { cat "$1" 2>/dev/null || echo "?"; }
c2() { v=$(cat "$1" 2>/dev/null) && echo "$((v/1000))C" || echo "?"; }

{
echo "== $(hostname)   $(date '+%a %b %d %H:%M')"
echo "Booted: $(uptime -s)   BIOS: $(sudo dmidecode -s bios-version)"

echo
echo "== Link speed and error count per card"
for d in $(lspci -Dn -d 8086:e2ff | cut -d' ' -f1); do
  p=$S/devices/$d
  u=$(dirname "$(readlink -f $p)")
  c=$(awk '/TOTAL/{print $2}' $p/aer_dev_correctable 2>/dev/null)
  h=$(awk '/TOTAL/{print $2}' $u/aer_dev_correctable 2>/dev/null)
  echo "$d  $(rd $p/current_link_speed) x$(rd $p/current_link_width)" \
       "| card err ${c:-?} | host err ${h:-?}"
done

echo
echo "== PCIe errors in kernel log since boot"
log=$(sudo journalctl -k -b)
echo "Total: $(grep -c aer_cor_status <<<"$log")"
grep -oE 'device_id: [0-9a-f]{4}:[0-9a-f]{2}:[0-9a-f]{2}\.[0-9]' <<<"$log" \
  | sort | uniq -c

echo
echo "== GPU temperature and fan (3 reads, 10 s apart)"
for n in 1 2 3; do
  for h in /sys/class/hwmon/hwmon*; do
    [ "$(rd $h/name)" = xe ] || continue
    echo "$(basename "$(readlink -f $h/device)")" \
         " gpu $(c2 $h/temp2_input)  mem $(c2 $h/temp3_input)" \
         " fan $(rd $h/fan1_input) rpm"
  done
  [ $n -lt 3 ] && { echo; sleep 10; }
done
} 2>&1 | tee "$out"

echo
echo "Saved to $out"
