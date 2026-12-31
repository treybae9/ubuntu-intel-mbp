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
}


do_full_upgrade() {
    sudo apt update
    echo "[ INFO ]  Performing full-upgrade..."
    sudo apt full-upgrade
    if [[ "$KERNEL_VER" != "$(uname -r)" ]]; then
        echo "[ FAIL ]  Kernel version changed from $KERNEL_VER to $(uname -r)"
    fi
    echo "[  OK  ]  full-upgrade complete"
}

do_snap_updates() {
    echo "[ INFO ] Updating App Center installed applications..."
    sudo snap refresh
    echo "[  OK  ]  App Center updates complete. Reboot required"
}


install_mbpfan() {
    local mbpfan_conf="/etc/mbpfan.conf"
    sudo apt update
    echo "[ INFO ]  Installing mbpfan..."
    sudo apt install mbpfan
    echo "[  OK  ]  mbpfan installed"
}

config_mbpfan() {
    echo "[ INFO ]  Updating configuration file..."
    local -a fan_cfgs
    local cfg_val cfg_entry prev_entry min_temp high_temp max_temp mbpfan_conf polling_interval
    mbpfan_conf="/etc/mbpfan.conf"
    min_temp=60
    high_temp=70
    max_temp=84
    polling_interval=5
    mapfile -t fan_cfgs < <(
        ls "/sys/devices/platform/applesmc.768/fan"* 2>/dev/null | awk '{print $1}' | grep -E 'fan[0-9]+_(min|max)' || true
    )
    for cfg_path in "${fan_cfgs[@]}"; do
    	cfg_val=$(cat "$cfg_path")
        cfg_entry=$(sed -E "s/fan([0-9])_(min|max)/\2_fan\1_speed/" <<< "${cfg_path##*/}")
        prev_entry=$(grep -E "^$cfg_entry[[:space:]]*=[[:space:]]*[0-9]*" "$mbpfan_conf") || true
        if [[ -n "$prev_entry" ]]; then
    	    printf "[ WARN ]  Found previous config value:\t$(sed -E "s/(.*)[[:space:]]*#.*/\1/" <<< $prev_entry)\n"
            sudo sed -iE "s|^$cfg_entry[[:space:]]*=[[:space:]]*[0-9]*|$cfg_entry = $cfg_val|" "$mbpfan_conf"
            echo "[ WARN ]  Updated config entry: $cfg_entry = $cfg_val"
        else
            echo "$cfg_entry = $cfg_val$(printf '\t\t')# cat $cfg_path" | sudo tee -a "$mbpfan_conf" >/dev/null
            echo "[ INFO ]  Added config entry: $cfg_entry = $cfg_val"
        fi
    done
    # update min_temp, high_temp, max_temp and polling_interval config values
    sudo sed -i \
    	-E -e "s/(low_temp = )[0-9]+/\1$min_temp/" \
    	-E -e "s/(high_temp = )[0-9]+/\1$high_temp/" \
    	-E -e "s/(max_temp = )[0-9]+/\1$max_temp/" \
    	-E -e "s/(polling_interval = )[0-9]+/\1$polling_interval/" \
    	"$mbpfan_conf"
    echo "[  OK  ]  $mbpfan_conf updated"
    echo "[ INFO ]  To make additional configuration changes modify $mbpfan_conf"
    echo "[ INFO ]  Restarting mpbfan.service to apply changes..."
    sudo systemctl restart mbpfan.service
    echo "[  OK  ]  mbpfan configured"
}

install_gpu_switch() {
    local gpu_switch_git local_install_path sys_install_path
    local_install_path="$HOME/.local/gpu-switch"
    sys_install_path="/usr/local/bin"
    gpu_switch_git="https://github.com/0xbb/gpu-switch"
    echo "[ INFO ]  Installing git..."
    sudo apt install git
    echo "[  OK  ]  git installed"
    if [[ ! -f "$local_install_path/gpu-switch" ]]; then
        echo "[ INFO ]  Cloning $gpu_switch_git into $local_install_path..."
    	(cd ~/.local && git clone "$gpu_switch_git")
    fi
    sudo install -m 755 "$local_install_path/gpu-switch" "$sys_install_path/gpu-switch"
    echo "[  OK  ]  gpu-switch installed to $sys_install_path/gpu-switch"
    echo "[ INFO ]  To update gpu-switch run:"
    echo "              (cd $local_install_path && git pull && sudo install -m 755 $local_install_path/gpu-switch $sys_install_path/gpu-switch)"
    sudo cat /sys/kernel/debug/vgaswitcheroo/switch
}

