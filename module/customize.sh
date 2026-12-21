SKIPUNZIP=1
PATH="/system/bin:$PATH"

trap "sleep 0.618" EXIT

# Volume Up confirms.  Volume Down, 30 seconds without an answer and a missing
# getevent all mean "skip", so an unattended installation never hangs.
confirm() {
    timeout 30 getevent -ql 2>/dev/null | {
        while IFS= read -r line; do
            case $line in
                *"KEY_VOLUMEUP"*"DOWN"*)
                    exit 0
                ;;
                *"KEY_VOLUMEDOWN"*"DOWN"*)
                    exit 1
                ;;
            esac
        done
        exit 1
    }
}

reset_time() {
    TZ=UTC touch -t "200901010000.00" "$1"
}

detect_system_language() {
    local LOCALE
    LOCALE=$(getprop persist.sys.locale)
    if [ -z "$LOCALE" ]; then
        local LANGUAGE COUNTRY
        LANGUAGE=$(getprop persist.sys.language)
        COUNTRY=$(getprop persist.sys.country)
        if [ -n "$LANGUAGE" ]; then
            LOCALE="$LANGUAGE${COUNTRY:+[-_]$COUNTRY}"
        fi
    fi
    if [ -z "$LOCALE" ] && command -v settings >/dev/null 2>&1; then
        LOCALE=$(settings get system system_locales 2>/dev/null | tr -d '[:space:]')
        [ "$LOCALE" = "null" ] && LOCALE=
    fi
    [ -n "$LOCALE" ] || LOCALE=$(getprop ro.product.locale)
    [ -n "$LOCALE" ] || LOCALE=$(getprop ro.product.locale.language)
    case "$LOCALE" in
        zh*|ZH*|*[-_]zh*|*[-_]ZH*|*[-_]Zh*)
            SYSTEM_LANG=zh
        ;;
        *)
            SYSTEM_LANG=en
        ;;
    esac
}

print_msg() {
    if [ "$SYSTEM_LANG" = "zh" ]; then
        ui_print "$2"
    else
        ui_print "$1"
    fi
}

abort_msg() {
    if [ "$SYSTEM_LANG" = "zh" ]; then
        abort "$2"
    else
        abort "$1"
    fi
}

detect_system_language

localize_module_prop() {
    local DESCRIPTION
    if [ "$SYSTEM_LANG" = "zh" ]; then
        DESCRIPTION="隐藏三方应用中的自定义 ROM 特征，需配合 SUSFS；OTA后需重新安装模块"
    else
        DESCRIPTION="Hide custom ROM signals in target apps; pairs with SUSFS; reinstall the module after OTA"
    fi
    if grep -q '^description=' "$MODPATH/module.prop"; then
        sed -i "s|^description=.*|description=$DESCRIPTION|" "$MODPATH/module.prop"
    else
        printf 'description=%s\n' "$DESCRIPTION" >> "$MODPATH/module.prop"
    fi
}

HASH_TMP="$TMPDIR/.sha256"
mkdir -p "$HASH_TMP"

verify_entry() {
    local ENTRY="$1"
    local FILE="$2"
    local HASH_FILE="$HASH_TMP/${ENTRY}.sha256"
    unzip -q -o "$ZIPFILE" "${ENTRY}.sha256" -d "$HASH_TMP" >/dev/null 2>&1
    if [ ! -f "$HASH_FILE" ]; then
        abort_msg "! Missing checksum file: ${ENTRY}.sha256" "! 缺少校验文件：${ENTRY}.sha256"
    fi
    local EXPECTED
    local ACTUAL
    EXPECTED=$(cat "$HASH_FILE" 2>/dev/null)
    ACTUAL=$(sha256sum "$FILE" 2>/dev/null | awk '{print $1}')
    if [ -z "$EXPECTED" ] || [ "$EXPECTED" != "$ACTUAL" ]; then
        abort_msg "! Checksum mismatch: $ENTRY" "! 校验失败：$ENTRY"
    fi
}

