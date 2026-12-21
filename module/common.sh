# shellcheck shell=dash
# Functions shared by the installer, the boot scripts and the uninstaller.
# Sourcing this file has no side effects; tests/unit/common_test.sh covers it.

RESOURCE_CACHE="${RESOURCE_CACHE:-/data/resource-cache}"
# Survives module updates, unlike the module directory.
STATE_DIR="${STATE_DIR:-/data/adb/lineage_hide}"

HYBRID_MOUNT=/data/adb/metamodule/hybrid-mount
NOMOUNT=/data/adb/metamodule/bin/nm

# --- VFS redirection -------------------------------------------------------

# Prints the available backend: "hybrid" (Hybrid Mount), "nomount" (NoMount)
# or nothing.  Both redirect paths inside the kernel without a visible mount.
vfs_backend() {
    if [ -x "$HYBRID_MOUNT" ]; then
        echo hybrid
    elif [ -x "$NOMOUNT" ] && "$NOMOUNT" version >/dev/null 2>&1; then
        echo nomount
    fi
}

vfs_rule_add() {
    case "$(vfs_backend)" in
        hybrid) "$HYBRID_MOUNT" vfs rule add "$1" "$2" ;;
        nomount) "$NOMOUNT" rule add "$1" "$2" ;;
        *) return 1 ;;
    esac
}

vfs_rule_del() {
    case "$(vfs_backend)" in
        hybrid) "$HYBRID_MOUNT" vfs rule del "$1" ;;
        nomount) "$NOMOUNT" rule del "$1" ;;
        *) return 1 ;;
    esac
}

# vfs_unload MODULE_ID: drops the rules of an installed module.
vfs_unload() {
    case "$(vfs_backend)" in
        hybrid) "$HYBRID_MOUNT" runtime unload "$1" ;;
        nomount) "$NOMOUNT" module unload "/data/adb/modules/$1" ;;
        *) return 1 ;;
    esac
}

# --- Build identity --------------------------------------------------------

# True for a stock release fingerprint:
# brand/product/device:release/id/incremental:user/release-keys
is_stock_fingerprint() {
    case "$1" in
        *[Ll]ineage*|*[[:space:]]*|*/*/*/*/*/*/*) return 1 ;;
        ?*/?*/?*:?*/?*/?*:user/release-keys) return 0 ;;
    esac
    return 1
}

# choose_fingerprint GENERATED < candidates
# Prints the first stock fingerprint, or GENERATED when there is none.  ROMs
# usually ship the vendor's certified fingerprint; replacing it with one made
# up from ro.build.id yields a build that never existed.  A candidate equal to
# GENERATED was written by an earlier version of this module and is skipped.
choose_fingerprint() {
    local CANDIDATE
    while IFS= read -r CANDIDATE; do
        [ "$CANDIDATE" != "$1" ] || continue
        if is_stock_fingerprint "$CANDIDATE"; then
            echo "$CANDIDATE"
            return
        fi
    done
    echo "$1"
}

# generate_fingerprint BRAND PRODUCT DEVICE RELEASE ID INCREMENTAL
generate_fingerprint() {
    echo "$1/${2#lineage_}/${3#lineage_}:$4/$5/$6:user/release-keys"
}

escape_replacement() {
    printf '%s' "$1" | sed 's/[&/\\]/\\&/g'
}

# normalize_build_prop MODEL DEVICE FINGERPRINT < build.prop
# "mainline" is what stock images report for ro.product.system.model.
normalize_build_prop() {
    local MODEL DEVICE FINGERPRINT
    MODEL=$(escape_replacement "$1")
    DEVICE=$(escape_replacement "$2")
    FINGERPRINT=$(escape_replacement "$3")
    sed -E \
        -e 's/userdebug/user/g' \
        -e 's/(test|dev)-keys/release-keys/g' \
        -e "/=mainline\$/!s/^(ro\\.product\\..*\\.model=).*/\\1$MODEL/" \
        -e "s/^([^=#]*\\.build\\.fingerprint=).*/\\1$FINGERPRINT/" \
        -e "s/^(ro\\.product\\.product\\.device=).*/\\1$DEVICE/"
}

