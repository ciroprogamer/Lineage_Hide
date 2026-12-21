# Unit test for module/common.sh and the command wrappers.
# Usage: busybox sh common_test.sh ROOT_DIR SCRATCH_DIR
# shellcheck shell=dash disable=SC2329
export LC_ALL=C
ROOT_DIR=$1
WORK_DIR=$2
RESOURCE_CACHE="$WORK_DIR/cache"
STATE_DIR="$WORK_DIR/state"
. "$ROOT_DIR/module/common.sh"

command -v xxd >/dev/null || xxd() { "${BUSYBOX:-busybox}" xxd "$@"; }

expect() {
    if [ "$2" != "$3" ]; then
        printf 'failed: %s\n  expected: %s\n  actual:   %s\n' "$1" "$2" "$3" >&2
        exit 1
    fi
}

# --- fingerprints
STOCK=google/tegu/tegu:16/BP4A.260205.001/14624666:user/release-keys
MADE_UP=$(generate_fingerprint google lineage_tegu tegu 16 BP4A.251205.006 e909399a1e)
expect "generated name is scrubbed" \
    google/tegu/tegu:16/BP4A.251205.006/e909399a1e:user/release-keys "$MADE_UP"
expect "shipped fingerprint wins" "$STOCK" \
    "$(printf '%s\n' "" "$STOCK" | choose_fingerprint "$MADE_UP")"
expect "fingerprint left by an older version is replaced" "$STOCK" \
    "$(printf '%s\n' "$MADE_UP" "$STOCK" | choose_fingerprint "$MADE_UP")"
expect "ROM fingerprints are rejected" "$MADE_UP" \
    "$(printf '%s\n' "x/lineage_x/x:16/A/1:user/release-keys" \
        "x/x/x:16/A/1:userdebug/release-keys" "x/x/x:16/A/1:user/test-keys" \
        "x/x/x:16/A/1/2:user/release-keys" "x" | choose_fingerprint "$MADE_UP")"

# --- build.prop
ACTUAL=$(normalize_build_prop 'A&B 1/2' tegu "$STOCK" <<'EOF'
# comment
ro.product.system.model=mainline
ro.product.product.model=AT&T
ro.system.build.fingerprint=x/lineage_x/x:16/A/1:userdebug/test-keys
ro.build.version.preview_sdk_fingerprint=REL
ro.build.type=userdebug
ro.build.tags=dev-keys
ro.product.product.device=generic
ro.build.version.incremental=e909399a1e
EOF
)
expect "build.prop" "# comment
ro.product.system.model=mainline
ro.product.product.model=A&B 1/2
ro.system.build.fingerprint=$STOCK
ro.build.version.preview_sdk_fingerprint=REL
ro.build.type=user
ro.build.tags=release-keys
ro.product.product.device=tegu
ro.build.version.incremental=e909399a1e" "$ACTUAL"
expect "build.prop is stable" "$ACTUAL" \
    "$(echo "$ACTUAL" | normalize_build_prop 'A&B 1/2' tegu "$STOCK")"

# --- file replacement
echo old > "$WORK_DIR/target"
chmod 0600 "$WORK_DIR/target"
echo new > "$WORK_DIR/source"
replace_file "$WORK_DIR/source" "$WORK_DIR/target"
expect "replaced" "new 600" "$(cat "$WORK_DIR/target") $(stat -c %a "$WORK_DIR/target")"
cmp() { return 1; } # a write that came out wrong
replace_file "$WORK_DIR/target" "$WORK_DIR/source" && expect "reports the failure" 1 0
unset -f cmp
expect "a failed write leaves no trace" "new source target" \
    "$(cat "$WORK_DIR/source") $(cd "$WORK_DIR" && echo so* ta*)"

# --- aliases
expect "alias of the platform resources" \
    "$RESOURCE_CACHE/system@framework@org.platform-res.apk@idmap" \
    "$(alias_path /system/framework/org.lineageos.platform-res.apk)"
expect "alias never matches a real idmap name" \
    "$RESOURCE_CACHE/product@framework@framework-res__tegu__auto_generated_rro_product.apk@idmap" \
    "$(alias_path /product/overlay/framework-res__lineage_tegu__auto_generated_rro_product.apk)"