extract_verified() {
    local ENTRY="$1"
    local DEST="$2"
    unzip -q -o "$ZIPFILE" "$ENTRY" -d "$DEST"
    if [ ! -f "$DEST/$ENTRY" ]; then
        abort_msg "! Missing file in ZIP: $ENTRY" "! ZIP 中缺少文件：$ENTRY"
    fi
    verify_entry "$ENTRY" "$DEST/$ENTRY"
}

verify_tree() {
    local ROOT="$1"
    local FILE_LIST="$TMPDIR/.sha256_files"
    local CHECK_LIST="$TMPDIR/.sha256_check"
    find "$ROOT" -type f ! -name '*.sha256' > "$FILE_LIST"
    if [ ! -s "$FILE_LIST" ]; then
        abort_msg "! Missing files: $ROOT" "! 缺少文件：$ROOT"
    fi
    : > "$CHECK_LIST"
    while IFS= read -r FILE; do
        local HASH_FILE="$FILE.sha256"
        if [ ! -f "$HASH_FILE" ]; then
            abort_msg "! Missing checksum file: $HASH_FILE" "! 缺少校验文件：$HASH_FILE"
        fi
        printf '%s  %s\n' "$(cat "$HASH_FILE")" "$FILE" >> "$CHECK_LIST"
    done < "$FILE_LIST"
    sha256sum -c "$CHECK_LIST" >/dev/null 2>&1 ||
        abort_msg "! Checksum verification failed: $ROOT" "! 校验失败：$ROOT"
    rm -f "$FILE_LIST" "$CHECK_LIST"
}

case $ARCH in
    arm|arm64)
        ARCH_SUFFIX=$ARCH
    ;;
    *)
        abort_msg "! Unsupported architecture." "! 不支持的架构类型。"
    ;;
esac

if [ "$API" -lt 35 ]; then
    abort_msg "! This module does not support Android versions below 15 (API $API)." "! 此模块不支持 Android 15 (API $API) 以下系统版本。"
fi

extract_verified 'common.sh' "$MODPATH"
. "$MODPATH/common.sh"

if [ ! -f "/data/adb/ksu/bin/ksu_susfs" ] && [ ! -e "/sys/module/susfs_guard_lkm" ]; then
    abort_msg "! SUSFS is not integrated." "! 未集成SUSFS。"
fi

extract_verified "bin/jq_${ARCH_SUFFIX}" "$TMPDIR"
mv "$TMPDIR/bin/jq_${ARCH_SUFFIX}" "$TMPDIR/bin/jq"
set_perm "$TMPDIR/bin/jq" 0 0 0700

VFS_BACKEND=$(vfs_backend)
if [ "$VFS_BACKEND" = "nomount" ]; then
    print_msg "* Using NoMount for path redirection." "* 使用 NoMount 进行路径重定向。"
elif ! /data/adb/metamodule/hybrid-mount vfs-doctor 2>&1 | "$TMPDIR/bin/jq" -e '
    .responds == true and
    .probe_error == null and
    .list_error == null
' >/dev/null; then
    link="https://github.com/Hybrid-Mount/meta-hybrid_mount"
    am start -a android.intent.action.VIEW -d "$link" >/dev/null || print_msg "! Failed to open link: $link" "! 跳转失败，链接地址：$link"
    abort_msg "! VFS is unavailable; install Hybrid Mount or NoMount first." "! VFS 不可用，请先安装 Hybrid Mount 或 NoMount。"
fi

extract_verified 'module.prop' "$MODPATH"
localize_module_prop
eval "$(sed -n "s/'//g; s/^\([a-zA-Z_][0-9a-zA-Z_]*\)=\(.*\)$/\1='\2'/p" "$MODPATH/module.prop")"
extract_verified "bin/curl_${ARCH_SUFFIX}" "$TMPDIR"
mv "$TMPDIR/bin/curl_${ARCH_SUFFIX}" "$TMPDIR/bin/curl"
set_perm "$TMPDIR/bin/curl" 0 0 0700
if [ -z "$author" ] || [ -z "$versionCode" ]; then
    print_msg "! module.prop is missing author or versionCode." "! module.prop 缺少 author 或 versionCode。"
    abort_msg "! Invalid module metadata." "! 模块信息无效。"
fi
author=${author##*@}
case "$author" in
    ""|*[!a-zA-Z0-9-]*)
        print_msg "! Invalid GitHub username." "! GitHub 用户名无效。"
        abort_msg "! Invalid module metadata." "! 模块信息无效。"
    ;;
