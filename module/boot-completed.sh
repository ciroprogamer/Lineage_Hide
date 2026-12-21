MODDIR=${0%/*}
case "$MODDIR" in
    /*) ;;
    *) MODDIR=/data/adb/modules/lineage_hide ;;
esac
. "$MODDIR/common.sh"

log() {
    echo "$(date '+%Y-%m-%d %H:%M:%S') I/boot: $*" >> "$MODDIR/lineage_hide.log"
}

resetprop -w sys.user.0.ce_available "false"

# --- System package list ---------------------------------------------------

# Refreshed on every boot: an OTA can add system apps, and those must never be
# hooked.  Keep the previous list if PackageManager does not answer.
/system/bin/cmd package list packages -s 2>/dev/null | sed -n 's/^package://p' | sort -u \
    > "$MODDIR/system_packages.txt.new"
if [ -s "$MODDIR/system_packages.txt.new" ]; then
    chmod 0644 "$MODDIR/system_packages.txt.new"
    mv -f "$MODDIR/system_packages.txt.new" "$MODDIR/system_packages.txt"
else
    rm -f "$MODDIR/system_packages.txt.new"
fi

# --- Properties ------------------------------------------------------------

PROPS=$(getprop)
has_prop() {
    case "$PROPS" in
        *"[$1]: ["*) return 0 ;;
    esac
    return 1
}
# Writing a property leaves traces in its area, so only write real changes.
set_prop() {
    [ "$(getprop "$1")" = "$2" ] || resetprop -n "$1" "$2"
}
# Changes a property that exists; stock builds may not define it at all.
fix_prop() {
    has_prop "$1" && set_prop "$1" "$2"
}
# Supplies a value the bootloader omits when unlocked; a real one wins.
fill_prop() {
    [ -n "$(getprop "$1")" ] || resetprop -n "$1" "$2"
}
props_matching() {
    getprop | awk -F '[][]' -v pattern="$1" '$2 ~ pattern { print $2 }'
}

# These exist on OPLUS builds only; anywhere else they would stand out.
case "$(getprop ro.product.manufacturer | tr '[:upper:]' '[:lower:]')" in
    oneplus|oppo|realme)
        fill_prop ro.rom.version 1
        fill_prop ro.build.version.ota 1
        fill_prop ro.build.ota.versionname 1
        # fill_prop ro.build.version.opporom 1
    ;;
esac

if has_prop init.svc.adb_root; then resetprop -d init.svc.adb_root; fi

set_prop ro.boot.flash.locked 1
set_prop ro.boot.verifiedbootstate green
set_prop ro.boot.vbmeta.device_state locked
fill_prop ro.boot.vbmeta.avb_version 1.4
fill_prop ro.boot.vbmeta.hash_alg sha256
fill_prop ro.boot.vbmeta.size 4096
fix_prop ro.debuggable 0
fix_prop ro.force.debuggable 0
fix_prop ro.secure 1
fix_prop ro.adb.secure 1
fix_prop ro.build.type user
fix_prop ro.build.tags release-keys
case "$(getprop ro.bootmode)" in
    *recovery*) set_prop ro.bootmode unknown ;;
esac

getprop | awk -F '[][]' '$4 ~ /userdebug|test-keys|dev-keys/ { print $2 }' | while read -r prop; do
    set_prop "$prop" "$(getprop "$prop" |
        sed -E 's/userdebug/user/g; s/(test|dev)-keys/release-keys/g')"
done

model=$(getprop ro.product.model)
device=$(sed -n 's/^ro.lineage.device=//p' "/system/build.prop")
[ -n "$device" ] || device=$(getprop ro.lineage.device)
[ -n "$device" ] || device=$(getprop ro.product.device)
release=$(getprop ro.build.version.release)
id=$(getprop ro.build.id)
incremental=$(getprop ro.build.version.incremental)
fingerprint=$(
    for partition in "" vendor. odm. product. system_ext. system. bootimage.; do
        getprop "ro.${partition}build.fingerprint"
    done | choose_fingerprint "$(generate_fingerprint "$(getprop ro.product.brand)" \
        "$(getprop ro.product.name)" "$device" "$release" "$id" "$incremental")"
)

props_matching '^ro[.]product[.][^.]+[.]model$' | while read -r prop; do
    [ "$(getprop "$prop")" = "mainline" ] || set_prop "$prop" "$model"
done
props_matching '[.]build[.]fingerprint$' | while read -r prop; do
    set_prop "$prop" "$fingerprint"
done

# On a stock build the fingerprint embeds the build id and incremental.  The
# ROM's own values differ from the certified fingerprint it ships.  system_server
# read these long ago; they must not change earlier, because LineageOS uses the
# incremental to notice an OTA.
build=${fingerprint#*:}
if [ "${build%%/*}" = "$release" ]; then
    build=${build#*/}
    build=${build%%:*}
    stock_id=${build%%/*}
    stock_incremental=${build#*/}
    props_matching '^ro[.](.*[.])?build[.](display[.])?id$' | while read -r prop; do
        [ "$(getprop "$prop")" != "$id" ] || set_prop "$prop" "$stock_id"
    done
    props_matching '^ro[.](.*[.])?build[.]version[.]incremental$' | while read -r prop; do
        [ "$(getprop "$prop")" != "$incremental" ] || set_prop "$prop" "$stock_incremental"
    done