chown() { :; } # needs root
chcon() { :; }
mkdir -p "$RESOURCE_CACHE" "$WORK_DIR/overlay"
ORIGINAL="$WORK_DIR/overlay/LineageOverlay.apk"
MAP="$WORK_DIR/map"
echo one > "$ORIGINAL"
printf '%s\n' "$ORIGINAL" "$WORK_DIR/overlay/LineageGone.apk" | refresh_aliases "$MAP"
COPY=$(alias_path "$ORIGINAL")
expect "map lists existing files only" "$(printf '%s\t%s' "$ORIGINAL" "$COPY")" "$(cat "$MAP")"
expect "copy content" one "$(cat "$COPY")"
case "$COPY" in *[Ll]ineage*) expect "neutral name" "" "$COPY" ;; esac
echo two > "$ORIGINAL"
echo "$ORIGINAL" | refresh_aliases "$MAP"
expect "stale copy is replaced" two "$(cat "$COPY")"
echo real > "$RESOURCE_CACHE/product@overlay@Stock.apk@idmap"
printf '/x\t%s\n' "$RESOURCE_CACHE/product@overlay@Stock.apk@idmap" >> "$MAP"
remove_aliases "$MAP"
expect "only own copies are removed" "product@overlay@Stock.apk@idmap" "$(ls "$RESOURCE_CACHE")"

# --- ROM packages
LISTING='package:/product/app/Etar/Etar.apk=org.lineageos.etar
package:/product/overlay/Dialer__lineage_tegu__auto_generated_rro_product.apk=com.android.dialer.auto_generated_rro_product__
package:/system_ext/priv-app/Seedvault/Seedvault.apk=com.stevesoltys.seedvault
package:/system/framework/org.lineageos.platform-res.apk=lineageos.platform
package:/data/app/~~a==/com.android.settings-b==/base.apk=com.android.settings
package:/product/priv-app/Phonesky/Phonesky.apk=com.android.vending'
echo "$LISTING" | rom_packages > "$WORK_DIR/hidden"
expect "ROM packages" "com.android.dialer.auto_generated_rro_product__
com.stevesoltys.seedvault
lineageos.platform
org.lineageos.etar" "$(cat "$WORK_DIR/hidden")"
expect "where they live" "/product/app/Etar
/product/overlay/Dialer__lineage_tegu__auto_generated_rro_product.apk
/system/framework/org.lineageos.platform-res.apk
/system_ext/priv-app/Seedvault" "$(echo "$LISTING" | package_paths "$WORK_DIR/hidden")"

expect "files behind descriptors" "/data/resource-cache/a.apk@idmap
/product/overlay/B.apk
/system/framework/framework-res.apk" "$(file_targets <<'EOF'
total 0
lrwx------ 1 root root 64 2026-01-01 00:00 0 -> /dev/null
lr-x------ 1 root root 64 2026-01-01 00:00 3 -> /system/framework/framework-res.apk
lr-x------ 1 root root 64 2026-01-01 00:00 4 -> /product/overlay/B.apk (deleted)
lr-x------ 1 root root 64 2026-01-01 00:00 5 -> /data/resource-cache/a.apk@idmap
lrwx------ 1 root root 64 2026-01-01 00:00 6 -> /sys/kernel/tracing/trace_marker
lrwx------ 1 root root 64 2026-01-01 00:00 7 -> /memfd:jit (deleted)
lrwx------ 1 root root 64 2026-01-01 00:00 8 -> socket:[1234]
EOF
)"
echo /product/overlay/ApertureOverlay.apk >> "$WORK_DIR/paths"
echo /product/app/Etar >> "$WORK_DIR/paths"
expect "held files of the ROM" "/product/overlay/ApertureOverlay.apk
/product/app/Etar/Etar.apk
/vendor/overlay/LineageSdkOverlay.apk" "$(printf '%s\n' /product/overlay/ApertureOverlay.apk \
    /product/app/Etar/Etar.apk /product/app/Etar/lib.so /vendor/overlay/LineageSdkOverlay.apk \
    /system/framework/framework-res.apk /product/app/Etar2/x.apk | rom_files "$WORK_DIR/paths")"
