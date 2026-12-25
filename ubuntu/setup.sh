
# lock kernel
sudo apt update
# make sure we are on the expected kernel for the Ubuntu version
uname -r
sudo apt install linux-generic
# if 24.04
sudo apt remove linux-generic-hwe-24.04
# if 26.04
sudo apt remove linux-generic-hwe-24.04 linux-generic-hwe-26.04

uname -r
# make sure we are still on the expected kernel for the Ubuntu version

# reboot

sudo apt update && sudo apt full-upgrade

# reboot

sudo apt update && sudo apt list --upgradeable

# update App Center apps -> Open App Center -> Manage -> Check for updates -> Update all

# mbpfan
sudo apt update && sudo apt install mbpfan
# update fan config
ls /sys/devices/platform/applesmc.768/fan*_min
ls /sys/devices/platform/applesmc.768/fan*_max


# libinput
sudo apt install git meson ninja-build libinput-dev libudev-dev
printf 'override-compositor=enabled\nscroll-factor=0.5\n' | sudo tee /etc/libinput.conf
# to edit
sudo nano /etc/libinput.conf


# gpu-switch
sudo apt install git
git clone https://github.com/0xbb/gpu-switch
sudo install -m 755 gpu-switch/gpu-switch /usr/local/bin/gpu-switch
sudo cat /sys/kernel/debug/vgaswitcheroo/switch

sudo tee /usr/local/sbin/gpu-autoswitch.sh > /dev/null <<'EOF'
#!/bin/bash
# If the AMD GPU drives the display at boot, switch firmware to Intel and reboot.
# Skip for one boot with kernel arg: gpu_autoswitch=off
set -u
SWITCH_FILE=/sys/kernel/debug/vgaswitcheroo/switch
GPU_SWITCH=/usr/local/bin/gpu-switch
STATE_DIR=/var/lib/gpu-autoswitch
FLAG="$STATE_DIR/last-attempt"

grep -qw "gpu_autoswitch=off" /proc/cmdline && { echo "Disabled."; exit 0; }
mkdir -p "$STATE_DIR"
for _ in $(seq 40); do [[ -r "$SWITCH_FILE" ]] && break; sleep 0.5; done
[[ -r "$SWITCH_FILE" ]] || { echo "No switch file."; exit 0; }

cat "$SWITCH_FILE"
active="$(awk -F: '$3 == "+" { print $2; exit }' "$SWITCH_FILE")"

case "$active" in
    IGD) echo "Intel GPU active. Nothing to do."; rm -f "$FLAG" ;;
    DIS)
        if [[ -n "$(find "$FLAG" -mmin -5 2>/dev/null)" ]]; then
            echo "Still AMD right after a switch; not rebooting again."; exit 0
        fi
        echo "AMD active. Switching to Intel and rebooting..."
        touch "$FLAG"; "$GPU_SWITCH" -i; sync; systemctl reboot ;;
    *) echo "Unknown GPU state." ;;
esac
EOF
sudo chmod 755 /usr/local/sbin/gpu-autoswitch.sh

sudo tee /etc/systemd/system/gpu-autoswitch.service > /dev/null <<'EOF'
[Unit]
Description=Switch to the Intel GPU at boot, rebooting if needed
After=sys-kernel-debug.mount systemd-modules-load.service
Before=display-manager.service

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/gpu-autoswitch.sh

[Install]
WantedBy=multi-user.target
EOF
sudo systemctl daemon-reload
sudo systemctl enable gpu-autoswitch.service

sudo systemctl start gpu-autoswitch.service
journalctl -u gpu-autoswitch.service -b --no-pager


# extension manager
sudo apt install gnome-shell-extension-manager
