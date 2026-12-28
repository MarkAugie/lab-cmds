#!/bin/bash
# nv.sh - read-only commands for a rented NVIDIA GPU machine.
# Changes nothing. Light enough to run during a benchmark.
# Usage: bash nv.sh [command]     No command shows the menu.
# Ctrl+C leaves a live view. It doesn't stop the benchmark.

q() { nvidia-smi --query-gpu="$1" --format=csv; }
need() { command -v "$1" >/dev/null || { echo "$1 not found on this machine."; exit 1; }; }
dk() { if docker info >/dev/null 2>&1; then docker "$@"; else sudo docker "$@"; fi; }
# The slowdown fields were renamed in newer drivers.
reasons() {
  if nvidia-smi --help-query-gpu 2>/dev/null | grep -q clocks_event_reasons; then
    echo clocks_event_reasons; else echo clocks_throttle_reasons; fi
}

case "${1:-menu}" in
gpu)    need nvidia-smi; watch -n 2 nvidia-smi ;;
heat)   need nvidia-smi   # one line per GPU every 2 seconds
        nvidia-smi --query-gpu=timestamp,index,temperature.gpu,power.draw,clocks.sm,utilization.gpu,memory.used --format=csv -l 2 ;;
limits) need nvidia-smi   # GPU T.Limit Temp is live: degrees left. The others are fixed limits.
        nvidia-smi -q -d TEMPERATURE ;;
why)    need nvidia-smi; r=$(reasons)
        q "index,temperature.gpu,$r.hw_thermal_slowdown,$r.sw_thermal_slowdown,$r.sw_power_cap,$r.hw_power_brake_slowdown" ;;
errors) need nvidia-smi
        q index,ecc.errors.uncorrected.volatile.total,ecc.errors.corrected.volatile.total,pcie.link.gen.current,pcie.link.width.current
        nvidia-smi -q -d ROW_REMAPPER 2>/dev/null | grep -E '^GPU|Error|Pending|Failure'
        echo "== NVIDIA errors in the kernel log (Xid)"
        sudo dmesg 2>/dev/null | grep -i xid | tail -20 || true ;;
links)  need nvidia-smi; nvidia-smi topo -m; nvidia-smi nvlink --status 2>/dev/null
        nvidia-smi -q | grep -A3 'Fabric' ;;
box)    echo "OS:      $(. /etc/os-release; echo "$PRETTY_NAME")"
        echo "Kernel:  $(uname -r)"
        echo "CPU:     $(lscpu | sed -n 's/^Model name: *//p' | head -1)  ($(nproc) threads)"
        echo "Machine: $(sudo dmidecode -s system-manufacturer 2>/dev/null) $(sudo dmidecode -s system-product-name 2>/dev/null)"
        echo "Uptime: $(uptime)"
        free -h; df -h /; lsmod | grep '^nvidia'
        command -v nvidia-smi >/dev/null && q index,name,driver_version,vbios_version,memory.total ;;
log)    tail -n 40 -f ~/vllm-bench/run.log ;;
vllm)   need docker; dk logs -f --tail 20 vllm-bench ;;
docker) need docker; dk ps -a ;;
top)    top ;;
*)      cat <<'M'
Usage: bash nv.sh COMMAND

  gpu      nvidia-smi, refreshed every 2 seconds
  heat     temperature, watts, clock: a new line every 2 seconds
  limits   degrees left before each GPU slows down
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
esac