case "$(alias_path /product/overlay/ApertureOverlay.apk)" in
    "$RESOURCE_CACHE/product@framework@FrameworkOverlay"[0-9]*".apk@idmap") ;;
    *) expect "alias without a ROM name" neutral "$(alias_path /product/overlay/ApertureOverlay.apk)" ;;
esac

# --- ROM files
SYSTEM_ROOT="$WORK_DIR/root"
mkdir -p "$SYSTEM_ROOT/system/etc/permissions" "$SYSTEM_ROOT/product/app/LineageParts" "$SYSTEM_ROOT/vendor/etc"
echo '<a name="org.lineageos.x"/>' > "$SYSTEM_ROOT/system/etc/permissions/org.lineageos.x.xml"
echo '<a name="org.lineageos.x"/>' > "$SYSTEM_ROOT/system/etc/permissions/other.xml"
echo '<!-- Copyright The LineageOS Project --><a/>' > "$SYSTEM_ROOT/system/etc/permissions/stock.xml"
echo '<a/>' > "$SYSTEM_ROOT/system/etc/permissions/clean.xml"
echo 'ro.x=lineage' > "$SYSTEM_ROOT/system/etc/build.prop"
echo apk > "$SYSTEM_ROOT/product/app/LineageParts/LineageParts.apk"
printf 'a\000lineage\000b' > "$SYSTEM_ROOT/vendor/etc/policy"
expect "files named after the ROM, topmost only" "/product/app/LineageParts
/system/etc/permissions/org.lineageos.x.xml" "$(rom_named_paths | sed "s#^$SYSTEM_ROOT##" | sort)"
expect "files that mention it" "/system/etc/permissions/org.lineageos.x.xml
/system/etc/permissions/other.xml
/system/etc/permissions/stock.xml
/vendor/etc/policy" "$(rom_config_files | sed "s#^$SYSTEM_ROOT##")"
is_rom_only_file "$SYSTEM_ROOT/system/etc/permissions/other.xml" || expect "ROM configuration" yes no
is_rom_only_file "$SYSTEM_ROOT/system/etc/permissions/stock.xml" && expect "copyright notice only" no yes
is_rom_only_file "$SYSTEM_ROOT/vendor/etc/policy" && expect "binary file" no yes

label_of() { echo label; }
printf '%s\n' "$SYSTEM_ROOT/vendor/etc/policy" "$SYSTEM_ROOT/system/etc/permissions/stock.xml" \
    "$SYSTEM_ROOT/gone" | refresh_copies "$WORK_DIR/copies"
expect "copies" "2" "$(wc -l < "$WORK_DIR/copies" | tr -d ' ')"
COPY="$RESOURCE_CACHE/vendor@etc@policy@idmap"
expect "binary copy keeps its layout" "$(printf 'a\000android\000b' | od -c)" "$(od -c < "$COPY")"
expect "copyright copy keeps its size" "$(wc -c < "$SYSTEM_ROOT/system/etc/permissions/stock.xml")" \
    "$(wc -c < "$RESOURCE_CACHE/system@etc@permissions@stock.xml@idmap")"
remove_aliases "$WORK_DIR/copies"
expect "copies are removed" "product@overlay@Stock.apk@idmap" "$(ls "$RESOURCE_CACHE")"
for WORD in lineage LineageOS LINEAGE crDroid OmniROM protonaosp PixelExperience adbroot ADBRootService \
    adb_root custom_version_prop "The LineageOS Project"; do
    expect "neutral word for $WORD has the same length" "${#WORD}" "$(printf %s "$WORD" | neutralize | wc -c | tr -d ' ')"
    printf %s "$WORD" | neutralize | mentions_rom && expect "neutral word for $WORD" "" "$WORD"
done

