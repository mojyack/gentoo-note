#!/bin/zsh
# usage: [tmp_size=<size>] chroot.sh <root> <user> [command]
#   without command, start an interactive login shell.
#   with command, run it in a login shell non-interactively and exit with its status.
#   tmp_size: size of the tmpfs mounted on <root>/tmp (default: the tmpfs default, half of the RAM)

if (( $# < 2 )) {
    echo "too few arguments"
    exit 1
}

if (( $UID != 0 )) {
    echo "please run as root"
    exit 1
}

root="$1"
user="$2"
command="$3"

# mount points mounted so far, unmounted in reverse order on panic
mounted=()

try() {
    $@ && return 0
    echo "panic at command \"$@\""
    for (( i = ${#mounted}; i > 0; i-- )); do
        umount -l "${mounted[i]}" || echo "failed to unmount ${mounted[i]}"
    done
    exit 1
}

if mountpoint -q "$root/proc"; then
    echo "$root/proc is already mounted. another chroot session is running, or a previous one was not cleaned up"
    exit 1
fi

try mount --types proc /proc "$root/proc" && mounted+=("$root/proc")
try mount --rbind /sys "$root/sys" && mounted+=("$root/sys")
try mount --make-rslave "$root/sys"
try mount --rbind /dev "$root/dev" && mounted+=("$root/dev")
try mount --make-rslave "$root/dev"
try mount --rbind /run "$root/run" && mounted+=("$root/run")
try mount --make-rslave "$root/run"
try mount -t tmpfs ${tmp_size:+-osize=$tmp_size} tmpfs "$root/tmp" && mounted+=("$root/tmp")

# optional
if [[ -e "$root/var/cache/distfiles" && -e /var/cache/distfiles ]]; then
    try rsync -a -P --remove-source-files "$root/var/cache/distfiles/" /var/cache/distfiles/
    try mount -o bind /var/cache/distfiles "$root/var/cache/distfiles" && mounted+=("$root/var/cache/distfiles")
    distfiles_mounted=1
fi
if [[ -e "$root/var/cache/binpkgs" && -e /var/cache/binpkgs ]]; then
    try mount -o bind /var/cache/binpkgs "$root/var/cache/binpkgs" && mounted+=("$root/var/cache/binpkgs")
    binpkgs_mounted=1
fi
if [[ -e "$root/usr/src" && -e /usr/src ]]; then
    try mount -o bind /usr/src "$root/usr/src" && mounted+=("$root/usr/src")
    src_mounted=1
fi

shell=$(awk -F: -v user="$user" '$1 == user {print $NF}' "$root/etc/passwd")
if [[ -n $command ]]; then
    chroot "$root" /usr/bin/env -i TERM=$TERM $shell --login -c "$command" < /dev/null
else
    chroot "$root" /usr/bin/env -i TERM=$TERM $shell --login
fi
result=$?

retry_command() {
    if [[ -n $command ]]; then
        # non-interactive: retry a few times, then give up
        for i in {1..5}; do
            $@ && return 0
            sleep 3
        done
        echo "$@ failed"
        result=1
        return 1
    fi
    while true; do
        if $@; then
            return 0
        fi
        echo "$@ failed. press any key to retry"
        read
    done
}

if [[ $distfiles_mounted == 1 ]]; then
    retry_command umount "$root/var/cache/distfiles"
fi
if [[ $binpkgs_mounted == 1 ]]; then
    retry_command umount "$root/var/cache/binpkgs"
fi
if [[ $src_mounted == 1 ]]; then
    retry_command umount "$root/usr/src"
fi
retry_command umount "$root/tmp"
retry_command umount -l "$root/run"
retry_command umount -l "$root/dev"
retry_command umount -l "$root/sys"
retry_command umount "$root/proc"

exit $result