# replace_file NEW FILE: puts the content of NEW into FILE, keeping owner, mode
# and SELinux label.  FILE is swapped in by rename() after the copy has been
# verified; a write that fails halfway must not leave a truncated build.prop.
replace_file() {
    if cp -a "$2" "$2.new" 2>/dev/null &&
        cat "$1" > "$2.new" 2>/dev/null &&
        cmp -s "$1" "$2.new" &&
        mv -f "$2.new" "$2"; then
        return 0
    fi
    rm -f "$2.new"
    return 1
}

# --- Descriptor aliases ----------------------------------------------------
# See zygisk/main/cpp/fd_alias.h for why these copies exist.

# Lists the files that zygote holds open and every app inherits.  None of them
# may be hidden before the apps use a copy; see fd_alias.h.
zygote_held_files() {
    local PID
    for PID in $(pidof zygote64 zygote); do
        ls -l "/proc/$PID/fd" 2>/dev/null
    done | file_targets
}

# file_targets < output of "ls -l /proc/PID/fd": the regular files among them.
file_targets() {
    sed -n 's/^.* -> \(\/.*\)$/\1/p' | sed 's/ (deleted)$//' |
        grep -vE '^/(dev/|proc/|sys/|memfd:)' | sort -u
}

# rom_files HIDDEN_PATHS < files: prints the APKs that belong to the ROM, by
# their name or because they are in the list.
rom_files() {
    awk -v list="$1" -v pattern="$ROM_NAMES" '
        BEGIN { while ((getline path < list) > 0) hidden[++count] = path }
        !/\.apk$/ { next }
        tolower($0) ~ pattern { print; next }
        { for (i = 1; i <= count; i++) if ($0 == hidden[i] || index($0, hidden[i] "/") == 1) { print; next } }'
}

# alias_path FILE: neutral name for the copy.  Real idmaps are named after
# files in overlay directories; "@framework@" keeps the names disjoint.
alias_path() {
    local NAME
    if echo "$1" | grep -qiE 'lineage|gapps'; then
        NAME=$(echo "${1#/}" | sed -E -e 's/(lineageos|lineage|gapps)[_.]?//Ig' \
            -e 's#/overlay/#/framework/#' -e 's#/#@#g')
    else
        # Names like ApertureFrameworksBaseOverlay.apk have no part to drop.
        NAME=$(echo "$1" | cut -d / -f 2)@framework@FrameworkOverlay$(echo "$1" | cksum | cut -d ' ' -f 1).apk
    fi
    echo "$RESOURCE_CACHE/$NAME@idmap"
}

# refresh_aliases MAP < originals
# Creates missing or stale copies and rewrites MAP ("original<TAB>copy").
refresh_aliases() {
    local MAP="$1" ORIGINAL COPY
    : > "$MAP.new"
    while IFS= read -r ORIGINAL; do
        [ -f "$ORIGINAL" ] || continue
        COPY=$(alias_path "$ORIGINAL")
        if ! cmp -s "$ORIGINAL" "$COPY"; then
            rm -f "$COPY.tmp"
            if ! { cp "$ORIGINAL" "$COPY.tmp" &&
                chown 1000:1000 "$COPY.tmp" &&
                chmod 0644 "$COPY.tmp" &&
                chcon u:object_r:resourcecache_data_file:s0 "$COPY.tmp" &&
                touch -r "$ORIGINAL" "$COPY.tmp" &&
                mv -f "$COPY.tmp" "$COPY"; }; then
                rm -f "$COPY.tmp"
                continue
            fi
        fi
        printf '%s\t%s\n' "$ORIGINAL" "$COPY" >> "$MAP.new"
    done
    chmod 0644 "$MAP.new"
    mv -f "$MAP.new" "$MAP"
}