fi

fix_prop ro.product.product.device "$device"
fix_prop ro.vendor.build.security_patch "$(getprop ro.build.version.security_patch)"
fix_prop ro.config.ringtone "unknown"

getprop | awk -F '\\[|\\]: \\[|\\]' '/[Ll]ineage/ {
    key = $2
    value = $3
    if (key ~ /[Ll]ineage/) {
        system("exec resetprop -d \"" key "\"")
    } else if (value ~ /[Ll]ineage/) {
        gsub(/[Ll]ineage_?/, "", value)
        system("exec resetprop -n \"" key "\" \"" value "\"")
    }
}'

# --- SUSFS paths and maps --------------------------------------------------

[ -e "/sys/module/susfs_guard_lkm" ] && ksu_susfs() {
    case "$1" in
        "add_sus_path"*)
            echo "add $2" > "/proc/susfs_path"
        ;;
        "add_sus_map")
            echo "add $2" > "/proc/susfs_map"
        ;;
        *)
            command ksu_susfs "$@"
        ;;
    esac
}

# An App Zygote reopens every file zygote holds open.  If one of these paths
# were hidden without a working alias, its children would abort.
HELD=$(zygote_held_files)
is_held() {
    case "
$HELD
" in
        *"
$1
"*) return 0 ;;
    esac
    return 1
}

find "/data/resource-cache" "/system" "/system_ext" "/vendor" "/product"* -iname "*lineage*" -o -iname '*gapps*' | while IFS= read -r line; do
    is_held "$line" || ksu_susfs add_sus_path_loop "$line"
    [ -f "$line" ] && ksu_susfs add_sus_map "$line"
done

# libstagefright.so is deliberately not in this list.  System libraries link
# against it, so hiding it stops app_process, and with it Termux:X11, from
# starting in every app.  The installer renames the ROM-specific symbol instead.
for i in "/system/addon.d" "/data/lineageos_updates" "/data/adbroot" "/system/bin/sqlite3" "/data/storage_area" "/data/ssh" "/vendor/etc/selinux/vendor_file_contexts" "/system_ext/etc/selinux/system_ext_sepolicy.cil" "/vendor/etc/selinux/vendor_sepolicy.cil" "/vendor/etc/selinux/vendor_hwservice_contexts" "/system_ext/etc/init/init.lineage-system_ext.rc" "/system_ext/etc/permissions/AudioFX.xml" "/system_ext/etc/permissions/Updater.xml"; do
    ksu_susfs add_sus_path_loop "$i"
done

for i in "/data/adb/modules/zygisksu/lib64/libzygisk.so" "/data/adb/modules/zygisksu/lib/libzygisk.so" "$MODDIR/zygisk/arm64-v8a.so" "$MODDIR/zygisk/armeabi-v7a.so"; do
    [ -f "$i" ] && ksu_susfs add_sus_map "$i"
done

# --- Files held by zygote --------------------------------------------------

[ -n "$HELD" ] || exit 0

# True once a running app inherited the first alias, which proves that the
# Zygisk part of the module is active in this boot.
aliases_in_use() {
    local PID COPY
    COPY=$(head -n 1 "$MODDIR/fd_aliases" | cut -f2)
    [ -n "$COPY" ] || return 1
    for PID in $(/system/bin/ps -A -o PID=,UID= | awk '$2 % 100000 >= 10000 { print $1 }'); do
        # shellcheck disable=SC2010 # link targets, not file names
        ls -l "/proc/$PID/fd" 2>/dev/null | grep -qF -- "-> $COPY" && return 0
    done
    return 1
}

mapped() {
    cut -f1 "$MODDIR/fd_aliases" 2>/dev/null | grep -qxF -- "$1"
}

if [ "$(cat "$MODDIR/.fd_aliases_boot" 2>/dev/null)" = "$(cat /proc/sys/kernel/random/boot_id)" ]; then
    tries=0
    until aliases_in_use; do
        tries=$((tries + 1))
        [ "$tries" -lt 30 ] || break
        sleep 10
    done
    if [ "$tries" -lt 30 ]; then
        echo "$HELD" | while IFS= read -r line; do
            if mapped "$line"; then
                ksu_susfs add_sus_path_loop "$line"
            else
                log "$line stays visible until the next reboot: no alias yet"
            fi
        done
    else
        log "files held by zygote stay visible: no process uses the aliases; is Zygisk active?"
    fi
fi

# Pick up files that zygote started to hold since the map was written.
echo "$HELD" | while IFS= read -r line; do
    mapped "$line" || echo missing
done | grep -q missing && echo "$HELD" | refresh_aliases "$MODDIR/fd_aliases"
exit 0