esac
case "$versionCode" in
    ""|*[!0-9]*)
        print_msg "! Invalid local versionCode." "! 本地 versionCode 无效。"
        abort_msg "! Invalid module metadata." "! 模块信息无效。"
    ;;
esac
print_msg "* Checking for module updates." "* 正在检查模块更新。"
response=$("$TMPDIR/bin/curl" -fsSL \
    --connect-timeout 5 \
    --max-time 15 \
    "https://raw.githubusercontent.com/$author/Lineage_Hide/main/update.json" \
    2>/dev/null)
if [ -z "$response" ]; then
    print_msg "W Failed to fetch repository update info." "W 获取仓库版本更新失败。"
else
    remote_versionCode=$(printf '%s' "$response" |
        "$TMPDIR/bin/jq" -er '
            if type == "object" and
               (.versionCode | type == "number") and
               (.versionCode >= 0) and
               (.versionCode == (.versionCode | floor))
            then
                .versionCode
            else
                error("Invalid versionCode")
            end
        ' 2>/dev/null)
    if [ -z "$remote_versionCode" ]; then
        print_msg "W Invalid remote update info; skipping version check." "W 远程更新信息无效，跳过版本检查。"
    else
        if [ "$remote_versionCode" -gt "$versionCode" ]; then
            print_msg "* New version found: $remote_versionCode" "* 发现新版本：$remote_versionCode"
            print_msg "* Current version: $versionCode" "* 当前版本：$versionCode"
            print_msg "* Press Volume Up to open the new release, Volume Down to skip." "* 按音量上下载新版，音量下跳过。"
            if confirm; then
                link="https://github.com/$author/Lineage_Hide/releases"
                am start -a android.intent.action.VIEW -d "$link" >/dev/null ||
                    print_msg "! Failed to open link: $link" "! 跳转失败，链接地址：$link"
                abort_msg "* Please install the new module version." "* 请安装新版本模块。"
            else
                print_msg "W Skipping update." "W 跳过更新。"
            fi
        elif [ "$remote_versionCode" -eq "$versionCode" ]; then
            print_msg "* Already on the latest version." "* 当前为最新版本。"

        else
            print_msg "W Remote version is older; skipping update." "W 远程版本低于当前版本，跳过更新。"
        fi
    fi
fi

KERNEL_CONFIG=$(zcat "/proc/config.gz" 2>/dev/null)
has_kernel_option() {
    echo "$KERNEL_CONFIG" | grep -qx "$1=y"
}

if ! has_kernel_option CONFIG_KSU_SUSFS_LINEAGE_HIDE; then
    print_msg "* Kernel patch add_sus_lineage_hide.sh not detected; the module aliases inherited descriptors itself." "* 未检测到内核补丁 add_sus_lineage_hide.sh；继承的描述符由模块自行处理。"
fi

# Many builds strip KernelSU options from /proc/config.gz, so their absence
# only proves something when the file lists any of them.
if ! echo "$KERNEL_CONFIG" | grep -q "^CONFIG_KSU"; then
    print_msg "W Kernel options are not readable; cannot check for selinux_hide_expand.sh." "W 无法读取内核选项，不能确认 selinux_hide_expand.sh 是否已应用。"
elif ! has_kernel_option CONFIG_KSU_SELINUX_HIDE_EXPAND; then
    print_msg "? Kernel is unpatched; native aosp_selinux feature detection is unavailable." "? 未修补内核，无法通过原生aosp_selinux特征检测。"
    print_msg "? Press Volume Up to open the patch, Volume Down to skip." "? 按音量上前往补丁，音量下跳过。"
    if confirm; then
        link="https://github.com/3515615107/Lineage_Hide/blob/main/scripts/kernel_patch/selinux_hide_expand.sh"
        am start -a android.intent.action.VIEW -d "$link" >/dev/null || print_msg "! Failed to open link: $link" "! 跳转失败，链接地址：$link"
        abort_msg "! Installation aborted." "! 安装终止"
    fi
    print_msg "W Skipped." "W 跳过。"
fi

print_msg "* Unmounting old module mount points." "* 卸载旧模块挂载点。"
vfs_unload "$MODID"
if [ -d "/data/adb/modules/$MODID/apex" ]; then
    (cd "/data/adb/modules/$MODID" && find apex -type f -exec echo /{} \;) | while IFS= read -r line; do
        vfs_rule_del "$line"
    done
fi

print_msg "* Extracting module files." "* 释放模块目录。"
extract_verified 'system/bin/pm' "$MODPATH"
extract_verified 'system/bin/service' "$MODPATH"
extract_verified 'apps/cmd' "$MODPATH"
extract_verified 'zygisk/arm64-v8a.so' "$MODPATH"
extract_verified 'zygisk/armeabi-v7a.so' "$MODPATH"
extract_verified 'boot-completed.sh' "$MODPATH"
extract_verified 'post-mount.sh' "$MODPATH"
extract_verified 'post-fs-data.sh' "$MODPATH"
extract_verified 'uninstall.sh' "$MODPATH"
set_perm_recursive "$MODPATH" 0 0 0755 0644

print_msg "* Installing command wrappers." "* 命令劫持。"
set_perm "$MODPATH/system/bin/pm" 0 2000 0755
set_perm "$MODPATH/system/bin/service" 0 2000 0755

is_elf() {
    [ -f "$1" ] && [ "$(head -c 4 "$1" | od -An -tx1 | tr -d ' \n')" = "7f454c46" ]
}

# install_wrapper COMMAND DIR: DIR holds the wrapper; adds the real binary next
# to it.  /system/bin/COMMAND may still be a wrapper: this module's own when the
# old rules could not be unloaded, or the one 2.x wrote.  Keeping a wrapper as
# the "original" would make it call itself forever, so accept only an ELF.
install_wrapper() {
    local COMMAND="$1" DIR="$2" CANDIDATE BINARY ORIGINAL
    BINARY=
    for CANDIDATE in "/system/bin/$COMMAND" "/data/adb/modules/$MODID/$DIR/$COMMAND"?* \
        "/data/adb/modules/$MODID/system/bin/$COMMAND"?* "/system/bin/${COMMAND}_" "/data/system/${COMMAND}_"; do
        if is_elf "$CANDIDATE"; then
            BINARY=$CANDIDATE
            break
        fi
    done
    if [ -z "$BINARY" ]; then
        rm -f "$MODPATH/$DIR/$COMMAND"
        print_msg "W Original $COMMAND binary not found; skipping its wrapper." "W 未找到原始 $COMMAND 程序，跳过其包装。"
        return
    fi
    # A fixed name could be probed with stat().
    ORIGINAL="$COMMAND$(head -c 4 /dev/urandom | od -An -tx1 | tr -d ' \n')"
    cp "$BINARY" "$MODPATH/$DIR/$ORIGINAL"
    sed -i "s/^ORIGINAL=.*/ORIGINAL=\"$ORIGINAL\"/" "$MODPATH/$DIR/$COMMAND"
    set_perm "$MODPATH/$DIR/$COMMAND" 0 2000 0755
    set_perm "$MODPATH/$DIR/$ORIGINAL" 0 2000 0755
    reset_time "$MODPATH/$DIR/$COMMAND"
    reset_time "$MODPATH/$DIR/$ORIGINAL"
}

if vfs_has_uid_rules; then
    # Only apps get the wrappers (see post-mount.sh), so "cmd" can be covered
    # too.  pm is a script that runs cmd.
    mv "$MODPATH/system/bin/service" "$MODPATH/apps/service"
    rm -r "$MODPATH/system"
    cp "$MODPATH/apps/cmd" "$MODPATH/apps/dumpsys"
    for command in cmd dumpsys service; do install_wrapper "$command" apps; done
else
    rm -r "$MODPATH/apps"
    install_wrapper service system/bin
    reset_time "$MODPATH/system/bin/pm"
    print_msg "W The \"cmd\" command still shows ROM names to apps; hiding them needs NoMount with UID rules." "W 应用仍可通过 cmd 命令看到 ROM 名称；隐藏它需要支持 UID 规则的 NoMount。"
fi

print_msg "* Extracting Python runtime..." "* 释放Python..."
unzip -q -o "$ZIPFILE" "python_${ARCH_SUFFIX}/*" -d "$TMPDIR"
verify_tree "$TMPDIR/python_${ARCH_SUFFIX}"
mv "$TMPDIR/python_${ARCH_SUFFIX}" "$TMPDIR/python"
set_perm_recursive "$TMPDIR/python" 0 0 0755 0755

print_msg "* Patching libstagefright." "* stagefright 脱敏。"
extract_verified "scripts/rename_symbol.py" "$TMPDIR"
set_perm "$TMPDIR/scripts/rename_symbol.py" 0 0 0600
for so in "/apex/com.android.media/lib"*"/libstagefright.so" "/system/lib"*"/libstagefright.so"
do
    [ -f "$so" ] || continue
    mkdir -p "$MODPATH${so%/*}"
    rm -f "$MODPATH$so"
    if ! "$TMPDIR/python/bin/python" "$TMPDIR/scripts/rename_symbol.py" "$so" -o "$MODPATH$so" --skip-unchanged 2>&1; then
        rm -f "$MODPATH$so"
        rmdir "$MODPATH${so%/*}" 2>/dev/null || true
        print_msg "! Failed to patch the target library." "! 定位patch失败。"
        print_msg "? Press Volume Up to view supported code, Volume Down to skip." "? 按音量上前往查看代码支持，音量下跳过。"
        if confirm; then
            link="https://github.com/3515615107/Lineage_Hide/blob/main/scripts/rename_symbol.py"
            am start -a android.intent.action.VIEW -d "$link" >/dev/null || print_msg "! Failed to open link: $link" "! 跳转失败，链接地址：$link"
            abort_msg "! Installation aborted." "! 安装终止。"
        fi
        print_msg "W Skipped." "W 跳过。"
        print_msg "W The library stays unmodified and visible." "W 该库保持原样且可见。"
        continue
    fi
    if [ ! -f "$MODPATH$so" ]; then
        rmdir "$MODPATH${so%/*}" 2>/dev/null || true
        print_msg "* Nothing to scrub: $so" "* 无需处理：$so"
        continue
    fi
done

if [ "$VFS_BACKEND" = "hybrid" ]; then
    print_msg "* Setting VFS mount mode." "* 设置 VFS 挂载方式。"
    extract_verified "bin/yq_${ARCH_SUFFIX}" "$TMPDIR"
    mv "$TMPDIR/bin/yq_${ARCH_SUFFIX}" "$TMPDIR/bin/yq"
    set_perm "$TMPDIR/bin/yq" 0 0 0700
    if ! "$TMPDIR/bin/yq" -p toml -o toml -i \
        ".rules[\"$MODID\"].default_mode = \"vfs\"" \
        "/data/adb/hybrid-mount/config.toml" 2>&1; then
        abort_msg "! Failed to update VFS configuration." "! VFS 配置修改失败。"
    fi
fi

print_msg "* Listing system packages and the ROM's own." "* 正在生成系统应用与 ROM 应用列表。"
write_package_lists "$MODPATH" || abort_msg "! PackageManager does not answer." "! PackageManager 无响应。"
print_msg "* ROM packages hidden from apps: $(grep -c . "$MODPATH/hidden_packages.txt")" "* 对应用隐藏的 ROM 软件包：$(grep -c . "$MODPATH/hidden_packages.txt")"
print_msg "* To let an app see them, add its package name to $STATE_DIR/visible_packages.txt and reboot." "* 如需让某个应用可见，请将其包名写入 $STATE_DIR/visible_packages.txt 并重启。"

print_msg "* Preparing neutral copies of the resource files zygote keeps open." "* 为 zygote 持有的资源文件准备中性副本。"
zygote_held_files | rom_files "$MODPATH/hidden_paths.txt" | refresh_aliases "$MODPATH/fd_aliases"

# backup FILE NEW: keeps the original for uninstall.sh together with the
# checksum of the version that replaces it.  A file that already is our own
# version keeps its older backup.
backup() {
    local BACKUP="$STATE_DIR/backup$1"
    mkdir -p "${BACKUP%/*}"
    if [ ! -f "$BACKUP" ] || [ "$(sha256sum < "$1")" != "$(cat "$BACKUP.patched" 2>/dev/null)" ]; then
        cp "$1" "$BACKUP" || return 1
    fi
    sha256sum < "$2" > "$BACKUP.patched"
}

print_msg "* Fixing build.prop files." "* 修复 build.prop。"
model=$(getprop ro.product.model)
device=$(sed -n 's/^ro.lineage.device=//p' "/system/build.prop")
[ -n "$device" ] || device=$(getprop ro.lineage.device)
[ -n "$device" ] || device=$(getprop ro.product.device)
release=$(getprop ro.build.version.release)
# Read the files rather than the properties, which an installed version of this
# module has already rewritten.  The vendor files are never modified.
fingerprint=$(
    for file in "/system/build.prop" "/vendor/build.prop" "/odm/etc/build.prop"; do
        [ ! -f "$file" ] || sed -n 's/^ro\..*build\.fingerprint=//p' "$file"
    done | choose_fingerprint "$(generate_fingerprint "$(getprop ro.product.brand)" \
        "$(getprop ro.product.name)" "$device" "$release" "$(getprop ro.build.id)" \
        "$(getprop ro.build.version.incremental)")"
)
print_msg "* Fingerprint: $fingerprint" "* 指纹：$fingerprint"
read_only=
for prop in "/system/build.prop" "/product/etc/build.prop" "/system_ext/etc/build.prop" "/system/system_dlkm/etc/build.prop"; do
    [ -f "$prop" ] || continue
    normalize_build_prop "$model" "$device" "$fingerprint" < "$prop" > "$TMPDIR/build.prop"
    # Nothing to change, or the filter failed: leave the partition alone.
    if [ ! -s "$TMPDIR/build.prop" ] || cmp -s "$TMPDIR/build.prop" "$prop"; then
        continue
    fi
    mp=$(df "$prop" | awk 'NR==2 {print $6}')
    if ! /system/bin/mount -o remount,rw "$mp" 2>/dev/null; then
        read_only="$read_only $prop"
        continue
    fi
    if backup "$prop" "$TMPDIR/build.prop" && replace_file "$TMPDIR/build.prop" "$prop"; then
        reset_time "$prop"
    else
        read_only="$read_only $prop"
    fi
    /system/bin/mount -o remount,ro "$mp"
done
if [ -n "$read_only" ]; then
    # Expected on images built with EROFS or deduplicated ext4.  The files are
    # readable by root only; what apps see is covered at boot and in process.
    print_msg "* Not writable, left unchanged:$read_only" "* 不可写，保持不变：$read_only"
    print_msg "* The properties are corrected at boot instead.  To patch the images: docs/prop_fixed.md" "* 改为在开机时修正属性。如需修补镜像，参见 docs/prop_fixed.md"
fi

TEE_DEX="/data/adb/modules/tricky_store/classes.dex"
if [ -f "$TEE_DEX" ]; then
    print_msg "* TEE OSVersion fix." "* TEE OSVersion 修复。"
    extract_verified "scripts/patch_osversion.py" "$TMPDIR"
    set_perm "$TMPDIR/scripts/patch_osversion.py" 0 0 0600
    rm -f "$TMPDIR/classes.dex"
    if ! "$TMPDIR/python/bin/python" "$TMPDIR/scripts/patch_osversion.py" "$TEE_DEX" "--value" "$release"0000 "--output" "$TMPDIR/classes.dex" 2>&1; then
        print_msg "W Not a supported version; left unchanged." "W 不支持的版本，保持不变。"
    elif [ -f "$TMPDIR/classes.dex" ]; then
        backup "$TEE_DEX" "$TMPDIR/classes.dex" && replace_file "$TMPDIR/classes.dex" "$TEE_DEX" &&
            print_msg "* PASS." "* 通过。"
    fi
fi

if pm list packages -e org.lineageos.jelly | grep -qx "package:org.lineageos.jelly" &&
    pm disable "org.lineageos.jelly" >/dev/null; then
    mkdir -p "$STATE_DIR"
    touch "$STATE_DIR/jelly_disabled" # tells uninstall.sh to enable it again
    print_msg "* Disabled the Lineage browser." "* 已禁用lineage浏览器。"
fi
