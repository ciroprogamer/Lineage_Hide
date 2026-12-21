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

# Lists the ROM-named APKs that zygote holds open and every app inherits.
zygote_held_files() {
    local PID
    for PID in $(pidof zygote64 zygote); do
        ls -l "/proc/$PID/fd" 2>/dev/null
    done | sed -n 's/^.* -> \(\/.*\.apk\)$/\1/p' | grep -iE 'lineage|gapps' | sort -u
}

# alias_path FILE: neutral name for the copy.  Real idmaps are named after
# files in overlay directories; "@framework@" keeps the names disjoint.
alias_path() {
    local NAME
    NAME=$(echo "${1#/}" | sed -E -e 's/(lineageos|lineage|gapps)[_.]?//Ig' \
        -e 's#/overlay/#/framework/#' -e 's#/#@#g')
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
            "$RESOURCE_CACHE"/*@framework@*.apk@idmap) rm -f "$COPY" ;;
        esac
    done < "$1"
}