remove_aliases() {
    local ORIGINAL COPY
    [ -f "$1" ] || return 0
    while IFS="$(printf '\t')" read -r ORIGINAL COPY; do
        case "$COPY" in
            "$RESOURCE_CACHE"/*@framework@*.apk@idmap | "$RESOURCE_CACHE"/*@etc@*@idmap) rm -f "$COPY" ;;
        esac
    done < "$1"
}

# --- ROM traces ------------------------------------------------------------

# Prefix of the system partitions; tests point it to a scratch tree.
SYSTEM_ROOT="${SYSTEM_ROOT:-}"
SYSTEM_GREP=/system/bin/grep
[ -x "$SYSTEM_GREP" ] || SYSTEM_GREP="grep"

# Names of files, directories and packages: lower case, extended regexp.
ROM_NAMES='lineage|crdroid|aospa|pixelexperience|omnirom|protonaosp|seedvault|calyxos|gapps|adb_root'

# rom_packages < output of "cmd package list packages -f"
# Prints the packages that only exist because of the ROM.  Overlays of AOSP
# packages carry the ROM's product name in their path only.
rom_packages() {
    sed -n 's/^package://p' | awk -v pattern="$ROM_NAMES" '{
        at = match($0, /=[^=]*$/)
        name = substr($0, at + 1)
        # MindTheGapps and the camera that LineageOS ships.
        if (tolower($0) ~ pattern || name ~ /^com\.mtg\.gms|googlecamera\.fishfood$/) print name
    }' | sort -u
}

# Writes the package lists of the Zygisk part to directory $1.  Fails, and
# keeps the previous lists, if PackageManager does not answer.
write_package_lists() {
    local INSTALLED LIST
    INSTALLED=$(/system/bin/cmd package list packages -s -f -u 2>/dev/null)
    [ -n "$INSTALLED" ] || return 1
    echo "$INSTALLED" | rom_packages > "$1/hidden_packages.txt.new"
    {
        echo "$INSTALLED"
        /system/bin/cmd package list packages -s -f -u --factory-only 2>/dev/null
    } | package_paths "$1/hidden_packages.txt.new" > "$1/hidden_paths.txt.new"
    # Packages that see everything: the ROM's own apps would break otherwise,
    # and a launcher has to list all apps.  The user can add more.
    {
        echo "$INSTALLED" | sed -n 's/^package:.*=//p'
        /system/bin/cmd role get-role-holders android.app.role.HOME 2>/dev/null | tr ';' '\n'
        [ ! -f "$STATE_DIR/visible_packages.txt" ] || tr -d '\r' < "$STATE_DIR/visible_packages.txt"
    } | grep -E '^[A-Za-z][A-Za-z0-9_]*([.][A-Za-z0-9_]+)*$' | sort -u > "$1/system_packages.txt.new"
    for LIST in "$1/hidden_packages.txt" "$1/hidden_paths.txt" "$1/system_packages.txt"; do
        chmod 0644 "$LIST.new"
        mv -f "$LIST.new" "$LIST"
    done
}

# package_paths LIST < output of "cmd package list packages -f --factory-only"
# Prints where the packages in LIST live on the system partitions: the package
# directory, or the file if it shares its directory with others.
package_paths() {
    sed -n 's/^package://p' | awk -v list="$1" '
        BEGIN { while ((getline name < list) > 0) wanted[name] = 1 }
        {
            at = match($0, /=[^=]*$/)
            path = substr($0, 1, at - 1)
            if (!(substr($0, at + 1) in wanted) || path !~ /^\/(system|system_ext|product|vendor|odm)\//) next
            count = split(path, part, "/")
            base = part[count]
            sub(/\.apk$/, "", base)
            if (part[count - 1] == base) sub(/\/[^\/]*$/, "", path)
            print path
        }' | sort -u
}

# True when the file, or standard input, names a ROM.
mentions_rom() {
    "$SYSTEM_GREP" -qaiF -e lineage -e crdroid -e pixelexperience -e omnirom -e protonaosp \
        -e adbroot -e adb_root -- "$@"
}

# Files and directories named after the ROM, without what lies below a match.
rom_named_paths() {
    local DIR
    for DIR in "$SYSTEM_ROOT/system" "$SYSTEM_ROOT/system_ext" "$SYSTEM_ROOT/vendor" \
        "$SYSTEM_ROOT/product"* "$SYSTEM_ROOT/odm"; do
        [ ! -d "$DIR" ] || find "$DIR" 2>/dev/null
    done | awk -v pattern="$ROM_NAMES" '
        done != "" && index($0, done "/") == 1 { next }
        {
            name = $0
            sub(/.*\//, "", name)
            if (tolower(name) ~ pattern) { print; done = $0 }
        }'
}

# Configuration files that mention the ROM.  build.prop is not readable by apps
# and the hosts file belongs to the user.
rom_config_files() {
    local DIR
    for DIR in system system_ext product vendor odm; do
        DIR="$SYSTEM_ROOT/$DIR/etc"
        [ ! -d "$DIR" ] || "$SYSTEM_GREP" -rlaiF -e lineage -e crdroid -e pixelexperience -e omnirom \
            -e protonaosp -e adbroot -e adb_root "$DIR" 2>/dev/null
    done | grep -vE '(/build\.prop|/etc/hosts|\.apk)$' | sort -u
}

# True for a configuration file that a stock build would not have, as opposed
# to one that only mentions the ROM, for instance in its copyright notice.
is_rom_only_file() {
    case "$1" in
        */build-manifest.xml|*.rc) return 0 ;;
        *.xml) sed 's/The LineageOS Project//g' "$1" | mentions_rom ;;
        *) return 1 ;;
    esac
}

