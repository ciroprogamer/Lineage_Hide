MODDIR=${0%/*}
. "$MODDIR/common.sh"

# An OTA replaces the originals, so check the copies before zygote starts.
# boot-completed.sh hides an original only if this ran in the same boot.
if [ -s "$MODDIR/fd_aliases" ]; then
    cut -f1 "$MODDIR/fd_aliases" > "$MODDIR/.fd_originals"
    refresh_aliases "$MODDIR/fd_aliases" < "$MODDIR/.fd_originals"
    rm -f "$MODDIR/.fd_originals"
fi
cat /proc/sys/kernel/random/boot_id > "$MODDIR/.fd_aliases_boot"
