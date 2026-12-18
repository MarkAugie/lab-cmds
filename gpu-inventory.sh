#!/bin/bash
# gpu-inventory.sh - read-only snapshot of a GPU server for
# tickets: board, BIOS, OS, driver, firmware, and which card
# is in which physical slot. Changes nothing.
# Usage: ./gpu-inventory.sh     Saves a report in ~/baseline.

out=~/baseline/$(hostname)-inventory-$(date +%Y%m%d-%H%M%S).txt
mkdir -p ~/baseline
S=/sys/bus/pci
[ "$EUID" -eq 0 ] && echo "Note: running as root, so the report goes to /root/baseline. Run it without sudo."
sudo -v || exit 1

rd() { cat "$1" 2>/dev/null || echo "?"; }
dmi() { sudo dmidecode -s "$1" 2>/dev/null | head -1; }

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
echo
echo "== System"
echo "Board:     $(dmi baseboard-manufacturer) $(dmi baseboard-product-name)"
echo "BIOS:      $(dmi bios-version) ($(dmi bios-release-date))"
echo "CPU:       $(dmi processor-version)"
echo "Memory:    $(free -g | awk '/Mem:/{print $2" GB"}')"
echo "OS:        $(. /etc/os-release 2>/dev/null; echo "$PRETTY_NAME")"
echo "Kernel:    $(uname -r)"
echo "Booted:    $(uptime -s)"
echo "Firmware:  linux-firmware $(dpkg-query -W -f='${Version}' linux-firmware 2>/dev/null || echo "?")"
echo "xe driver: $([ -d /sys/module/xe ] && echo loaded || echo NOT loaded)"
echo "xpu-smi:   $(command -v xpu-smi || echo not installed)"

echo
echo "== Slots (from BIOS)"
sudo dmidecode -t slot 2>/dev/null |
  awk -F': ' '/Designation/{n=$2} /Current Usage/{u=$2}
              /Bus Address/{gsub(/ /,"_",n); printf "%-16s %-14s %s\n", n, $2, u}'

echo
echo "== GPU cards"
printf '%-16s %-14s %-14s %-20s %s\n' SLOT CARD-PORT GPU "LINK NOW" "LINK MAX"
cards=$(lspci -Dn -d 8086:e2ff 2>/dev/null | cut -d' ' -f1)
[ -n "$cards" ] || echo "No Arc card ports (8086:e2ff) found. Check that every card is seen!"
for d in $cards; do
  p=$S/devices/$d
  g=$(for x in /sys/class/drm/card[0-9]*; do readlink -f $x/device; done 2>/dev/null |
      grep "/$d/" | head -1 | xargs -r basename)
  now="$(rd $p/current_link_speed | cut -d' ' -f1-2) x$(rd $p/current_link_width)"
  max="$(rd $p/max_link_speed | cut -d' ' -f1-2) x$(rd $p/max_link_width)"
  printf '%-16s %-14s %-14s %-20s %s\n' "$(slot_of $p)" "$d" "${g:-?}" "$now" "$max"
done

echo
echo "== GPU firmware loaded at boot (from kernel log)"
sudo journalctl -k -b 2>/dev/null |
  grep -iE 'xe .*(guc|huc|gsc|firmware).*(version|ver )' | sed 's/^.*kernel: //' |
  sort -u | head -20
command -v xpu-smi >/dev/null && { echo; echo "== xpu-smi discovery"; xpu-smi discovery; }
} 2>&1 | tee "$out"

echo
echo "Saved to $out"