# Replaces every ROM name by a neutral one of the same length.  That keeps
# binary formats intact, and the size that stat() reports for the original.
neutralize() {
    sed -e 's/The LineageOS Project/The Android Project  /g' \
        -e 's/lineage/android/g; s/Lineage/Android/g; s/LINEAGE/ANDROID/g' \
        -e 's/crdroid/android/g; s/crDroid/Android/g; s/CRDROID/ANDROID/g' \
        -e 's/omnirom/android/g; s/OmniROM/Android/g; s/protonaosp/googleaosp/g' \
        -e 's/pixelexperience/pixeldevelopers/g; s/PixelExperience/PixelDevelopers/g' \
        -e 's/adbroot/adbsync/g; s/ADBRoot/ADBSync/g; s/adb_root/adb_sync/g' \
        -e 's/custom_version_prop/charger_config_prop/g'
}

# Prints COUNT bytes from OFFSET of hexadecimal data; "le" reads a number.
hex_bytes() {
    echo "$1" | cut -c $(($2 * 2 + 1))-$((($2 + $3) * 2))
}
hex_le() {
    printf '%d\n' "0x$(hex_bytes "$1" "$2" "$3" | sed -E 's/(..)(..)?(..)?(..)?/\4\3\2\1/')"
}

# neutralize_otacerts ZIP: the same for /system/etc/security/otacerts.zip, which
# holds one uncompressed PEM certificate.  Names and key change inside the
# base64 text, and with them the checksum in both headers of the entry.
neutralize_otacerts() {
    local ZIP SIZE START ENTRY DER NOISE NEW OLD_SUM NEW_SUM
    ZIP=$(xxd -p "$1" | tr -d '\n')
    # Local file header without data descriptor, method "stored".
    case "$ZIP" in
        504b0304????00000000*) ;;
        *) return 1 ;;
    esac
    SIZE=$(hex_le "$ZIP" 18 4)
    START=$((30 + $(hex_le "$ZIP" 26 2) + $(hex_le "$ZIP" 28 2)))
    ENTRY=$(hex_bytes "$ZIP" "$START" "$SIZE")
    [ "${#ENTRY}" = $((SIZE * 2)) ] || return 1
    DER=$(echo "$ENTRY" | xxd -r -p | grep -v -e '-----' | base64 -d 2>/dev/null | xxd -p | tr -d '\n')
    case "$DER" in
        *4c696e656167654f53*|*637244726f6964*) ;; # LineageOS, crDroid
        *) return 1 ;;
    esac
    # Overwrites part of the RSA modulus, the key identifiers and the signature.
    NOISE=$(echo "$DER" | sha256sum | cut -c1-40)
    NEW=$(echo "$DER" | sed -E \
        -e 's/4c696e656167654f53/416e64726f69644f53/g' \
        -e 's/637244726f6964/416e64726f6964/g' \
        -e 's/57617368696e67746f6e/43616c69666f726e6961/g; s/53656174746c65/4f616b6c616e64/g' \
        -e "s/(0282010100.{40}).{40}/\\1$NOISE/" \
        -e "s/(04160414|30168014).{40}/\\1$NOISE/g" \
        -e "s/.{40}(.{8})\$/$NOISE\\1/")
    NEW=$({
        echo "-----BEGIN CERTIFICATE-----"
        echo "$NEW" | xxd -r -p | base64 -w 64
        echo "-----END CERTIFICATE-----"
    } | xxd -p | tr -d '\n')
    [ "${#NEW}" = "${#ENTRY}" ] || return 1
    OLD_SUM=$(hex_bytes "$ZIP" 14 4)
    NEW_SUM=$(crc32_le "$NEW")
    [ "$OLD_SUM" = "$(crc32_le "$ENTRY")" ] || return 1
    # 6c69...: "lineage" in the name of the entry.
    echo "$ZIP" | sed -e "s/$ENTRY/$NEW/" -e "s/$OLD_SUM/$NEW_SUM/g" \
        -e 's/6c696e65616765/616e64726f6964/g' | xxd -r -p
}