config_gpu_switch() {
    echo "[ INFO ]  Installing gpu-switch scripts and services..."
    sudo install -m 755 "$(pwd)/dgpu/dgpu-poweroff.sh" "/usr/local/sbin/"
    echo "[  OK  ]  Installed dgpu-poweroff.sh to /usr/local/sbin/dgpu-poweroff.sh"
    sudo install -m 644 "$(pwd)/dgpu/dgpu-poweroff.service" "/etc/systemd/system/"
    echo "[  OK  ]  Installed dgpu-poweroff.service to /etc/systemd/system/dgpu-poweroff.service"
    sudo systemctl daemon-reload
    sudo systemctl enable dgpu-poweroff.service
    echo "[  OK  ]  dgpu-poweroff.service enabled"
    mkdir -p "$HOME/.local/scripts"
    install -D -m 755 "$(pwd)/dgpu/dgpu-run.sh" "$HOME/.local/scripts/dgpu-run.sh"
    echo "[  OK  ]  Installed dgpu-run.sh to $HOME/.local/scripts/dgpu-run.sh"
    # add ~/.local/scripts to ~/.profile PATH
    if [[ -z $(grep 'PATH="$HOME/.local/scripts:$PATH"' "$HOME/.profile") ]]; then
    	tee -a "$HOME/.profile" > /dev/null <<'EOF'

# personal scripts
if [ -d "$HOME/.local/scripts" ] ; then
    PATH="$HOME/.local/scripts:$PATH"
fi
EOF

    echo "[  OK  ]  $(printf 'PATH="$HOME/.local/scripts:$PATH"') added to $HOME/.profile"
    source "$HOME/.profile"
    else
        echo "[  OK  ]  $(printf 'PATH="$HOME/.local/scripts:$PATH"') already in $HOME/.profile"
    fi
    echo "[  OK  ]  gpu-switch scripts and services installed"
    echo "[ INFO ]  To check active display run:"
    echo "              sudo cat /sys/kernel/debug/vgaswitcheroo/switch"
}

config_brcm_wifi() {
    echo "[ INFO ]  Installing brcmfmac43602-pcie.txt Broadcom wifi firmware configuration file..."
    local brcm_git local_install_path sys_install_path mac_addr
    local_install_path="$HOME/.local/brcm"
    sys_install_path="/lib/firmware/brcm"
    brcm_git="https://gist.github.com/9614c16a8ea09731a9d5e91685bd8c80.git"
    if [[ ! -f "$local_install_path/brcmfmac43602-pcie.txt" ]]; then
        mkdir -p "$local_install_path"
        echo "[ INFO ]  Cloning $brcm_git into $local_install_path..."
        (cd ~/.local && git clone "$brcm_git" "$local_install_path")
    fi
    mac_addr=$( \
    	ip -br link | \
    	grep wl | \
    	sed -E "s/(wl[a-zA-Z0-9]+)[[:space:]]*.*/\1/" | \
    	xargs ethtool -P | \
    	sed -E "s/Permanent address:[[:space:]]*([a-zA-Z0-9:]+)/\1/"\
    )
    echo "[ INFO ]  Permanent mac address: $mac_addr"
    sed -i "s/macaddr=xx:xx:xx:xx:xx:xx/macaddr=$mac_addr/" "$local_install_path/brcmfmac43602-pcie.txt"
    echo "[  OK  ]  brcmfmac43602-pcie.txt 'macaddr' value updated"
    sudo install -m 644 "$local_install_path/brcmfmac43602-pcie.txt" "$sys_install_path/brcmfmac43602-pcie.txt"
    sudo update-initramfs -u
    echo "[  OK  ]  brcmfmac43602-pcie.txt installed to $sys_install_path/brcmfmac43602-pcie.txt"
}

config_sys_brightness() {
    echo "[ INFO ]  Disabling dynamic brightness setting..."
    gsettings set org.gnome.settings-daemon.plugins.power ambient-enabled false
    sudo systemctl mask --now iio-sensor-proxy.service
    echo "[  OK  ]  Brightness setting is now static and will not be changed by ambient light sensor"
}

cleanup() {
   echo cleanup...
}

# additional optional features
install_intel_hw_decode() {
    sudo apt install i965-va-driver vainfo
    ls -l /dev/dri/by-path/ | grep 00:02.0-render
    vainfo --display drm --device /dev/dri/renderD129
}

