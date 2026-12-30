#!/bin/bash
# Power off the discrete AMD GPU once it is idle and the display is on the Intel GPU.
# Run at boot by dgpu-poweroff.service. Whenever something looks wrong, it leaves the GPU on.
set -uo pipefail

SWITCH=/sys/kernel/debug/vgaswitcheroo/switch
DRI_BY_PATH=/dev/dri/by-path
READY_TIMEOUT=20    # seconds to wait for both GPU drivers
IDLE_TIMEOUT=5      # seconds to wait for programs to let go of the AMD GPU

skip() {
    echo "Leaving the AMD GPU on: $1"
    exit 0
}

# line for one GPU, e.g. "0:DIS: :Pwr:0000:01:00.0" (not the DIS-Audio line)
gpu_line() {
    grep -E "^[0-9]+:$1:" "$SWITCH" 2>/dev/null
}

# names of programs using the AMD GPU, ignoring systemd, which only holds it for others
gpu_users() {
    local pid name
    for pid in $(fuser "$DRI_BY_PATH/pci-$DIS_PCI-card" "$DRI_BY_PATH/pci-$DIS_PCI-render" 2>/dev/null); do
        name="$(cat "/proc/$pid/comm" 2>/dev/null)" || continue
        case "$name" in
            systemd|systemd-logind) ;;
            *) echo "$name" ;;
        esac
    done | sort -u | tr '\n' ' '
}

# let udev finish loading drivers
udevadm settle --timeout="$READY_TIMEOUT" || skip "udev was still busy after ${READY_TIMEOUT}s"

# The switch file can appear while radeon is still starting. The device links
# only appear once the driver has registered, so wait for those as well.
ready=0
for (( i = 0; i < READY_TIMEOUT; i++ )); do
    dis="$(gpu_line DIS)"
    igd="$(gpu_line IGD)"
    if [[ -n "$dis" && -n "$igd" ]]; then
        DIS_PCI="$(cut -d: -f5- <<< "$dis")"
        IGD_PCI="$(cut -d: -f5- <<< "$igd")"
        if [[ -e "$DRI_BY_PATH/pci-$DIS_PCI-card" && -e "$DRI_BY_PATH/pci-$DIS_PCI-render" \
           && -e "$DRI_BY_PATH/pci-$IGD_PCI-card" ]]; then
            ready=1
            break
        fi
    fi
    sleep 1
done
(( ready )) || skip "both GPUs were not ready after ${READY_TIMEOUT}s"

# let the driver finish its last setup steps, then read the state again
sleep 1
dis="$(gpu_line DIS)"
igd="$(gpu_line IGD)"

[[ "$igd" == *:IGD:+:Pwr:* ]] || skip "the display is not on the Intel GPU ($igd)"
case "$dis" in
    *:DIS:\ :Pwr:*) ;;
    *:DIS:\ :Off:*) echo "The AMD GPU is already off"; exit 0 ;;
    *) skip "unexpected state ($dis)" ;;
esac

for (( i = 0; i < IDLE_TIMEOUT; i++ )); do
    users="$(gpu_users)"
    [[ -z "$users" ]] && break
    sleep 1
done
[[ -z "$users" ]] || skip "in use by: $users"

echo OFF > "$SWITCH"

if [[ "$(gpu_line DIS)" == *:DIS:\ :Off:* ]]; then
    echo "The AMD GPU is off"
else
    echo "The AMD GPU did not turn off: $(gpu_line DIS)"
    exit 1
fi
