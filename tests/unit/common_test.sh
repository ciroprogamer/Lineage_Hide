# Unit test for module/common.sh and the command wrappers.
# Usage: busybox sh common_test.sh ROOT_DIR SCRATCH_DIR
# shellcheck shell=dash disable=SC2329
ROOT_DIR=$1
WORK_DIR=$2
RESOURCE_CACHE="$WORK_DIR/cache"
STATE_DIR="$WORK_DIR/state"
. "$ROOT_DIR/module/common.sh"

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
echo "common.sh, wrappers: ok"