# --- OTA certificate; the archive holds a certificate with a made-up key
base64 -d > "$WORK_DIR/otacerts.zip" <<'EOF'
UEsDBBQAAAAAAAAAITrr48O0PgUAAD4FAAAbAAAAbGluZWFnZS9yZWxlYXNla2V5Lng1MDkucGVtLS0tLS1CRUdJTiBDRVJUSUZJ
Q0FURS0tLS0tCk1JSURzekNDQXB1Z0F3SUJBZ0lKQU5sS2dXMWlTZ0JRTUEwR0NTcUdTSWIzRFFFQkJRVUFNSEF4Q3pBSkJnTlYK
QkFZVEFsVlRNUk13RVFZRFZRUUlEQXBYWVhOb2FXNW5kRzl1TVJBd0RnWURWUVFIREFkVFpXRjBkR3hsTVJJdwpFQVlEVlFRS0RB
bE1hVzVsWVdkbFQxTXhFakFRQmdOVkJBc01DVXhwYm1WaFoyVlBVekVTTUJBR0ExVUVBd3dKClRHbHVaV0ZuWlU5VE1CNFhEVEUz
TURFd056QTBNakV5TmxvWERUUTBNRFV5TlRBME1qRXlObG93Y0RFTE1Ba0cKQTFVRUJoTUNWVk14RXpBUkJnTlZCQWdNQ2xkaGMy
aHBibWQwYjI0eEVEQU9CZ05WQkFjTUIxTmxZWFIwYkdVeApFakFRQmdOVkJBb01DVXhwYm1WaFoyVlBVekVTTUJBR0ExVUVDd3dK
VEdsdVpXRm5aVTlUTVJJd0VBWURWUVFECkRBbE1hVzVsWVdkbFQxTXdnZ0VpTUEwR0NTcUdTSWIzRFFFQkFRVUFBNElCRHdBd2dn
RUtBb0lCQVFDYVFkZHgKbThEbENpOVVlWjdENkEweVYzeWh4dXNRTlZwL3BNbnVFemhkZ3FmTThSWTdZSVdxei9RWlBtT0lyZEwz
SEVGbQppN0RWK2g5RWFZNnoyUDBpUjJ5UnR0c0FKVXB2bExuZUF5aE5jcGU4NFFZclVIV2F2K1FKTGxONG5jTG5EREZXCmU2REY2
ZzgwV1g2anlPMFNOMXlCcHN2d0ZUcGZoS25POHhnOVlvZXMwZlliUUdXS3I5VDVIa05vamJMWC9DRkcKYTVDMTJ2OGtTVzZUdU4w
Q0oweHhscnZnQlNwUGRKbSs0d2d0VW5lY3dlWUxNRlY2bjhUcERqTllmYUxIN0JFMgpXNENseXU4VU9WNkRxTTN5Rnp4aGhxdlE5
Um8vWkltdTAvZ2RRbWVNc2RiN0lFVnFqN1RaL2lOSWJaSzMzQUVtClMzQ1Z1dDhFS1U1em1MMmxBZ01CQUFHalVEQk9NQjBHQTFV
ZERnUVdCQlJnbVZmUTdwaUIxTmhHa09nRGhzY2oKdHpqU0l6QWZCZ05WSFNNRUdEQVdnQlJnbVZmUTdwaUIxTmhHa09nRGhzY2p0
empTSXpBTUJnTlZIUk1FQlRBRApBUUgvTUEwR0NTcUdTSWIzRFFFQkJRVUFBNElCQVFCajZRTzl5MjRvWFpMSC9ERm1tOUFGT20r
azJRNURlSzNpCkYweUJ0dXNnVllxLzlDbGVrOGo5TW1lYzBRWTdjS1hhRDBSNXJ1TVlUWUszN0NGV2k4RDFLbCtVeWY0emFKM1MK
Qnp4eHB0c1FSWHF2NUJsT2c3anRJbGVNd2ZZcllKWEsvelJwbnRNSVBYS24zQkZHZTdEbEdrK0V1ZTRqV0kzQwo5eXhobHNzQU5X
cWYxQWsrYzZqZEVrZDhzZVliVUlXNjd5Ulpqc1A0TFdLWHpBRTJhNkRWQ2o5MHFkNFRTSDJ5CjV4eFJocnZ3SlZxUHhQa3VZNWpO
QWpkc29kWUxRSFdxM3hSSmZyUG9IVktIdlBFbVc1REYraTlrbWM0RE9HMmkKMXd4QmRxdmdGVXAvdE9rZVU0aTk4aWRja2NiN01H
V2F6d1E1YnFQWURVSjNyT0VXUzRDeQotLS0tLUVORCBDRVJUSUZJQ0FURS0tLS0tClBLAQIUAxQAAAAAAAAAITrr48O0PgUAAD4F
AAAbAAAAAAAAAAAAAACAAQAAAABsaW5lYWdlL3JlbGVhc2VrZXkueDUwOS5wZW1QSwUGAAAAAAEAAQBJAAAAdwUAAAAA
EOF
neutralize_otacerts "$WORK_DIR/otacerts.zip" > "$WORK_DIR/neutral.zip" || expect "otacerts" 0 1
expect "archive size" "$(wc -c < "$WORK_DIR/otacerts.zip")" "$(wc -c < "$WORK_DIR/neutral.zip")"
mentions_rom "$WORK_DIR/neutral.zip" && expect "archive names" clean ROM
CERTIFICATE=$(tr -d '\000' < "$WORK_DIR/neutral.zip" | sed -n '/^[A-Za-z0-9+\/=]\{4,64\}$/p' | base64 -d | tr -d '\000')
case "$CERTIFICATE" in *LineageOS*) expect "certificate subject" AndroidOS LineageOS ;; *AndroidOS*) ;; *) expect "certificate" valid damaged ;; esac
ZIP=$(xxd -p "$WORK_DIR/neutral.zip" | tr -d '\n')
ENTRY=$(hex_bytes "$ZIP" $((30 + $(hex_le "$ZIP" 26 2))) "$(hex_le "$ZIP" 18 4)")
expect "checksum of the entry" "$(crc32_le "$ENTRY")" "$(hex_bytes "$ZIP" 14 4)"
neutralize_otacerts "$WORK_DIR/source" > /dev/null && expect "not an archive" 1 0
neutralize_otacerts "$WORK_DIR/neutral.zip" > /dev/null && expect "nothing to do" 1 0

