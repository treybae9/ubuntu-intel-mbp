set -Eeuo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"

UBUNTU_VER=""
KERNEL_VER=""

get_versions() {
    echo "[ INFO ]  Getting Ubuntu and kernel versions..."
    # get installed kernel and ubuntu versions
    UBUNTU_VER="$(. "/etc/os-release"; echo $VERSION_ID)"
    KERNEL_VER=$(uname -r)
    KERNEL_MINOR="$(echo $KERNEL_VER | sed -E 's/([0-9]+\.[0-9]+).*/\1/')"
    
    if [[ "$UBUNTU_VER" != "24.04" && "$UBUNTU_VER" != "26.04" ]]; then
        echo "[ WARN ]  Untested Ubuntu version $UBUNTU_VER installed. Undefined behavior may occur"
    elif [[ "$UBUNTU_VER" == "24.04" && "$KERNEL_MINOR" != "6.8" ]]; then
        echo "[ WARN ]  Untested Ubuntu 24.04 kernel version $KERNEL_VER installed. Undefined behavior may occur"
    elif [[ "$UBUNTU_VER" == "26.04" && "$KERNEL_MINOR" != "7.0" ]]; then
        echo "[ WARN ]  Untested Ubuntu 26.04 kernel version $KERNEL_VER installed. Undefined behavior may occur"
    fi
    echo "[ INFO ]  Installed Ubuntu version: $UBUNTU_VER"
    echo "[ INFO ]  Installed kernel version: $KERNEL_VER"
}