# CRC-32 of hexadecimal data as ZIP stores it; gzip appends the same checksum.
crc32_le() {
    echo "$1" | xxd -r -p | gzip -c | tail -c 8 | head -c 4 | xxd -p
}

# busybox has no SELinux support.
label_of() {
    /system/bin/stat -c %C "$1"
}

# refresh_copies MAP < originals
# Keeps a neutral copy of each file and rewrites MAP ("original<TAB>copy").
# Owner, mode, label and time match the original.
refresh_copies() {
    local MAP="$1" ORIGINAL COPY
    : > "$MAP.new"
    while IFS= read -r ORIGINAL; do
        [ -f "$ORIGINAL" ] || continue
        COPY="$RESOURCE_CACHE/$(echo "${ORIGINAL#"$SYSTEM_ROOT"/}" | tr / @)@idmap"
        case "$ORIGINAL" in
            */otacerts.zip) neutralize_otacerts "$ORIGINAL" ;;
            *) neutralize < "$ORIGINAL" ;;
        esac > "$COPY.tmp"
        if [ "$(stat -c %s "$COPY.tmp")" != "$(stat -c %s "$ORIGINAL")" ] || mentions_rom "$COPY.tmp"; then
            rm -f "$COPY.tmp"
            continue
        fi
        if cmp -s "$COPY.tmp" "$COPY"; then
            rm -f "$COPY.tmp"
        elif ! { chown "$(stat -c %u:%g "$ORIGINAL")" "$COPY.tmp" &&
            chmod "$(stat -c %a "$ORIGINAL")" "$COPY.tmp" &&
            chcon "$(label_of "$ORIGINAL")" "$COPY.tmp" &&
            touch -r "$ORIGINAL" "$COPY.tmp" &&
            mv -f "$COPY.tmp" "$COPY"; }; then
            rm -f "$COPY.tmp"
            continue
        fi
        printf '%s\t%s\n' "$ORIGINAL" "$COPY" >> "$MAP.new"
    done
    mv -f "$MAP.new" "$MAP"
}

# --- Hiding from ordinary apps ----------------------------------------------

PACKAGES_LIST="${PACKAGES_LIST:-/data/system/packages.list}"
USERS_DIR="${USERS_DIR:-/data/user}"

# NoMount can limit a rule to a range of UIDs.
vfs_has_uid_rules() {
    [ "$(vfs_backend)" = nomount ] && grep -q -e --uid-range "$NOMOUNT"
}

# uid_gaps < UIDs: prints the ranges of application UIDs that contain none of
# them.  Isolated processes (90000 and up) are not covered.
uid_gaps() {
    sort -n | awk 'BEGIN { next_uid = 10000 }
        $1 < next_uid || $1 > 19999 { next }
        { if ($1 > next_uid) print next_uid "-" $1 - 1; next_uid = $1 + 1 }
        END { if (next_uid <= 19999) print next_uid "-19999" }'
}