install_libinput() {
    # libinput
    sudo apt install git meson ninja-build libinput-dev libudev-dev
    printf 'override-compositor=enabled\nscroll-factor=0.5\n' | sudo tee /etc/libinput.conf
    # to edit
    # sudo nano /etc/libinput.conf
}

install_extension_manager() {
    echo "[ INFO ]  Installing Extension Manager..."
    sudo apt install gnome-shell-extension-manager
    echo "[  OK  ]  Extension Manager installed"
}

post_reboot() {
    echo
    echo
    echo "[ INFO ]  Reboot required..."
    read -rp "Press Enter to reboot (Ctrl+C to stop) "
    systemctl reboot
}

post_none() {
    echo
    echo
}


declare -i SETUP_STEP
declare -a SETUP_STATUS
SETUP_FUNCS=(lock_kernel do_full_upgrade do_snap_updates install_mbpfan config_mbpfan install_gpu_switch config_gpu_switch \
config_sys_brightness config_brcm_wifi install_intel_hw_decode cleanup)
POST_FUNCS=(post_reboot post_reboot post_reboot post_none post_none post_none post_none post_none post_none post_none post_none)

get_setup_step() {
    SETUP_STEP_PATH="./.setup.step"
    SETUP_STEP=-1
    if [[ -f "./.setup.step" ]]; then
        mapfile -t SETUP_STATUS < $SETUP_STEP_PATH
        for idx in "${!SETUP_STATUS[@]}"; do
            if (( $SETUP_STEP == -1 && ${SETUP_STATUS[$idx]} == 0 )); then
                SETUP_STEP=$idx
                break
            fi
        done
    else
        SETUP_STATUS=()
    	for (( i=0; i<"${#SETUP_FUNCS[@]}"; i++ )); do
            echo 0 | tee -a "$SETUP_STEP_PATH" > /dev/null
            SETUP_STATUS+=(0)
        done
        SETUP_STEP=0
    fi
}

output_setup_steps() {
    local step_fmt step_status
    step_fmt="%-8s%2d) %s\n"
    printf "%s\n" "--------------------------------------"
    printf "\t     %s\n" "Setup steps"
    printf "%s\n" "--------------------------------------"
    for idx in "${!SETUP_FUNCS[@]}"; do
        step_status=""
        if (( $idx == $SETUP_STEP )); then
            step_status="--->"
        elif (( ${SETUP_STATUS[$idx]} == 1 )); then
            step_status="done"
        fi
        printf "$step_fmt" "$step_status" "$idx" "${SETUP_FUNCS[$idx]}"
    done
}

incr_setup_step() {
    if (( $SETUP_STEP < ${#SETUP_STATUS[@]} && $SETUP_STEP >= 0 )); then
    	SETUP_STATUS[$SETUP_STEP]=1
    	SETUP_STEP+=1
    fi
    printf "%d\n" "${SETUP_STATUS[@]}" > "$SETUP_STEP_PATH"
}

do_setup() {
    if (( $SETUP_STEP == -1 )); then
        echo "All setup steps complete."
    else
        read -rp "Press Enter to continue setup or enter a setup step to run (Ctrl+C to stop) " answer
        if [[ -z $answer ]]; then
            echo "Continuing setup..."
            for (( i=$SETUP_STEP; i<${#SETUP_FUNCS[@]} - 1; i++ )); do
                echo "Executing setup step \""${SETUP_FUNCS[$i]}"\"..."
                "${SETUP_FUNCS[$i]}"
                incr_setup_step
                "${POST_FUNCS[$i]}"
                printf "\n\n\n"
            done
            if (( $SETUP_STEP >= ${#SETUP_FUNCS[@]} )); then
                echo "All setup steps complete."
            fi
        elif (( $answer < ${#SETUP_STATUS[@]} && $answer >= 0 )); then
            echo "Executing setup step \""${SETUP_FUNCS[$answer]}"\"..."
            incr_setup_step
            "${POST_FUNCS[$answer]}"
            output_setup_steps
            do_setup
        fi
    fi
    # press enter to continue setup
    # Or enter a specific setup step to run
}

get_versions
get_setup_step
output_setup_steps
do_setup

    

#lock_kernel
#do_full_upgrade
#do_snap_updates
#install_mbpfan
#config_mbpfan
#install_gpu_switch
#config_gpu_switch
#config_sys_brightness
#config_brcm_wifi
