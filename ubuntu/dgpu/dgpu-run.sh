#!/bin/bash
# Usage: dgpu-run <command>
SWITCH=/sys/kernel/debug/vgaswitcheroo/switch

if (( $# == 0 )); then
    echo "Usage: $0 <command>"
    exit 1
fi

echo ON | sudo tee "$SWITCH" >/dev/null || exit 1
trap 'echo OFF | sudo tee "$SWITCH" >/dev/null' EXIT
DRI_PRIME=1 "$@"