# path_viewers < package names: drops the packages that check the integrity of
# the device.  They are system packages, but do not need the ROM's files, and
# whoever is exempt from SUSFS sees what other modules hide as well.  Compares
# UIDs, because a shared UID would let them in again.
path_viewers() {
    awk '
        FILENAME != "-" { uid[$1] = $2; next }
        !checked++ {
            split("com.google.android.gms com.google.android.gsf com.android.vending", name, " ")
            for (i in name) if (name[i] in uid) blocked[uid[name[i]]] = 1
        }
        !($1 in uid) || !(uid[$1] in blocked)' "$PACKAGES_LIST" -
}

# ordinary_uids LIST: the UID ranges of all apps, in every user and work
# profile, except the packages in LIST.  Also covers apps that
# get installed later.
ordinary_uids() {
    local GAPS RANGE ID
    GAPS=$(awk '
        NR == FNR { visible[$1] = 1; next }
        $1 in visible { print $2 }' "$1" "$PACKAGES_LIST" | uid_gaps)
    for ID in "$USERS_DIR"/*; do
        ID=${ID##*/}
        case "$ID" in *[!0-9]*) continue ;; esac
        for RANGE in $GAPS; do
            echo "$((ID * 100000 + ${RANGE%-*}))-$((ID * 100000 + ${RANGE#*-}))"
        done
    done
}

# True when the APK declares a service that runs in an isolated process.  Such
# a process opens the APK under a UID that no list of packages can contain.
has_isolated_service() {
    unzip -p "$1" AndroidManifest.xml 2>/dev/null | tr -d '\000' | grep -qa isolatedProcess
}

# --- Property index --------------------------------------------------------

# rename_in_index FILE OLD NEW...
# Renames nodes of /dev/__properties__/property_info, which every app can read,
# once the properties themselves are gone.  bionic searches siblings by name,
# so a NEW name qualifies only if no other name sorts between it and OLD.
rename_in_index() {
    local FILE="$1" OLD="$2" NEW NAMES
    shift 2
    mentions "$OLD" "$FILE" || return 0
    NAMES=$(LC_ALL=C tr -c 'a-zA-Z0-9_.:@-' '\n' < "$FILE")
    for NEW in "$@"; do
        [ "${#NEW}" = "${#OLD}" ] || continue
        echo "$NAMES" | LC_ALL=C awk -v old="$OLD" -v new="$NEW" '
            BEGIN { low = old < new ? old : new; high = (old < new ? new : old) "~" }
            index($0, old) == 1 || $0 == "" { next }
            $0 "" >= low && $0 "" <= high { taken = 1 }
            END { exit taken }' || continue
        replace_in_index "$FILE" "$OLD" "$NEW"
        return
    done
    return 1
}

# replace_in_index FILE OLD NEW: writes only the bytes that differ, because every
# process has the file mapped.
replace_in_index() {
    local OFFSET BYTE
    LC_ALL=C sed "s/$2/$3/g" < "$1" | cmp -l "$1" - 2>/dev/null |
        while read -r OFFSET _ BYTE; do
            # shellcheck disable=SC2059 # the format is an octal escape
            printf "\\$BYTE" | dd of="$1" bs=1 seek=$((OFFSET - 1)) conv=notrunc 2>/dev/null
        done
    ! mentions "$2" "$1"
}

# drop_property_type DIR TYPE: makes the index name another type of the same
# length instead of TYPE, and removes the area of TYPE, which must be empty.  A
# made-up type would not match the SELinux label of its file.
drop_property_type() {
    local TYPE
    [ -f "$1/u:object_r:$2:s0" ] || return 0
    TYPE=$(tr '\000' '\n' < "$1/property_info" | sed -n 's/^u:object_r:\([a-z_]*\):s0$/\1/p' |
        awk -v type="$2" 'length($0) == length(type) && $0 != type { print; exit }')
    [ -n "$TYPE" ] && [ -f "$1/u:object_r:$TYPE:s0" ] || return 1
    replace_in_index "$1/property_info" "$2" "$TYPE" && rm "$1/u:object_r:$2:s0"
}

mentions() {
    "$SYSTEM_GREP" -qaF -e "$1" -- "$2"
}
