#!/bin/zsh
# usage: mount-client.sh [-m|-u] <host>
#   (none) mount, wait for enter, then unmount
#   -m     mount only
#   -u     unmount only (fails instead of waiting for retry)

mode=interactive
case $1 {
    -m) mode=mount;  shift ;;
    -u) mode=umount; shift ;;
}

if (( $# < 1 )) {
    echo "too few arguments"
    exit 1
}

if (( $UID != 0 )) {
    echo "please run as root"
    exit 1
}

try() {
    $@ || { echo "panic at command \"$@\""; exit 1; }
}

client="$1"
mount_root="/tmp/mnt"
mount="$mount_root/$client"

do_mount() {
    if mountpoint -q "$mount"; then
        echo "$mount is already mounted"
        exit 1
    fi
    try mkdir -p "$mount"
    try mount -t nfs4 "$client":/ "$mount"
    # also try to mount /boot partition
    if ! mount -t nfs4 "$client":/boot "$mount/boot" 2> /dev/null; then
        echo "/boot not found"
    fi
}

# $1: 1 to retry interactively
do_umount() {
    while true; do
        if umount -R "$mount"; then
            try rmdir "$mount"
            if [[ -z "$(ls -A "$mount_root")" ]] {
                try rmdir "$mount_root"
            }
            return 0
        fi
        if [[ $1 != 1 ]] {
            echo "unmount failed"
            return 1
        }
        echo "unmount failed. press any key to retry"
        read
    done
}

case $mode {
    mount)
        do_mount
        ;;
    umount)
        do_umount 0
        exit $?
        ;;
    interactive)
        do_mount
        echo "open"
        read
        echo "close"
        do_umount 1
        exit $?
        ;;
}