# --- UIDs
expect "gaps between visible apps" "10000-10004 10006-10006 10009-19999" \
    "$(printf '%s\n' 10008 10005 1000 10007 10007 99001 | uid_gaps | tr '\n' ' ' | sed 's/ $//')"
expect "no visible app" "10000-19999" "$(printf '' | uid_gaps)"
PACKAGES_LIST="$WORK_DIR/packages.list"
USERS_DIR="$WORK_DIR/users"
mkdir -p "$USERS_DIR/0" "$USERS_DIR/10" "$USERS_DIR/x"
printf 'com.a 10000 0 /x\ncom.b 10005 0 /x\ncom.system 1000 0 /x\n' > "$PACKAGES_LIST"
printf 'com.a\ncom.system\n' > "$WORK_DIR/system_packages.txt"
expect "every user" "10001-19999 1010001-1019999" "$(ordinary_uids "$WORK_DIR/system_packages.txt" | tr '\n' ' ' | sed 's/ $//')"

printf 'com.google.android.gms 10153 0 /x\ncom.google.shared 10153 0 /x\ncom.android.vending 10131 0 /x\ncom.b 10005 0 /x\n' > "$PACKAGES_LIST"
expect "integrity checkers do not see hidden paths" "com.b com.not.installed" \
    "$(printf '%s\n' com.android.vending com.b com.google.android.gms com.google.shared com.not.installed |
        path_viewers | tr '\n' ' ' | sed 's/ $//')"
expect "nobody to block" "com.b" "$(PACKAGES_LIST=/dev/null; echo com.b | path_viewers)"

