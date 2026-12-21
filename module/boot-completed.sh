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

# --- Package lists ----------------------------------------------------------

# Refreshed on every boot, because an OTA can add system apps.
write_package_lists "$MODDIR" || log "PackageManager did not answer; the package lists may be outdated"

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

getprop | awk -F '\\[|\\]: \\[|\\]' '$2 !~ /[Ll]ineage/ && $3 ~ /[Ll]ineage/ {
    gsub(/[Ll]ineage_?/, "", $3)
    system("exec resetprop -n \"" $2 "\" \"" $3 "\"")
}'
removed=$(props_matching '[Ll]ineage|^init[.]svc[.]adb_root$')
for prop in $removed; do resetprop -d "$prop"; done
# A deleted entry leaves a gap that no stock device has.  Tools without this
# option print their usage and change nothing.
for prop in $removed; do resetprop -Z -c "$prop" >/dev/null 2>&1; done

# What is left is the index that maps names to SELinux types.
PROPERTIES=/dev/__properties__
index_time=
INDEX="$PROPERTIES/property_info"
if [ -z "$(props_matching '[Ll]ineage')" ] && [ -f "$INDEX" ]; then
    # Seconds and nanoseconds; busybox handles seconds only.
    index_time=$(/system/bin/stat -c '%Y %y' "$INDEX" | sed -E 's/^([0-9]+) .*[.]([0-9]+) .*/\1 \2/')
    /system/bin/touch -r "$INDEX" "$MODDIR/.index_time"
    rename_in_index "$INDEX" lineage license linemap linkage ||
        log "the property index still names the ROM"
    if ! getprop -Z | grep -q ':custom_version_prop:'; then
        drop_property_type "$PROPERTIES" custom_version_prop || log "the property type of the ROM stays visible"
    fi
    /system/bin/touch -r "$MODDIR/.index_time" "$INDEX"
    rm -f "$MODDIR/.index_time"
fi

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

# The change of the index also shows in its ctime, which touch cannot set.
if [ -n "$index_time" ]; then
    # shellcheck disable=SC2086 # seconds and nanoseconds
    ksu_susfs add_sus_kstat_statically "$INDEX" default default default default \
        $index_time $index_time $index_time default default >/dev/null
fi

# SUSFS hides a path from every app, the ROM's own included, except from the
# packages in this filter.  Without it only files that no app opens can be
# hidden; launcher icons, for example, are read from the APKs.
filter=
path_viewers < "$MODDIR/system_packages.txt" > "$MODDIR/.viewers"
if ksu_susfs set_sus_path_uid_filter "$(tr '\n' ',' < "$MODDIR/.viewers" | sed 's/,$//')" \
    >/dev/null 2>&1; then
    filter=1
else
    log "SUSFS has no UID filter; the ROM's package directories stay visible"
fi

# "_loop" repeats the mark: it is lost when the kernel drops the inode.
hide_path() {
    ksu_susfs add_sus_path_loop "$1"
    [ ! -f "$1" ] || ksu_susfs add_sus_map "$1"
}

ordinary_ranges=
# Hides a package directory from ordinary apps but not from isolated processes.
hide_from_ordinary_apps() {
    vfs_has_uid_rules || return 1
    [ -n "$ordinary_ranges" ] || ordinary_ranges=$(ordinary_uids "$MODDIR/.viewers")
    local RANGE
    for RANGE in $ordinary_ranges; do
        "$NOMOUNT" rule add --whiteout --uid-range "$RANGE" "$1" >/dev/null || return 1
    done
}

if [ -n "$filter" ]; then
    # With the idmap of each overlay.
    sed 'p; s#^/##; s#/#@#g; s#.*#/data/resource-cache/&@idmap#' "$MODDIR/hidden_paths.txt"
fi | while IFS= read -r line; do [ ! -e "$line" ] || echo "$line"; done > "$MODDIR/.packages"
{
    find /data/resource-cache -iname '*lineage*' -o -iname '*gapps*'
    rom_named_paths
} | if [ -n "$filter" ]; then cat; else grep -iE '/[^/]*(lineage|gapps)[^/]*$'; fi |
    sort -u > "$MODDIR/.named"
# Files that mention the ROM, except below a path that gets hidden as a whole.
rom_config_files | awk '
    FILENAME != "-" { hidden[++count] = $0 "/"; next }
    {
        for (i = 1; i <= count; i++) if (index($0 "/", hidden[i]) == 1) next
        print
    }' "$MODDIR/.named" "$MODDIR/.packages" - > "$MODDIR/.config"

: > "$MODDIR/.shared"
while IFS= read -r line; do
    if is_rom_only_file "$line"; then
        echo "$line" >> "$MODDIR/.named"
    else
        echo "$line" >> "$MODDIR/.shared"
    fi
done < "$MODDIR/.config"

