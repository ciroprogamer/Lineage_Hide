MODDIR=${0%/*}
case "$MODDIR" in
    /*) ;;
    *) MODDIR=/data/adb/modules/lineage_hide ;;
esac
. "$MODDIR/common.sh"
cd "$MODDIR" || exit 0

# Commands as apps see them.  The system and root keep the originals, which the
# wrappers call under a random name.
if [ -d apps ] && vfs_has_uid_rules; then
    PACKAGES=$(tr 'a-zA-Z\n' 'n-za-mN-ZA-M|' < hidden_packages.txt)
    for FILE in apps/cmd apps/dumpsys; do
        [ -f "$FILE" ] || continue
        sed -i "s/^PACKAGES=\"[^\"]*\"\$/PACKAGES=\"${PACKAGES%|}\"/" "$FILE"
        # sed creates a new file.  Without the label apps cannot run it.
        chown 0:2000 "$FILE"
        chmod 0755 "$FILE"
        chcon u:object_r:system_file:s0 "$FILE"
        touch -r /system/bin/sh "$FILE"
    done
    for RANGE in $(ordinary_uids "$MODDIR/system_packages.txt"); do
        for FILE in apps/*; do
            "$NOMOUNT" rule add --uid-range "$RANGE" "/system/bin/${FILE##*/}" "$MODDIR/$FILE"
        done
    done
fi

[ -d apex ] || exit 0
find apex -type f -exec echo /{} \; | while IFS= read -r line; do
    vfs_rule_add "$line" "$MODDIR$line"
done