# --- property index
printf 'lib_gui\000lineage\000lineagelegal\000llk\000' > "$WORK_DIR/index"
rename_in_index "$WORK_DIR/index" lineage license || expect "rename" 0 1
expect "nodes are renamed in place" "lib_gui license licenselegal llk" "$(tr '\000' ' ' < "$WORK_DIR/index" | sed 's/ $//')"
rename_in_index "$WORK_DIR/index" lineage license || expect "nothing left to rename" 0 1
printf 'lib_gui\000limit\000lineage\000llk\000' > "$WORK_DIR/index"
rename_in_index "$WORK_DIR/index" lineage license linemap || expect "second choice" 0 1
expect "a name that breaks the order is skipped" "lib_gui limit linemap llk" "$(tr '\000' ' ' < "$WORK_DIR/index" | sed 's/ $//')"
rename_in_index "$WORK_DIR/index" linemap license && expect "no name fits" 1 0
AREAS="$WORK_DIR/areas"
mkdir "$AREAS"
printf 'u:object_r:abc_prop:s0\000u:object_r:custom_version_prop:s0\000u:object_r:dalvik_runtime_prop:s0\000' > "$AREAS/property_info"
touch "$AREAS/u:object_r:abc_prop:s0" "$AREAS/u:object_r:custom_version_prop:s0"
drop_property_type "$AREAS" custom_version_prop && expect "the replacement must exist" 1 0
touch "$AREAS/u:object_r:dalvik_runtime_prop:s0"
drop_property_type "$AREAS" custom_version_prop || expect "drop a type" 0 1
expect "an existing type takes its place" \
    "u:object_r:abc_prop:s0 u:object_r:dalvik_runtime_prop:s0 u:object_r:dalvik_runtime_prop:s0" \
    "$(tr '\000' ' ' < "$AREAS/property_info" | sed 's/ $//')"
expect "its area is gone" "property_info u:object_r:abc_prop:s0 u:object_r:dalvik_runtime_prop:s0" \
    "$(ls "$AREAS" | tr '\n' ' ' | sed 's/ $//')"

# --- command wrappers, with stubs instead of the Android binaries
BIN="$WORK_DIR/bin"
mkdir -p "$BIN"
SH="${WRAPPER_SHELL:-bash}"
cat > "$BIN/id" <<'EOF'
#!/bin/sh
echo "$FAKE_UID"
EOF
echo '#!/bin/sh' > "$BIN/getprop"
cat > "$BIN/service.orig" <<'EOF'
#!/bin/sh
echo run >> "$RUNS"
if [ "$1" = list ]; then
    printf 'Found 4 services:\n0\tactivity: [a.IA]\n1\tlineagehardware: []\n2\tprofile: [lineageos.app.IProfileManager]\n3\twindow: [w.IW]\n'
else
    echo "original $*"
fi
EOF
cat > "$BIN/cmd" <<'EOF'
#!/bin/sh
shift
case "$1" in
    list) printf 'package:com.a\npackage:org.lineageos.jelly\npackage:com.b\n' ;;
    fail) exit 3 ;;
    quiet) exit 0 ;;
