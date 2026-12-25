#!/bin/bash
set -Eeuo pipefail

SCRIPT_DIR="${BASH_SOURCE[0]%/*}"
if [[ "$SCRIPT_DIR" == "${BASH_SOURCE[0]}" ]]; then
    SCRIPT_DIR="."
fi
cd "$SCRIPT_DIR"

if (( $# != 3 )); then
    echo "Usage: $0 <efi partition> <preboot volume> <macOS volume>   (see: diskutil list internal)"
    exit 1
fi

EFI_DISK="$1"       # e.g. disk0s1
PREBOOT_DISK="$2"   # e.g. disk1s2
MACOS_DISK="$3"     # e.g. disk1s5, the one named Macintosh HD

EFI_DISK="$1"       # e.g. disk2s1
PREBOOT_DISK="$2"   # e.g. disk1s2
STAMP="$(date +%Y%m%d-%H%M%S)"
SWAPPED=0
HAD_OLD=0


PREBOOT_UUID=""
REFIND_SRC_DIR="./refind/refind-0.14.2"
for f in refind_x64.efi refind.conf drivers_x64/ext4_x64.efi; do
    if [[ ! -f "$REFIND_SRC_DIR/$f" ]]; then
        echo "[ FAIL ]  Missing $REFIND_SRC_DIR/$f"
        exit 1
    fi
done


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



mount_volume() {
    diskutil mount "$1" >/dev/null
    diskutil info "$1" | sed -n 's/^ *Mount Point: *//p'
}

mount_efi() {
    if ! diskutil info "$EFI_DISK" | grep 'Partition Type: *EFI' >/dev/null; then
        echo "[ FAIL ]  $EFI_DISK is not an EFI partition"
        exit 1
    fi
    EFI_MNT_PATH="$(mount_volume "$EFI_DISK")"
    [[ -n "$EFI_MNT_PATH" ]] || { echo "[ FAIL ]  Could not mount $EFI_DISK"; exit 1; }
    REFIND_DST_PATH="$EFI_MNT_PATH/EFI/refind"
}

find_preboot_uuid() {
    local mnt group d name
    group="$(diskutil info "$MACOS_DISK" | sed -n 's/^ *APFS Volume Group: *\([0-9A-Fa-f-]*\).*/\1/p')"
    [[ -n "$group" ]] || { echo "[ FAIL ]  No APFS Volume Group found for $MACOS_DISK"; exit 1; }
    mnt="$(mount_volume "$PREBOOT_DISK")"
    [[ -n "$mnt" ]] || { echo "[ FAIL ]  Could not mount $PREBOOT_DISK"; exit 1; }
    # match without regard to case, but keep the folder name exactly as it is on disk
    shopt -s nocasematch
    for d in "$mnt"/*/; do
        name="${d%/}"
        name="${name##*/}"
        if [[ "$name" == "$group" && -f "$d/System/Library/CoreServices/boot.efi" ]]; then
            PREBOOT_UUID="$name"
        fi
    done
    shopt -u nocasematch
    if [[ -z "$PREBOOT_UUID" ]]; then
        echo "[ FAIL ]  No bootable folder for $group on $PREBOOT_DISK. Folders found:"
        ls "$mnt"
        exit 1
    fi
    echo "[  OK  ]  macOS Preboot UUID: $PREBOOT_UUID"
}

find_preboot_uuid_old() {
    local mnt f dir count=0
    mnt="$(mount_volume "$PREBOOT_DISK")"
    [[ -n "$mnt" ]] || { echo "[ FAIL ]  Could not mount $PREBOOT_DISK"; exit 1; }
    for f in "$mnt"/*/System/Library/CoreServices/boot.efi; do
        [[ -f "$f" ]] || continue
        dir="${f#"$mnt"/}"
        PREBOOT_UUID="${dir%%/*}"
        count=$((count + 1))
    done
    if (( count != 1 )); then
        echo "[ FAIL ]  Expected one macOS boot.efi on $PREBOOT_DISK, found $count"
        exit 1
    fi
    echo "[  OK  ]  macOS Preboot UUID: $PREBOOT_UUID"
}

# Install rEFInd files to the EFI partition
install_refind() {
    local new_refind="$REFIND_DST_PATH.new-$STAMP"
    mkdir -p "$EFI_MNT_PATH/EFI"
    cp -R "$REFIND_SRC_DIR" "$new_refind"
    sed "s/\$PREBOOT_UUID/$PREBOOT_UUID/g" "$REFIND_SRC_DIR/refind.conf" > "$new_refind/refind.conf"
    grep -q "$PREBOOT_UUID" "$new_refind/refind.conf" || { echo "[ FAIL ]  macOS entry not filled in"; exit 1; }
    if [[ -d "$REFIND_DST_PATH" ]]; then
        mv "$REFIND_DST_PATH" "$REFIND_DST_PATH.bak-$STAMP"
        HAD_OLD=1
    fi
    SWAPPED=1
    mv "$new_refind" "$REFIND_DST_PATH"
    bless --mount "$EFI_MNT_PATH" --setBoot \
        --file "$REFIND_DST_PATH/refind_x64.efi" --shortform
    echo "[  OK  ]  rEFInd installed and blessed. Restart to test it"
}

switch_gpu() {
    if nvram fa4ce28d-b62f-4c99-9cc3-6815686e30f9:gpu-power-prefs=%01%00%00%00; then
        echo "[  OK  ]  Intel GPU set as the default GPU"
    else
        echo "[ WARN ]  Could not set the Intel GPU" 
        echo "          You will need to boot into Safe Graphics for live install"
        echo "          After selecting the live-usb to boot:"
        echo "               1. Wait about 2 seconds"
        echo "               2. Press the down arrow key"
        echo "               3. Press enter"
    fi
}

mount_efi
find_preboot_uuid
#install_refind

exit 0


# command -v diskutil bless sed grep date dirname cp mv mkdir
# diskutil list internal
# diskutil info disk1s5 | grep "Volume Group"
# diskutil mount disk1s2
# diskutil info disk1s2 | grep "Mount Point"
# ls -l <mount point>
# ls <mount point>/*/System/Library/CoreServices/boot.efi
