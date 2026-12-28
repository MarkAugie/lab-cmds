#!/bin/bash
# nv.sh - read-only commands for a rented NVIDIA GPU machine.
# Changes nothing and saves nothing. Light enough to run during a benchmark.
# Usage: bash nv.sh [command]     No command shows the menu.
# Ctrl+C leaves a live view. It doesn't stop the benchmark.

need() { command -v "$1" >/dev/null || { echo "$1 not found on this machine."; exit 1; }; }
# sudo -n never stops to ask for a password. It just fails, and the command says so.
dk() {
  if docker info >/dev/null 2>&1; then docker "$@"
  elif sudo -n true 2>/dev/null; then sudo -n docker "$@"
  else echo "Could not run docker as this user, and sudo wants a password."; return 1; fi
}

# One unknown field name makes nvidia-smi refuse the whole query, and the names
# differ between driver versions. So ask this driver which names it knows and
# query only those. A field it doesn't know is left out and named.
# If the driver gives no usable list, nothing is left out: nvidia-smi then reports any problem itself.
# (printf into a pipe, not <<<: a here-string can write a temp file, and this script saves nothing.)
FIELDS=""; ASKED=""
known() {
  if [ -z "$ASKED" ]; then ASKED=1; FIELDS=$(nvidia-smi --help-query-gpu 2>/dev/null)
    printf '%s\n' "$FIELDS" | grep -qF '"index"' || FIELDS=""; fi
  [ -z "$FIELDS" ] || printf '%s\n' "$FIELDS" | grep -qF "\"$1\""
}
q() {   # q field field ...
  local f list="" skipped=""
  for f in "$@"; do if known "$f"; then list+="${list:+,}$f"; else skipped+=" $f"; fi; done
  [ -z "$skipped" ] || echo "(this driver doesn't have:$skipped)"
  [ -z "$list" ] || nvidia-smi --query-gpu="$list" --format=csv "${LOOP[@]}"
}
LOOP=()
# The slowdown fields were renamed in newer drivers.
reasons() {
  r=clocks_throttle_reasons; known index
  if [ -n "$FIELDS" ]; then if known clocks_event_reasons.hw_slowdown; then r=clocks_event_reasons; fi
  elif nvidia-smi --query-gpu=clocks_event_reasons.hw_slowdown --format=csv,noheader >/dev/null 2>&1; then r=clocks_event_reasons; fi
}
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
        echo "Lines with Current are live readings. On newer cards, GPU T.Limit Temp is also live:"
        echo "the degrees left before the card slows down. Shutdown, Slowdown, Max Operating"
        echo "and Target are fixed limits. No T.Limit line? Compare GPU Current Temp with"
        echo "GPU Slowdown Temp instead." ;;
why)    need nvidia-smi; reasons
        q index temperature.gpu "$r.hw_slowdown" "$r.hw_thermal_slowdown" "$r.sw_thermal_slowdown" "$r.sw_power_cap" "$r.hw_power_brake_slowdown" ;;
errors) need nvidia-smi
        q index ecc.errors.uncorrected.volatile.total ecc.errors.corrected.volatile.total pcie.link.gen.current pcie.link.width.current
        echo "== Memory repair (row remapping, or retired pages on older cards)"
        # the "GPU ..." lines are kept so each count has its card's name above it
        rows=$(nvidia-smi -q -d ROW_REMAPPER 2>/dev/null | grep -E '^GPU |Error|Pending|Failure')
        printf '%s\n' "$rows" | grep -qE 'Error|Pending|Failure' ||
          rows=$(nvidia-smi -q -d PAGE_RETIREMENT 2>/dev/null | grep -E '^GPU |Bit ECC|Pending')
        if printf '%s\n' "$rows" | grep -qE 'Error|Pending|Failure|Bit ECC'; then echo "$rows"; else echo "Not reported by this driver or card."; fi
        echo "== NVIDIA errors in the kernel log (Xid, and SXid from NVLink switches)"
        # the exit status is klog's own: did the log get read at all?
        if xid=$(klog | grep -E 'NVRM: Xid|SXid' | tail -20; exit "${PIPESTATUS[0]}"); then
          if [ -n "$xid" ]; then echo "$xid"; else echo "None found in the current kernel log."; fi
        else echo "Could not read the kernel log (tried dmesg and sudo -n dmesg). This is NOT an all-clear."; exit 1; fi ;;
links)  need nvidia-smi
        echo "== How the GPUs and CPUs connect"
        nvidia-smi topo -m
        echo "== NVLink"
        nvidia-smi nvlink --status 2>/dev/null | grep . || echo "No NVLink reported."
        echo "== Fabric"
        # each card's "GPU ..." line, its Fabric heading, and only the State, Status and CliqueId lines under it
        nvidia-smi -q | awk '/^GPU /{g=$0} /^ +Fabric *$/{print g; print; f=1; next} f&&/^ +(State|Status|CliqueId) /{print; next} {f=0}' | grep . ||
          echo "No fabric section reported. Normal on older drivers and on cards without NVSwitch." ;;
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
top)    need top; top -s ;;              # -s: secure mode, so a slip of the finger can't kill or renice anything
menu|help|-h|--help)   # printf, not a here-document: older bash writes those to a temp file
        printf '%s\n' \
        "Usage: bash nv.sh COMMAND" \
        "" \
        "  gpu      nvidia-smi, refreshed every 2 seconds" \
        "  heat     temperature, watts, clock: a new line every 2 seconds" \
        "  limits   temperature limits, and how close each GPU is" \
        "  why      is it slowing down, and is it heat or power?" \
        "  errors   memory errors, PCIe link, Xid errors" \
        "  links    how the GPUs connect, NVLink, fabric state" \
        "  box      OS, kernel, CPU, memory, disk, driver" \
        "  log      the benchmark's progress        (vLLM Bench only)" \
        "  vllm     vLLM's live speed               (vLLM Bench only)" \
        "  docker   containers on this machine" \
        "  top      CPU and memory use" \
        "" \
        "Ctrl+C leaves a live view. The benchmark keeps running." ;;
*)      echo "Unknown command: $1"; echo "Run it with no command to see the menu."; exit 2 ;;
esac
