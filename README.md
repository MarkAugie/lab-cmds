# lab-cmds

Small scripts to pull onto lab machines with `git clone` / `git pull`.
**All of them are read-only:** they change nothing on the system and only
write reports into `~/baseline`.

Keep this repo public-safe: commands only. No hostnames, IP addresses,
logs, or output from work machines.

| Script | What it does |
|---|---|
| `gpu-check.sh [label]` | Link speed and PCIe error count per GPU slot, errors in the kernel log, GPU temperature and fan (3 reads). Run it before and after every change. |
| `gpu-inventory.sh` | Snapshot for tickets: board, BIOS, OS, kernel, driver, firmware, which card is in which physical slot, current and max link. |
| `gpu-compare.sh OLD NEW` | Compares two `gpu-check.sh` reports and marks what changed. |
| `gpu-power.sh [seconds]` | Average power draw of each GPU over a few seconds (default 2). Spots a card that is not idling. |

## NVIDIA machines (rented cloud GPUs)

`lambda/nv.sh` is a menu of read-only commands: live GPU view, heat, slowdown
reasons, errors, links, machine details, benchmark logs. It saves nothing.
It only asks questions (`nvidia-smi` queries, `docker ps` and `docker logs`,
the kernel log). Where it needs sudo it uses `sudo -n`, which never stops to ask
for a password; a command that can't read something says so instead of showing
nothing. The one trace it leaves is sudo's own line in the system's auth log.
The scripts above are for Intel Arc cards and won't find an NVIDIA GPU.

```bash
git clone --depth 1 https://github.com/MarkAugie/lab-cmds.git ~/lab-cmds
alias nv='bash ~/lab-cmds/lambda/nv.sh'
nv          # the menu
nv heat
```

## Use

```bash
git clone https://github.com/MarkAugie/lab-cmds.git ~/lab-cmds   # once
cd ~/lab-cmds && git pull                                         # each time
less gpu-check.sh                                                 # read first
bash gpu-check.sh morning
```

Notes for Intel Arc Pro B-series cards: each card has a small PCIe switch on
board. Only the card port facing the slot (`8086:e2ff`) shows the real link
speed; the GPU itself always reports 2.5 GT/s x1. Error counts reset at reboot.
Run the scripts as yourself, not with `sudo bash`; they ask for sudo when needed.