# An App Zygote reopens every file zygote holds open.  If one of these files
# were hidden without a working alias, its children would abort.
zygote_held_files > "$MODDIR/.held"
sort -u "$MODDIR/.named" "$MODDIR/.packages" | awk -v held="$MODDIR/.held" -v later="$MODDIR/.later" '
    BEGIN { printf "" > later; while ((getline file < held) > 0) files[++count] = file }
    {
        for (i = 1; i <= count; i++)
            if (files[i] == $0 || index(files[i], $0 "/") == 1) { print > later; next }
        print
    }' > "$MODDIR/.now"
while IFS= read -r line; do
    apk="$line/${line##*/}.apk"
    if [ -f "$apk" ] && has_isolated_service "$apk"; then
        hide_from_ordinary_apps "$line" || log "$line stays visible: its isolated processes need it"
    else
        hide_path "$line"
    fi
done < "$MODDIR/.now"

# libstagefright.so is deliberately not in this list.  System libraries link
# against it, so hiding it stops app_process, and with it Termux:X11, from
# starting in every app.  The installer renames the ROM-specific symbol instead.
# /data/storage_area is not either: it is part of AOSP since Android 16.
for i in "/system/addon.d" "/data/lineageos_updates" "/data/adbroot" "/system/bin/sqlite3" "/data/ssh"; do
    ksu_susfs add_sus_path_loop "$i"
done

# Ordinary apps read a neutral copy of the files that stock builds have, too.
redirect_file() {
    # Scheme 3: app processes from which KernelSU unmounts modules.
    if ksu_susfs add_open_redirect "$1" "$2" 3 >/dev/null 2>&1; then
        # fstat() on the copy has to agree with stat() on the path.
        ksu_susfs add_sus_kstat_statically "$2" "$(stat -c %i "$1")" "$(stat -c %d "$1")" 1 default \
            "$(stat -c %X "$1")" 0 "$(stat -c %Y "$1")" 0 "$(stat -c %Z "$1")" 0 default default >/dev/null
        return 0
    fi
    vfs_has_uid_rules || return 1
    [ -n "$ordinary_ranges" ] || ordinary_ranges=$(ordinary_uids "$MODDIR/.viewers")
    local RANGE
    for RANGE in $ordinary_ranges; do
        "$NOMOUNT" rule add --uid-range "$RANGE" "$1" "$2" >/dev/null || return 1
    done
}

refresh_copies "$MODDIR/clean_copies" < "$MODDIR/.shared"
while IFS= read -r line; do
    copy=$(awk -F '\t' -v file="$line" '$1 == file { print $2 }' "$MODDIR/clean_copies")
    if [ -n "$copy" ] && redirect_file "$line" "$copy"; then continue; fi
    case "$line" in
        # Missing files are less telling than these contents.
        */etc/selinux/*|*/otacerts.zip) ksu_susfs add_sus_path_loop "$line" ;;
        *) log "$line still mentions the ROM" ;;
    esac
done < "$MODDIR/.shared"
rm -f "$MODDIR/.named" "$MODDIR/.packages" "$MODDIR/.config" "$MODDIR/.shared" "$MODDIR/.now"

for i in "/data/adb/modules/zygisksu/lib64/libzygisk.so" "/data/adb/modules/zygisksu/lib/libzygisk.so" "$MODDIR/zygisk/arm64-v8a.so" "$MODDIR/zygisk/armeabi-v7a.so"; do
    [ -f "$i" ] && ksu_susfs add_sus_map "$i"
done

# --- Files held by zygote --------------------------------------------------

rom_files "$MODDIR/hidden_paths.txt" < "$MODDIR/.held" > "$MODDIR/.rom_held"
# The names of these files must not show in the memory maps either way.
while IFS= read -r line; do ksu_susfs add_sus_map "$line"; done < "$MODDIR/.rom_held"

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

# True when every held file in or below $1 has an alias.
mapped() {
    awk -F '\t' -v path="$1" '
        FILENAME ~ /fd_aliases$/ { alias[$1] = 1; next }
        ($0 == path || index($0, path "/") == 1) && !($0 in alias) { missing = 1 }
        END { exit missing }' "$MODDIR/fd_aliases" "$MODDIR/.held"
}

if [ -s "$MODDIR/.later" ] &&
    [ "$(cat "$MODDIR/.fd_aliases_boot" 2>/dev/null)" = "$(cat /proc/sys/kernel/random/boot_id)" ]; then
    tries=0
    until aliases_in_use; do
        tries=$((tries + 1))
        [ "$tries" -lt 30 ] || break
        sleep 10
    done
    if [ "$tries" -lt 30 ]; then
        while IFS= read -r line; do
            if mapped "$line"; then
                hide_path "$line"
            else
                log "$line stays visible until the next reboot: no alias yet"
            fi
        done < "$MODDIR/.later"
    else
        log "files held by zygote stay visible: no process uses the aliases; is Zygisk active?"
    fi
fi

# Pick up files that zygote started to hold since the map was written.
while IFS= read -r line; do
    mapped "$line" || echo missing
done < "$MODDIR/.rom_held" | grep -q missing &&
    refresh_aliases "$MODDIR/fd_aliases" < "$MODDIR/.rom_held"
rm -f "$MODDIR/.held" "$MODDIR/.later" "$MODDIR/.rom_held" "$MODDIR/.viewers"
exit 0