esac
EOF
chmod +x "$BIN"/*
export RUNS="$WORK_DIR/runs"
wrapper() {
    local NAME="$1"
    export FAKE_UID="$2"
    shift 2
    : > "$RUNS"
    sed "s#^PATH=.*#PATH=\"$BIN:\$PATH\"#" "$ROOT_DIR/module/system/bin/$NAME" > "$WORK_DIR/$NAME"
    "$SH" "$WORK_DIR/$NAME" "$@"
}
wrapper service 0 call activity 1 > "$WORK_DIR/out"
expect "root call reaches the original once" "original call activity 1" "$(cat "$WORK_DIR/out")"
expect "root call is not repeated" 1 "$(wc -l < "$RUNS" | tr -d ' ')"
expect "root sees every service" 5 "$(wrapper service 0 list | wc -l | tr -d ' ')"
expect "profile owner's system uid is not an app" 5 "$(wrapper service 1001000 list | wc -l | tr -d ' ')"
expect "app list" "$(printf 'Found 2 services:\n0\tactivity: [a.IA]\n1\twindow: [w.IW]')" \
    "$(wrapper service 10123 list)"
expect "app check" "Service profile: not found" "$(wrapper service 10123 check profile)"
expect "app call" "original call activity 1" "$(wrapper service 10123 call activity 1)"
wrapper service 10123 call lineagehardware 1 2>/dev/null
expect "app call to a hidden service" 10 $?
expect "app package list" "$(printf 'package:com.a\npackage:com.b')" "$(wrapper pm 10123 list packages)"
expect "root package list" 3 "$(wrapper pm 0 list packages | wc -l | tr -d ' ')"
wrapper pm 10123 fail
expect "exit status is kept" 3 $?
wrapper pm 10123 quiet
expect "no output is not an error" 0 $?

# The wrapper for cmd and dumpsys.  The stub answers like the real command.
cat > "$BIN/cmd.orig" <<'EOF'
#!/bin/sh
case "$*" in
    -l) printf 'Currently running services:\n  activity\n  lineagehardware\n  adbroot_service\n  profile\n  profiling_service\n' ;;
    "package list packages") printf 'package:com.a\npackage:org.lineageos.jelly\npackage:com.mtg.gms\npackage:com.ncsoft.lineage\n' ;;
    "package list packages -f") printf 'package:/product/app/Gms/Gms.apk=com.mtg.gms\npackage:/data/app/a/base.apk=com.a\n' ;;
    "package list features") printf 'feature:org.lineageos.android\nfeature:android.hardware.wifi\n' ;;
    "package path "*) echo "path for $3" >&2; exit 1 ;;
    *) echo "original $*" ;;
esac
EOF
chmod +x "$BIN/cmd.orig"
wrapper_cmd() {
    export FAKE_UID="$1"
    shift
    sed -e "s#^PATH=.*#PATH=\"$BIN:\$PATH\"#" -e 's/^ORIGINAL=.*/ORIGINAL="cmd.orig"/' \
        -e "s/^PACKAGES=\"\"/PACKAGES=\"$(printf 'org.lineageos.jelly|com.mtg.gms' | tr 'a-z' 'n-za-m')\"/" \
        "$ROOT_DIR/module/apps/cmd" > "$WORK_DIR/$NAME"
    "$SH" "$WORK_DIR/$NAME" "$@"
}
NAME=cmd
expect "cmd: services" "$(printf 'Currently running services:\n  activity\n  profiling_service')" "$(wrapper_cmd 10123 -l)"
expect "cmd: a user's app is listed whatever its name" "$(printf 'package:com.a\npackage:com.ncsoft.lineage')" \
    "$(wrapper_cmd 10123 package list packages)"
expect "cmd: packages with paths" "package:/data/app/a/base.apk=com.a" "$(wrapper_cmd 10123 package list packages -f)"
expect "cmd: features" "feature:android.hardware.wifi" "$(wrapper_cmd 10123 package list features)"
expect "cmd: other services" "original activity get-config" "$(wrapper_cmd 10123 activity get-config)"
expect "cmd: arguments keep their spaces" "original activity a  b" "$(wrapper_cmd 10123 activity 'a  b')"
expect "cmd: secondary user's system uid" 6 "$(wrapper_cmd 1001000 -l | wc -l | tr -d ' ')"
wrapper_cmd 10123 package path org.lineageos.jelly 2> "$WORK_DIR/err"
expect "cmd: status of a hidden package" 1 $?
expect "cmd: errors repeat the caller's argument" "path for org.lineageos.jelly" "$(cat "$WORK_DIR/err")"
wrapper_cmd 10123 profile 2> "$WORK_DIR/err"
expect "cmd: hidden service" "20 cmd: Can't find service: profile" "$? $(cat "$WORK_DIR/err")"
NAME=dumpsys
wrapper_cmd 10123 lineagehardware 2> "$WORK_DIR/err"
expect "dumpsys: hidden service" "0 Can't find service: lineagehardware" "$? $(cat "$WORK_DIR/err")"
for FILE in "$ROOT_DIR/module/apps/cmd" "$ROOT_DIR/module/system/bin/service" "$ROOT_DIR/module/system/bin/pm"; do
    grep -iE "$ROM_NAMES|adbroot" "$FILE" >/dev/null && expect "$FILE names no ROM" clean "$(grep -iE "$ROM_NAMES|adbroot" "$FILE")"
done

echo "common.sh, wrappers: ok"
