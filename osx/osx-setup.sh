#!/bin/bash
set -Eeuo pipefail

PREBOOT_UUID=""
REFIND_SRC_DIR="./refind/refind-0.14.2"

# variables used for restoring
STAMP="$(date +%Y%m%d-%H%M%S)"
SWAPPED=0
HAD_OLD=0

# verify script argument count
if (( $# != 3 )); then
    echo "Usage: $0 <efi partition> <preboot volume> <macOS volume>   (see: diskutil list internal)"
    exit 1
fi

# set script variables
EFI_DISK="$1"       # e.g. disk0s1
PREBOOT_DISK="$2"   # e.g. disk1s2
MACOS_DISK="$3"     # e.g. disk1s1, the one named Macintosh HD
echo "[ INFO ]  EFI disk: $EFI_DISK"
echo "[ INFO ]  Preboot disk: $PREBOOT_DISK"
echo "[ INFO ]  Macintosh HD disk: $MACOS_DISK"

on_exit() {
    local code=$?
    trap - ERR EXIT
    set +e
    if (( code != 0 && SWAPPED )); then
        mv "$REFIND_DST_PATH" "$REFIND_DST_PATH.failed-$STAMP"
        (( HAD_OLD )) && mv "$REFIND_DST_PATH.bak-$STAMP" "$REFIND_DST_PATH"
    fi
    diskutil unmount "$EFI_DISK"
    exit "$code"
}
trap 'echo "[ FAIL ]  Error $? on line $LINENO: $BASH_COMMAND" >&2' ERR
trap on_exit EXIT

# ensure we are in the scripts directory so relative paths work
# properly. ensure the correct number of scirpt arguments were provided.
# verifies all the necessary rEFInd files are present for a working install.
verify_and_init() {
    # ensure we are in the script's directory
    SCRIPT_DIR="${BASH_SOURCE[0]%/*}"
    if [[ "$SCRIPT_DIR" == "${BASH_SOURCE[0]}" ]]; then
        SCRIPT_DIR="."
    fi
    cd "$SCRIPT_DIR"

    # verify that rEFInd source has the necessary files to run and boot Ubuntu
    for f in refind_x64.efi refind.conf drivers_x64/ext4_x64.efi; do
        if [[ ! -f "$REFIND_SRC_DIR/$f" ]]; then
            echo "[ FAIL ]  Missing $REFIND_SRC_DIR/$f"
            exit 1
        fi
    done
    echo "[  OK  ]  Necessary rEFInd install files present"
}

# mounts volume and returns mount point path
mount_volume() {
    diskutil mount "$1" >/dev/null
    diskutil info "$1" | sed -n 's/^ *Mount Point: *//p'
}

# verifies that input EFI disk contains EFI partition and then
# mounts the EFI disk
mount_efi() {
    # Does EFI disk exist and does it contain an EFI partition
    if ! diskutil info "$EFI_DISK" | grep 'Partition Type: *EFI' >/dev/null; then
        echo "[ FAIL ]  $EFI_DISK is not an EFI partition"
        exit 1
    fi
    # mount EFI disk and save mount path
    EFI_MNT_PATH="$(mount_volume "$EFI_DISK")"
    # verify EFI disk is mounted at mount path
    [[ -n "$EFI_MNT_PATH" ]] || { echo "[ FAIL ]  Could not mount $EFI_DISK"; exit 1; }
    echo "[ INFO ]  Mounted $EFI_DISK at $EFI_MNT_PATH"
}

# locates the macOS Preboot UUID folder name and inserts that UUID into
# the macOS rEFInd entry
find_preboot_uuid() {
    local pb_mnt mhd_group dir fmt_name
    mhd_group="$(diskutil info "$MACOS_DISK" | sed -n 's/^ *APFS Volume Group: *\([0-9A-Fa-f-]*\).*/\1/p')"
    [[ -n "$mhd_group" ]] || { echo "[ FAIL ]  No APFS Volume Group found for $MACOS_DISK"; exit 1; }
    pb_mnt="$(mount_volume "$PREBOOT_DISK")"
    echo "[ INFO ]  Mounted $PREBOOT_DISK at $pb_mnt"
    [[ -n "$pb_mnt" ]] || { echo "[ FAIL ]  Could not mount $PREBOOT_DISK"; exit 1; }
    # match without regard to case, but keep the folder name exactly as it is on disk
    shopt -s nocasematch
    for dir in "$pb_mnt"/*/; do
        fmt_name="${dir%/}"
        fmt_name="${fmt_name##*/}"
        if [[ "$fmt_name" == "$mhd_group" && -f "$dir/System/Library/CoreServices/boot.efi" ]]; then
            PREBOOT_UUID="$fmt_name"
        fi
    done
    shopt -u nocasematch
    if [[ -z "$PREBOOT_UUID" ]]; then
        echo "[ FAIL ]  No bootable folder for $mhd_group on $PREBOOT_DISK. Folders found:"
        ls "$pb_mnt"
        exit 1
    fi
    echo "[  OK  ]  macOS Preboot UUID: $PREBOOT_UUID"
}

# Install rEFInd files to the EFI partition
install_refind() {
    echo "[ INFO ]  Installing rEFInd..."
    # install path for rEFInd
    REFIND_DST_PATH="$EFI_MNT_PATH/EFI/refind"
    # temporay install path for rEFInd
    local new_refind="$REFIND_DST_PATH.new-$STAMP"
    # install/copy rEFInd to temporary install path
    mkdir -p "$EFI_MNT_PATH/EFI"
    cp -R "$REFIND_SRC_DIR" "$new_refind"
    echo "[ INFO ]  Temporarily installed $REFIND_SRC_DIR to $new_refind"
    # insert Preboot folder UUID into macOS entry in refind.conf configuration file
    sed "s/\$PREBOOT_UUID/$PREBOOT_UUID/g" "$REFIND_SRC_DIR/refind.conf" \
        > "$new_refind/refind.conf"
    # verify that the Preboot folder UUID was inserted into refind.conf
    grep -q "$PREBOOT_UUID" "$new_refind/refind.conf" \
        || { echo "[ FAIL ]  macOS entry not filled in"; exit 1; }
    # check for existing rEFInd installation and created backup if one is found
    echo "[ INFO ]  Checking for existing rEFInd install..."
    if [[ -d "$REFIND_DST_PATH" ]]; then
        mv "$REFIND_DST_PATH" "$REFIND_DST_PATH.bak-$STAMP"
        echo "[ INFO ]  Previous rEFInd install found. Backup created at $REFIND_DST_PATH.bak-$STAMP"
        HAD_OLD=1
    fi
    SWAPPED=1
    # move rEFInd from temporary install location to final install location
    mv "$new_refind" "$REFIND_DST_PATH"
    echo "[  OK  ]  rEFInd installed to $REFIND_DST_PATH"
    # bless the refind_x64.efi bootloader so that Apple's firmware will actually 
    # load it on boot
    echo "[ INFO ]  Blessing $REFIND_DST_PATH/refind_x64.efi..."
    bless --mount "$EFI_MNT_PATH" --setBoot \
        --file "$REFIND_DST_PATH/refind_x64.efi" --shortform
    echo "[  OK  ]  refind_x64.efi blessed. Restart to test rEFInd installation"
}

# switches the primary GPU from the AMD discrete GPU to the Intel integrated GPU,
# by writing NVRAM. If this fails, then Safe Graphics is required for live USB boot
# of Ubuntu. Otherwise, the live USB Ubuntu will load with a black screen.
switch_gpu() {
    if nvram fa4ce28d-b62f-4c99-9cc3-6815686e30f9:gpu-power-prefs=%01%00%00%00; then
        echo "[  OK  ]  Intel GPU set as the default GPU"
        echo "[ WARN ]  26.04 live USBs still need the boot options in the README, or Safe Graphics"
    else
        echo "[ WARN ]  Could not set the Intel GPU" 
        echo "          You will need to boot into Safe Graphics for live install"
        echo "          After selecting the live-usb to boot:"
        echo "               1. Wait about 2 seconds"
        echo "               2. Press the down arrow key"
        echo "               3. Press enter"
    fi
    echo "[ WARN ]  Starting macOS switches back to the AMD GPU, so boot the live USB next"
}


verify_and_init
mount_efi
find_preboot_uuid
install_refind
switch_gpu

exit 0


# useful commands
# diskutil list internal
# diskutil mount <disk>
# diskutil info <'Macintosh HD' disk> | grep "Volume Group"
# diskutil info <EFI disk> | grep "Mount Point"
# ls <mount point>/*/System/Library/CoreServices/boot.efi
# bless --mount "<EFI_MNT_PATH>" --setBoot --file "<REFIND_PATH>/refind_x64.efi" --shortform