lock_kernel() {
    local -a hwe_pkgs
    # update repos
    sudo apt update
    # install generic kernel, so we can remove hwe kernel
    echo "[ INFO ]  Installing linux-generic to allow for removal of HWE kernel packages..."
    sudo apt install linux-generic
    echo "[  OK  ]  linux-generic installed"
    # find all installed HWE kernel packages
    echo "[ INFO ]  Locating installed HWE linux kernel packages for removal..."
    mapfile -t hwe_pkgs < <(
        dpkg -l 'linux-*hwe*' 2>/dev/null | awk '/^hi/ {print $2}' | grep -E 'linux-.*-hwe-[0-9]+\.[0-9]+' || true
    )
    # unhold and remove each installed HWE package
    if (( ${#hwe_pkgs[@]} )); then
        echo "[ INFO ]  HWE kernel packages to remove:"
        printf "\t      %s\n" "${hwe_pkgs[@]}"
        read -rp "Press Enter to continue with removal of HWE kernel packages (Ctrl+C to stop) "
        for pkg in "${hwe_pkgs[@]}"; do
            echo "[ INFO ]  Unholding $pkg..."
            sudo apt-mark unhold "$pkg"
            echo "[ INFO ]  Removing $pkg..."
            sudo apt remove "$pkg"
            echo "[  OK  ]  $pkg removed"
        done
        echo "[  OK  ]  Installed HWE kernel packages removed"
        if [[ "$KERNEL_VER" != "$(uname -r)" ]]; then
            echo "[ FAIL ]  Kernel version changed from $KERNEL_VER to $(uname -r)"
        fi
        echo "[ INFO ]  Kernel version: $(uname -r)"
    else
        echo "[ WARN ]  No installed HWE kernel packages. Have they already been removed?"
    fi
    echo "[ INFO ]  Reboot required"
    read -rp "Press Enter to reboot (Ctrl+C to stop) "
    systemctl reboot
}


do_full_upgrade() {
    sudo apt update
    echo "[ INFO ]  Performing full-upgrade..."
    sudo apt full-upgrade
    if [[ "$KERNEL_VER" != "$(uname -r)" ]]; then
        echo "[ FAIL ]  Kernel version changed from $KERNEL_VER to $(uname -r)"
    fi
    echo "[  OK  ]  full-upgrade complete. Reboot required"
    read -rp "Press Enter to reboot (Ctrl+C to stop) "
    systemctl reboot
}

do_snap_updates() {
    echo "[ INFO ] Updating App Center installed applications..."
    sudo snap refresh
    echo "[  OK  ]  App Center updates complete. Reboot required"
    read -rp "Press Enter to reboot (Ctrl+C to stop) "
    systemctl reboot
}


install_mbpfan() {
    local mbpfan_conf="/etc/mbpfan.conf"
    sudo apt update
    echo "[ INFO ]  Installing mbpfan..."
    sudo apt install mbpfan
    echo "[  OK  ]  mbpfan installed"
}

install_libinput() {
    # libinput
    sudo apt install git meson ninja-build libinput-dev libudev-dev
    printf 'override-compositor=enabled\nscroll-factor=0.5\n' | sudo tee /etc/libinput.conf
    # to edit
    sudo nano /etc/libinput.conf
}

install_gpuswitch() {
    # gpu-switch
    sudo apt install git
    (cd ~/.local && git clone https://github.com/0xbb/gpu-switch)
    sudo install -m 755 ~/.local/gpu-switch/gpu-switch /usr/local/bin/gpu-switch
    sudo cat /sys/kernel/debug/vgaswitcheroo/switch
}

install_extension_manager() {
    echo "[ INFO ]  Installing Extension Manager..."
    sudo apt install gnome-shell-extension-manager
    echo "[  OK  ]  Extension Manager installed"
}

config_mbpfan() {
    echo "[ INFO ]  Updating configuration file..."
    local -a fan_cfgs
    local cfg_val cfg_entry prev_entry
    mapfile -t fan_cfgs < <(
        ls "/sys/devices/platform/applesmc.768/fan"* 2>/dev/null | awk '{print $1}' | grep -E 'fan[0-9]+_(min|max)' || true
    )
    for cfg_path in "${fan_cfgs[@]}"; do
    	cfg_val=$(cat "$cfg_path")
        cfg_entry=$(sed -E "s/fan([0-9])_(min|max)/\2_fan\1_speed/" <<< "${cfg_path##*/}")
        prev_entry=$(grep -E "^$cfg_entry[[:space:]]*=[[:space:]]*[0-9]*" "$mbpfan_conf") || true
        if [[ -n "$prev_entry" ]]; then
    	    printf "[ WARN ]  Found previous config value:\t$(sed -E "s/(.*)[[:space:]]*#.*/\1/" <<< $prev_entry)\n"
            sudo sed -iE "s/^$cfg_entry[[:space:]]*=[[:space:]]*[0-9]*/$cfg_entry = $cfg_val/" "$mbpfan_conf"
            echo "[ WARN ]  Updated config entry: $cfg_entry = $cfg_val"
        else
            echo "$cfg_entry = $cfg_val" | sudo tee -a "$mbpfan_conf" >/dev/null
            echo "[ INFO ]  Added config entry: $cfg_entry = $cfg_val"
        fi
    done
    echo "[  OK  ]  mbpfan configuration updated"
    echo "[ INFO ]  To make additional configuration changes modify /etc/mbpfan.conf"
}

# config_libinput() {

# }

# config_gpuswitch() {

# }

# config_brcm_wifi() {

# }

# config_sys_brightness() {

# }

# todo() {
#     sudo tee /usr/local/sbin/gpu-autoswitch.sh > /dev/null <<'EOF'
# #!/bin/bash
# # If the AMD GPU drives the display at boot, switch firmware to Intel and reboot.
# # Skip for one boot with kernel arg: gpu_autoswitch=off
# set -u
# SWITCH_FILE=/sys/kernel/debug/vgaswitcheroo/switch
# GPU_SWITCH=/usr/local/bin/gpu-switch
# STATE_DIR=/var/lib/gpu-autoswitch
# FLAG="$STATE_DIR/last-attempt"

# grep -qw "gpu_autoswitch=off" /proc/cmdline && { echo "Disabled."; exit 0; }
# mkdir -p "$STATE_DIR"
# for _ in $(seq 40); do [[ -r "$SWITCH_FILE" ]] && break; sleep 0.5; done
# [[ -r "$SWITCH_FILE" ]] || { echo "No switch file."; exit 0; }

# cat "$SWITCH_FILE"
# active="$(awk -F: '$3 == "+" { print $2; exit }' "$SWITCH_FILE")"

# case "$active" in
#     IGD) echo "Intel GPU active. Nothing to do."; rm -f "$FLAG" ;;
#     DIS)
#         if [[ -n "$(find "$FLAG" -mmin -5 2>/dev/null)" ]]; then
#             echo "Still AMD right after a switch; not rebooting again."; exit 0
#         fi
#         echo "AMD active. Switching to Intel and rebooting..."
#         touch "$FLAG"; "$GPU_SWITCH" -i; sync; systemctl reboot ;;
#     *) echo "Unknown GPU state." ;;
# esac
# EOF

#     sudo chmod 755 /usr/local/sbin/gpu-autoswitch.sh

#     sudo tee /etc/systemd/system/gpu-autoswitch.service > /dev/null <<'EOF'
# [Unit]
# Description=Switch to the Intel GPU at boot, rebooting if needed
# After=sys-kernel-debug.mount systemd-modules-load.service
# Before=display-manager.service

# [Service]
# Type=oneshot
# ExecStart=/usr/local/sbin/gpu-autoswitch.sh

# [Install]
# WantedBy=multi-user.target
# EOF
#     sudo systemctl daemon-reload
#     sudo systemctl enable gpu-autoswitch.service

#     sudo systemctl start gpu-autoswitch.service
#     journalctl -u gpu-autoswitch.service -b --no-pager

# }

get_versions
#lock_kernel
#do_full_upgrade
#do_snap_updates
install_mbpfan
config_mbpfan
