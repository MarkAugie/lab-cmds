#!/bin/bash
# nv.sh - read-only commands for a rented NVIDIA GPU machine.
# Changes nothing and saves nothing. Light enough to run during a benchmark.
# Usage: bash nv.sh [command]     No command shows the menu.
# Ctrl+C leaves a live view. It doesn't stop the benchmark.

need() { command -v "$1" >/dev/null || { echo "$1 not found on this machine."; exit 1; }; }
# sudo -n never stops to ask for a password. It just fails, and the command says so.
dk() { if docker info >/dev/null 2>&1; then docker "$@"; else sudo -n docker "$@" || echo "Could not run docker (it needs sudo without a password here)."; fi; }

# One unknown field name makes nvidia-smi refuse the whole query, and the names
# differ between driver versions. So ask this driver which names it knows and
# query only those. A field it doesn't know is left out and named.
FIELDS=""
known() { [ -n "$FIELDS" ] || FIELDS=$(nvidia-smi --help-query-gpu 2>/dev/null); [ -z "$FIELDS" ] || grep -qF "\"$1\"" <<<"$FIELDS"; }
q() {   # q field field ...
  local f list="" skipped=""
  for f in "$@"; do if known "$f"; then list+="${list:+,}$f"; else skipped+=" $f"; fi; done
  [ -z "$skipped" ] || echo "(this driver doesn't have:$skipped)"
  [ -z "$list" ] || nvidia-smi --query-gpu="$list" --format=csv "${LOOP[@]}"
}
LOOP=()
# The slowdown fields were renamed in newer drivers.
reasons() { if known clocks_event_reasons.hw_slowdown; then r=clocks_event_reasons; else r=clocks_throttle_reasons; fi; }
# The kernel log: plain dmesg where that's allowed, else with sudo.
klog() { dmesg 2>/dev/null || sudo -n dmesg 2>/dev/null; }
dmi() { cat "/sys/class/dmi/id/$1" 2>/dev/null || echo unknown; }

case "${1:-menu}" in
gpu)    need nvidia-smi; need watch
        watch -t -n 2 nvidia-smi ;;      # -t: no title line, so no hostname in a screenshot
heat)   need nvidia-smi; LOOP=(-l 2)     # one line per GPU every 2 seconds
        q timestamp index temperature.gpu power.draw clocks.current.sm utilization.gpu memory.used ;;
limits) need nvidia-smi
        nvidia-smi -q -d TEMPERATURE
        echo
        echo "GPU Current Temp is live. On newer cards, GPU T.Limit Temp is also live:"
        echo "the degrees left before the card slows down. The other lines are fixed limits."
        echo "No T.Limit line? Compare Current Temp with Slowdown Temp instead." ;;
why)    need nvidia-smi; reasons
        q index temperature.gpu "$r.hw_slowdown" "$r.hw_thermal_slowdown" "$r.sw_thermal_slowdown" "$r.sw_power_cap" "$r.hw_power_brake_slowdown" ;;
errors) need nvidia-smi
        q index ecc.errors.uncorrected.volatile.total ecc.errors.corrected.volatile.total pcie.link.gen.current pcie.link.width.current
        echo "== Memory repair (row remapping, or retired pages on older cards)"
        rows=$(nvidia-smi -q -d ROW_REMAPPER 2>/dev/null | grep -E 'Error|Pending|Failure')
        [ -n "$rows" ] || rows=$(nvidia-smi -q -d PAGE_RETIREMENT 2>/dev/null | grep -E 'Bit ECC|Pending')
        if [ -n "$rows" ]; then echo "$rows"; else echo "Not reported by this driver or card."; fi
        echo "== NVIDIA errors in the kernel log (Xid)"
        if log=$(klog); then
          xid=$(grep 'NVRM: Xid' <<<"$log" | tail -20)
          if [ -n "$xid" ]; then echo "$xid"; else echo "None found."; fi
        else echo "Could not read the kernel log (it needs sudo without a password here). This is NOT an all-clear."; fi ;;
links)  need nvidia-smi
        echo "== How the GPUs and CPUs connect"
        nvidia-smi topo -m
        echo "== NVLink"
        nvidia-smi nvlink --status 2>/dev/null | grep . || echo "No NVLink reported."
        echo "== Fabric"
        nvidia-smi -q | grep -A3 'Fabric' || echo "No fabric section. Normal on older drivers and on cards without NVSwitch." ;;
box)    echo "OS:      $(. /etc/os-release 2>/dev/null; echo "${PRETTY_NAME:-unknown}")"
        echo "Kernel:  $(uname -r)"
        echo "CPU:     $(lscpu 2>/dev/null | sed -n 's/^Model name: *//p' | sed -n 1p)  ($(nproc) threads)"
        echo "Machine: $(dmi sys_vendor) $(dmi product_name)"
        echo "Uptime: $(uptime)"
        free -h; df -h /
        echo "== NVIDIA kernel modules"
        lsmod 2>/dev/null | grep '^nvidia' || echo "None loaded (or lsmod is missing)."
        if command -v nvidia-smi >/dev/null; then q index name driver_version vbios_version memory.total; else echo "nvidia-smi not found on this machine."; fi ;;
log)    if [ -f ~/vllm-bench/run.log ]; then tail -n 40 -f ~/vllm-bench/run.log
        else echo "No ~/vllm-bench/run.log here. This command is for machines started by vLLM Bench's lambda.sh."; fi ;;
vllm)   need docker; dk logs -f --tail 20 vllm-bench ;;
docker) need docker; dk ps -a ;;
top)    top -s ;;                        # -s: secure mode, so a slip of the finger can't kill or renice anything
menu|help|-h|--help) cat <<'M'
Usage: bash nv.sh COMMAND

  gpu      nvidia-smi, refreshed every 2 seconds
  heat     temperature, watts, clock: a new line every 2 seconds
  limits   temperature limits, and how close each GPU is
  why      is it slowing down, and is it heat or power?
  errors   memory errors, PCIe link, Xid errors
  links    how the GPUs connect, NVLink, fabric state
  box      OS, kernel, CPU, memory, disk, driver
  log      the benchmark's progress        (vLLM Bench only)
  vllm     vLLM's live speed               (vLLM Bench only)
  docker   containers on this machine
  top      CPU and memory use

Ctrl+C leaves a live view. The benchmark keeps running.
M
        ;;
*)      echo "Unknown command: $1"; echo "Run it with no command to see the menu."; exit 2 ;;
esac
