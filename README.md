# Lineage Hide

[English](README.md) | [简体中文](README.zh-CN.md) | [Wiki](https://github.com/3515615107/Lineage_Hide/wiki)

Lineage Hide is a Zygisk module that removes LineageOS and other custom-ROM
fingerprints from applications.  Every third-party app is covered.

**Search keywords / 搜索关键词**：Lineage Hide、LineageOS hide module、Zygisk module、
BakaSU、KernelSU、SUSFS、Zygisk Next、custom ROM hiding、Android 16 / 17.

> **中文简介**：Lineage Hide 是一个用于隐藏 LineageOS / 自定义 ROM 指纹的
> Zygisk 模块，对全部三方应用生效。完整中文文档见
> [README.zh-CN.md](README.zh-CN.md)。

> **BakaSU requirement**: Lineage Hide must be used together with **BakaSU**.
> When integrating the kernel, choose BakaSU's **`main`** branch for maximum
> compatibility support.

## Contents

- [Installation](#installation)
- [Compatibility](#compatibility)
- [Demo](#demo)
- [Pairing with SUSFS (important)](#pairing-with-susfs-important)
- [Important Zygisk Next settings (otherwise some apps crash)](#important-zygisk-next-settings-otherwise-some-apps-crash)
- [Hidden channels](#hidden-channels)
- [Injection scope](#injection-scope)
- [Installation and boot integration](#installation-and-boot-integration)
- [Kernel-side path hiding](#kernel-side-path-hiding)
- [KernelSU selinux_hide hardening](#kernelsu-selinux_hide-hardening)
- [Build](#build)
- [Verification](#verification)
- [Design notes](#design-notes)
- [Directory structure](#directory-structure)
- [License](#license)

## Installation

1. Use **BakaSU** with **SUSFS** enabled and a metamodule that redirects paths
   inside the kernel: Hybrid Mount (`meta-hybrid_mount`) or NoMount; the
   installer verifies both before continuing; installer output is shown in a single
   language selected from system properties, and a localized Chinese or English
   `module.prop` description ending with an OTA reinstall reminder is written;
2. Flash `Lineage_Hide.zip` in the BakaSU module manager and reboot.  The module
   requires **Android 15 (API 35) or newer**; the installer also checks the
   kernel options `CONFIG_KSU_SUSFS_LINEAGE_HIDE=y` (informational) and
   `CONFIG_KSU_SELINUX_HIDE_EXPAND=y`, and offers a volume-key shortcut to the
   patcher page when the latter is missing.  Prompts are skipped after 30
   seconds;
3. A Zygisk implementation is required (Zygisk Next on BakaSU/KernelSU); apply
   the three settings in "Important Zygisk Next settings" below;
4. Full hiding also needs the two kernel patches under `scripts/kernel_patch/`,
   described below; integrate the kernel from BakaSU's **`main`** branch for
   maximum compatibility support;
5. Updates are checked during installation and require a reboot; see
   [changelog.md](changelog.md) for changes.

## Compatibility

- **Requires BakaSU + SUSFS + Hybrid Mount (VFS) or NoMount**:
  - the installer aborts when neither `/data/adb/ksu/bin/ksu_susfs` nor the
    SUSFS LKM marker exists;
  - Hybrid Mount must pass `hybrid-mount vfs-doctor`; the installer
    configures the module's rule in `/data/adb/hybrid-mount/config.toml` with
    `default_mode = "vfs"`.  NoMount needs no configuration;
  - when integrating the kernel, choose BakaSU's **`main`** branch for maximum
    compatibility support;
- Supports both **`arm64-v8a`** (64-bit ARM) and **`armeabi-v7a`** (32-bit ARM).
  The installer selects the matching helper set by `$ARCH`: `bin/{curl,jq,yq}_arm`
  and the portable Python 3.14 runtime in `python_arm/` for `arm`, or
  `bin/{curl,jq,yq}_arm64` and `python_arm64/` for `arm64`; their sources and
  checksums are recorded in [module/binary_source.md](module/binary_source.md);
- Requires **Android 15 (API 35) or newer**; theoretically supports LineageOS
  23.2 and newer; tested on OnePlus 8T with LineageOS 24 (Android 17);
- **The installer edits system files and configures VFS**:
  - it installs the `pm`/`service` wrappers under the module's `system/bin`
    and copies the original `service` binary next to it under a random name;
  - it rewrites `/system/build.prop` (plus `/product/etc`, `/system_ext/etc`
    and `/system/system_dlkm/etc`) during installation: `userdebug` becomes
    `user`, `ro.product.*.model` values are normalized (except the stock value
    `mainline`), `*.build.fingerprint` is set to the vendor's fingerprint
    shipped with the ROM, and `ro.product.product.device` is set from
    `ro.lineage.device`.  Only when the ROM ships no stock fingerprint is one
    generated as
    `<brand>/<name>/<device>:<release>/<id>/<incremental>:user/release-keys`.
    The originals are kept in `/data/adb/lineage_hide/backup`;
  - it generates symbol-patched copies of `/system/lib64/libstagefright.so`,
    `/system/lib/libstagefright.so` and the matching
    `/apex/com.android.media/lib64/libstagefright.so` /
    `/apex/com.android.media/lib/libstagefright.so` copies with the bundled
    Python runtime and `scripts/rename_symbol.py`; `post-mount.sh` registers
    the APEX copies as VFS rules.  The library is never hidden, even if
    patching fails;
  - if `/data/adb/modules/tricky_store/classes.dex` exists, the installer
    patches TEESimulator-RS's Tag 705 `osVersion` fallback to
    `<Android release>0000` with `scripts/patch_osversion.py` and keeps a
    backup;
  - it disables `org.lineageos.jelly` and exports the installed system package
    list to `system_packages.txt` in the module directory;
  - removing the module restores the changed files, unless an update replaced
    them in the meantime, and enables the browser again;
- A device-specific property/build.prop example is in
  [docs/prop_fixed.md](docs/prop_fixed.md);
- If the module mount or `/system/bin/service` / `/system/bin/pm` path is still
  exposed after installing the module, install the MetaModule:
  <https://kernelsu.org/guide/metamodule.html>;
- On OnePlus EU models, install the official App Market or some apps' feature
  checks will be triggered:
  <https://www.oppomobile.com/m/store.html>;
- **If some applications fail to open**, switch to this Zygisk Next build:
  <https://t.me/c/2022002916/124739> — the newer Zygisk injection
  implementation has a spin issue when injecting 360-hardened apps; also apply
  "Important Zygisk Next settings" below.

## Demo

Demo video of the hiding effect of this project: <https://b23.tv/437BHCi>

<p align="center"><sub>Click any screenshot below to open the full-size image.</sub></p>

<table align="center">
  <tr>
    <td align="center">
      <a href="images/detector-native.png"><img src="images/detector-native.png" width="220" alt="Native Detector — environment normal"></a>
      <br><sub>Native Detector</sub>
    </td>
    <td align="center">
      <a href="images/detector-duck.png"><img src="images/detector-duck.png" width="220" alt="Duck Detector — no urgent findings"></a>
      <br><sub>Duck Detector</sub>
    </td>
    <td align="center">
      <a href="images/detector-chunqiu.png"><img src="images/detector-chunqiu.png" width="220" alt="Chunqiu Native Check — TEE probe result"></a>
      <br><sub>Chunqiu Native Check</sub>
    </td>
  </tr>
  <tr>
    <td align="center">
      <a href="images/detector-maple.png"><img src="images/detector-maple.png" width="220" alt="Maple Detector — 278 checks, 2 danger and 2 suspicious"></a>
      <br><sub>Maple Detector</sub>
    </td>
    <td align="center">
      <a href="images/trebuchet-1.png"><img src="images/trebuchet-1.png" width="220" alt="Trebuchet split-screen — test 1"></a>
      <br><sub>Trebuchet split-screen 1</sub>
    </td>
    <td align="center">
      <a href="images/trebuchet-2.png"><img src="images/trebuchet-2.png" width="220" alt="Trebuchet split-screen — test 2"></a>
      <br><sub>Trebuchet split-screen 2</sub>
    </td>
  </tr>
  <tr>
    <td align="center">
      <a href="images/detector-nativetest-plusplus.png"><img src="images/detector-nativetest-plusplus.png" width="220" alt="Native Test ++ — no detections"></a>
      <br><sub>Native Test ++</sub>
    </td>
  </tr>
</table>

The screenshots above are the detector and split-screen results collected on the
test OnePlus 8T. Some detectors still report TEE or root-related findings; those
results are kept here as test evidence, not as a claim that every detector
passes.

## Pairing with SUSFS (important)

The module only changes what a target *process* can observe.  What the kernel
reports — path visibility, already-open file descriptors, system properties —
is covered by SUSFS on a BakaSU/KernelSU kernel, and Lineage Hide ships the glue
for it:

- `boot-completed.sh` runs on every boot and uses the system-provided
  `ksu_susfs` command to register ROM-named files with `add_sus_path_loop`,
  their mappings with `add_sus_map`, and to delete or scrub lineage system
  properties with `resetprop`.  When SUSFS is provided as an LKM
  (`/sys/module/susfs_guard_lkm`), `add_sus_path*` and `add_sus_map` are
  redirected to `/proc/susfs_path` and `/proc/susfs_map`;
- it also hides the module's own `zygisk/arm64-v8a.so`,
  `zygisk/armeabi-v7a.so` and the Zygisk library from application
  `/proc/self/maps`;
- `/proc/<pid>/fd/*` readlink targets inherited from zygote are replaced by the
  Zygisk part, see "Inherited descriptors" below.  The kernel patch from
  `scripts/kernel_patch/add_sus_lineage_hide.sh` additionally covers `maps` and
  processes the module does not run in; SUSFS alone does not rewrite them.

## Important Zygisk Next settings (otherwise some apps crash)

<p align="center">
  <img src="images/zygisk-next-settings.png" width="320" alt="Zygisk Next settings: Denylist Policy set to Unmount Only, Use anonymous memory off, Use Zygisk Next linker on">
</p>

Configure Zygisk Next as shown above, or some apps — 360-hardened apps in
particular — crash on launch:

- **Denylist Policy**: `Unmount Only`, not `Enforce DenyList`;
- **Use anonymous memory**: off;
- **Use Zygisk Next linker**: on.

The module requests `FORCE_DENYLIST_UNMOUNT` to unmount mount points inside app
processes, so these three settings need to stay consistent with it. See the
compatibility note above for the recommended Zygisk Next build.

## Hidden channels

| Channel | Mechanism |
| --- | --- |
| ServiceManager services | `BinderProxy.transactNative` JNI hook; enumeration and debug replies are replaced by a filtered copy, direct app lookups are rewritten in a private request copy. Keywords: `lineage`, `crdroid`, `aospa`, `pixelexperience`, `omnirom`, `protonaosp`, plus the exact name `profile` |
| Resource package | AssetManager name/ID lookups treat `lineageos.platform` (resource package id `0x3f`) as absent |
| System features | `hasSystemFeature` requests are rewritten and every `org.lineageos.*` entry is removed from the feature list |
| Installed packages | the ROM's packages are missing from the replies of PackageManager, LauncherApps, AppWidget, input method, spell checker, accessibility, device idle, backup and WebView services. Requests that name one are rewritten, so the server answers as for an unknown package. Overlay paths and ROM permissions are removed from the packages that stay visible |
| Signing certificate | certificates with a ROM as their subject are replaced by a well-formed one of the device manufacturer with another key and digest |
| Framework resources and classes | strings and asset paths that name the ROM's apps, `android.adbroot.*`, and the ROM's jar in `SYSTEMSERVERCLASSPATH` |
| Files | SUSFS hides them from ordinary apps; files that stock builds have, too, are redirected to a neutral copy of the same size |
| Commands | `cmd`, `dumpsys`, `pm` and `service` leave out ROM names |
| Property index | `/dev/__properties__/property_info` no longer lists `ro.lineage.*` and `custom_version_prop` |
| Permissions and settings provider | `getPermissionInfo` for ROM permissions, and `resolveContentProvider`/`getContentProvider` for `lineagesettings`, behave as on a device without them |
| Inherited descriptors | ROM-named APKs that zygote keeps open are replaced by neutrally named copies |
| `android.os.Build` | fields that zygote cached before the properties were corrected are updated |
| Protected broadcasts | the ten lineage protected actions are replaced in a private copy of outbound `IActivityManager` requests |
| Reflection constant | `AssetManager.LINEAGE_APK_PATH` is removed from `getDeclaredField`, `getField` and the `getDeclaredFields` family (AssetManager only) |

All in-process channels are always on, process-local and never write into Binder
reply buffers.  Replaced request names keep their length.

The packages are determined at boot and stored in `hidden_packages.txt` in the
module directory.  Only system packages can be on that list, so an app that a
user installed is never hidden because of its name.

### What remains visible

- A detector's own native code can talk to the Binder driver directly and read
  the unfiltered package list.  An additional filter in `system_server`, such as
  HMA-OSS, covers that.
- The APKs of AOSP components are signed by the ROM.  They must stay readable, so
  an app that parses `framework-res.apk` or `framework.jar` itself still finds
  the certificate or ROM-only strings.
- SELinux types such as `adbroot` can be queried from an App Zygote.  Only the
  [kernel patch](#kernelsu-selinux_hide-hardening) can deny them.
- AOSP apps that a stock Pixel does not have, and the absence of Google's own.

## Injection scope

There is no configuration.  The module injects a process when:

1. its uid is an application uid (`>= 10000`), and
2. its package is neither a system package nor the current launcher.

`boot-completed.sh` refreshes the list of system packages on every boot
(`/data/adb/modules/lineage_hide/system_packages.txt`, generated from
`pm list packages -s`), so only third-party applications are touched.  The
package is taken from the app's data directory; a process name is chosen by the
app and proves nothing.  If the list is missing, a small hardcoded fallback
protects SystemUI, Settings, the permission controller, core providers, core
services and `org.lineageos.*` apps.  `FORCE_DENYLIST_UNMOUNT` is always
requested.

To let an app see the ROM, for example an alternative launcher or a backup
tool, add its package name to `/data/adb/lineage_hide/visible_packages.txt`, one
per line, and reboot.  The file survives module updates.

SUSFS exempts the same packages from path hiding, except Google Play services,
the Google services framework and the Play Store: they check the integrity of
the device and must not see what this or another module hides.

## Installation and boot integration

Installation (`customize.sh`) performs the persistent work: it verifies
SUSFS, the VFS backend and the kernel config options, checks for module updates,
unloads old mount rules, extracts the wrappers/scripts/Zygisk libraries/Python
runtime, copies the original `service` binary, patches `libstagefright.so`, sets
the module's Hybrid Mount rule to `vfs`, creates the descriptor aliases,
rewrites the four `build.prop` files, optionally patches Tricky Store's
`classes.dex`, disables `org.lineageos.jelly` and exports
`system_packages.txt`.  `post-fs-data.sh` checks the aliases before zygote
starts, and `boot-completed.sh` handles the runtime state:

1. with NoMount, `post-mount.sh` replaces `cmd`, `dumpsys` and `service` for
   the UIDs of ordinary apps only (`pm` is a script that runs `cmd`).  Lines
   that name a custom ROM are dropped, and a hidden package or service gives
   the error of one that does not exist.  Hybrid Mount has no UID rules; there
   `pm` and `service` are replaced globally and `cmd` is not covered;
2. for application processes ROM services are dropped from `service list`, and
   `check`/`call` treat them as missing.  Everything else
   reaches the original binary unchanged.  On a OnePlus 8T
   (`ro.product.model=KB2000`) `service list` returns a fixed 392-entry list;
3. waits for CE storage (`sys.user.0.ce_available`) and spoofs
   bootloader/verified-boot state: `ro.boot.flash.locked=1`,
   `ro.boot.verifiedbootstate=green`, `ro.boot.vbmeta.device_state=locked`;
   `ro.boot.vbmeta.{avb_version,hash_alg,size}` are filled in only when missing.
   `ro.debuggable`, `ro.force.debuggable`, `ro.secure`, `ro.adb.secure`,
   `ro.build.type`, `ro.build.tags`, a recovery `ro.bootmode` and
   `ro.config.ringtone` are corrected if they exist, and `init.svc.adb_root` is
   deleted.  `ro.rom.version`, `ro.build.version.ota` and
   `ro.build.ota.versionname` are added on OnePlus, OPPO and realme only;
4. replaces `userdebug`, `test-keys` and `dev-keys` in the remaining values, sets
   `ro.product.*.model`, every `*.build.fingerprint`,
   `ro.product.product.device` and `ro.vendor.build.security_patch`, makes the
   build id and incremental agree with the fingerprint, and deletes properties
   whose name contains `lineage`/`Lineage` or scrubs the value.  A property that
   already has the right value is not written.  Afterwards the areas are rebuilt,
   because a deletion leaves a gap, and the names are replaced in the property
   index;
5. sets the SUSFS UID filter to the packages described above and hides, for
   everyone else, the directories of the ROM's packages, everything below the
   system partitions and `/data/resource-cache` that is named after the ROM, and
   configuration files that only a ROM has.  Files that a stock build has, too,
   are redirected (`add_open_redirect`) to a copy in `/data/resource-cache` with
   neutral names.  Also hidden are `addon.d`, the LineageOS update directory,
   `sqlite3`, `/data/ssh`, the module's native libraries and the Zygisk
   libraries; the LKM fallback writes to `/proc/susfs_path` and
   `/proc/susfs_map`.  Without a UID filter the package directories stay
   visible, because the ROM's own apps would break.  Files that zygote holds
   open are hidden only when a running process proves that the aliases are in
   use.  `libstagefright.so` is never hidden: system libraries link against it,
   and hiding it breaks streaming media and keeps `app_process`, and with it
   Termux:X11, from starting;
6. `post-mount.sh` registers every patched file under the module's `apex/`
   tree with Hybrid Mount (`vfs rule add`) or NoMount (`nm rule add`).

`uninstall.sh` reverts the persistent changes when the module is removed.

### Inherited descriptors

Zygote keeps overlay APKs such as `/vendor/overlay/LineageSdkOverlay*.apk` and
`/system/framework/org.lineageos.platform-res.apk` open, and every app inherits
them.  Hiding only their paths has two problems: `readlink` on `/proc/self/fd`
still prints the name, and an App Zygote aborts because it has to reopen every
inherited file by path.

The installer therefore copies these files to `/data/resource-cache` under a
neutral name, and `fd_aliases` in the module directory maps the originals to the
copies.  While a process specializes, the module opens the copy and places it on
the same descriptor number with `dup3()`.  Content, offset and ownership of the
number stay the same.

When SUSFS is provided as a kernel module (LKM), path/map registration uses
`/proc/susfs_path` and `/proc/susfs_map`.

> **Note:** The direct `build.prop` rewrite happens during installation and
> requires the system partitions to be unlocked (writable) at that time.  If a
> partition cannot be remounted read-write, the runtime property spoofing in
> `boot-completed.sh` still covers the values applications read.

The command wrappers only filter output for application processes
(uid >= 10000, also in other user profiles); root/shell still sees the original output.  The boot steps are
written to be repeatable; the installer is also safe to run again.  Unlike the
in-process hooks, the property rewrites and SUSFS registrations are global.

## Kernel-side path hiding

`scripts/kernel_patch/add_sus_lineage_hide.sh` applies the procfs complement to
a kernel source tree: with `CONFIG_KSU_SUSFS` it follows SUSFS visibility — only
processes flagged umounted by KernelSU (non-root-granted apps with "Umount
modules" enabled, plus isolated processes) are rewritten, excluding root-granted
apps such as Termux and apps selected in `set_sus_path_uid_filter`; without
SUSFS it falls back to application UIDs (>= 10000).  The path strings printed by
`/proc/<pid>/fd/*`, `/proc/<pid>/map_files/*`, `/proc/<pid>/maps`, `smaps` and
`numa_maps` are rewritten so they never contain the LineageOS identifiers.  The
patcher is semantic (it locates functions, not line numbers) and idempotent, so
trees with vendor or SUSFS modifications work as well.  It adds the
`CONFIG_KSU_SUSFS_LINEAGE_HIDE` switch in KernelSU's Kconfig (default y):

```bash
scripts/kernel_patch/add_sus_lineage_hide.sh /path/to/kernel          # apply
scripts/kernel_patch/add_sus_lineage_hide.sh --check /path/to/kernel  # status only
scripts/kernel_patch/add_sus_lineage_hide.sh --revert /path/to/kernel # remove
```

It writes `include/linux/lineage_hide.h`, edits `do_proc_readlink()` in
`fs/proc/base.c` and `seq_file_path()` in `fs/seq_file.c`, and backs up edited
files as `*.lineage_hide.bak`.  `lineage`/`Lineage` become
`unknown`/`Unknown`.  It also neutralizes the `-dirty` suffix in
`scripts/setlocalversion`, so a locally modified tree does not advertise that
state through `uname -r`.  Rebuild and flash the kernel afterwards; only the
displayed string changes, file access and resource loading are untouched.

## KernelSU selinux_hide hardening

`scripts/kernel_patch/selinux_hide_expand.sh` hardens KernelSU's `selinux_hide`
feature, the code that answers application selinuxfs queries from the policy
copy captured at boot instead of the running (KernelSU-modified) policy.  With
the feature enabled (`CONFIG_KSU_SELINUX_HIDE_EXPAND`), the patcher adds guards
to `kernel/feature/selinux_hide/selinux_hide_auto.c` so the fallbacks return
`-EINVAL` for blocked privileged contexts when the caller is an application
(uid >= 10000), instead of validating them:

- `my_write_context()` (`/sys/fs/selinux/context`) rejects blocked contexts;
- `my_write_access()` (`/sys/fs/selinux/access`) rejects `u:r:shell:s0` +
  `u:r:su:s0`, `u:r:fsck_untrusted:s0` and blocked contexts;
- `ksu_handle_selinux_setprocattr()` (`/proc/self/attr/current`) rejects
  blocked contexts;
- `ksu_handle_selinux_inode_setxattr()` rejects blocked contexts before
  context conversion, covering the App Zygote `NETLINK_SELINUX` socket
  `security.selinux` setxattr probe.

Blocked contexts cover `ksu`/`ksu_file`, `magisk`/`magisk_file`,
`lsposed_file`, `droidspacesd`, `msd_app`/`msd_daemon`,
`xposed_data`/`xposed_file`, `adbroot`, `zygisk_file`, `yukizygisk_file` and
`kp`, and every type whose name contains `lineage`, `livedisplay` or `adbroot`,
as well as `custom_version_prop`.  These probes are used by environment detectors to confirm
privileged domains (`su`, `adbroot`, root-hiding frameworks) behind the
sanitized policy; refusing them keeps the answer negative no matter which
policy the kernel really runs.  Root and shell processes are not affected.

The patcher applies a pinned contextual patch, also keeps the KSU commit SHA
free of the `-dirty` suffix, and is idempotent: applying it twice reports
“already applied”, and `--check`/`--revert` are available for automation:

```bash
scripts/kernel_patch/selinux_hide_expand.sh /path/to/kernel          # apply
scripts/kernel_patch/selinux_hide_expand.sh --check /path/to/kernel  # status only
scripts/kernel_patch/selinux_hide_expand.sh --revert /path/to/kernel # remove
```

`<tree>` is the kernel source root (KernelSU cloned at `KernelSU/` and
symlinked as `drivers/kernelsu`) or the KernelSU repo root itself.  Edited files
are backed up as `*.selinux_hide.bak`; rebuild and flash the kernel afterwards.

## Build

Install Gradle 8.11.1, JDK 17 and the Android SDK/NDK.  The repository's
`gradlew` delegates to Gradle on `PATH`.

```bash
./gradlew :module:assembleRelease
bash scripts/package.sh
```

`assembleRelease` builds the Zygisk library for `arm64-v8a` and `armeabi-v7a`
from `module/zygisk/main/cpp` (manifest at
`module/zygisk/main/AndroidManifest.xml`).  `package.sh` packs the whole
`module/` tree — following the `module/docs`, `module/scripts` and documentation
symlinks — into the ZIP with the built `zygisk/arm64-v8a.so` and
`zygisk/armeabi-v7a.so`, excluding `build.gradle.kts`, generated build
directories (`build/`, `.cxx/`, `.gradle/`) and the development-only scripts
`scripts/package.sh` and `scripts/verify_stealth.sh`.  Every packaged file has
a sibling `<file>.sha256` containing its SHA-256 hex digest (no trailing
newline); `customize.sh` extracts the matching checksum from the ZIP and
verifies every file with `sha256sum` before use, aborting on missing checksums
or mismatches.  The bundled binary sources and checksums are listed in
[module/binary_source.md](module/binary_source.md).

`v*` tags are built by GitHub Actions, which publishes `Lineage_Hide.zip` and
updates the root `update.json` on `main`, so Magisk/KernelSU managers offer
module updates from the repository's releases.

## Verification

Quick checks; the detailed checklist is in
[README.zh-CN.md](README.zh-CN.md).

- In a third-party app: `getSystemAvailableFeatures()` shows no
  `org.lineageos.*` names (including `org.lineageos.accessories`), the
  `lineageos.platform` resource id `0x3f` is absent, and
  `AssetManager.class.getDeclaredField("LINEAGE_APK_PATH")` throws
  `NoSuchFieldException`.
- In a system app (Settings, SystemUI, `org.lineageos.*`) all of the above must
  still be visible, since those processes are never injected.
- `pm list packages`, `cmd package list packages`, `cmd -l` and `dumpsys -l` in
  a third-party app show no `lineage` entries, while root/shell still sees the
  original output;
- `getPackageInfo("android", GET_SIGNING_CERTIFICATES)` in a third-party app
  returns a certificate that does not name LineageOS;
- the ROM's own apps (Aperture, Etar, Updater) start normally and keep their
  icons in the launcher;
- `service list` contains no ROM-named services (on KB2000 it returns the
  static 392-entry list), and root/shell still sees the original output.
  `getprop ro.boot.flash.locked` is `1`, `ro.boot.verifiedbootstate` is
  `green`, `ro.boot.vbmeta.device_state` is `locked`, `ro.build.type` is
  `user`, `ro.debuggable` is `0` and `ro.config.ringtone` is `unknown`.
  `getprop ro.build.fingerprint` must still contain `:user/` (not the bare
  value `user`), and `ro.build.flavor` must not be truncated to `user`;
- the patched `libstagefright.so` copies under `/system/lib64` and
  `/system/lib` (and the matching `/apex/com.android.media/lib64` or
  `/apex/com.android.media/lib` copies when present) no longer export
  `_ZN7android15ANetworkSession10threadLoopEv`, while media playback and the
  rest of the library keep working;
- `ls -l /proc/self/fd` in a third-party app shows no ROM names, and apps that
  use an App Zygote start normally;
- If Tricky Store is installed, its `classes.dex` no longer contains the
  `160000` fallback (unless that is the correct value for the release) and the
  Tag 705 `osVersion` reports `<release>0000`;
- Douyin launches normally and passes its environment checks.
- Hook logs are written to `/data/adb/modules/lineage_hide/lineage_hide.log`
  by the root Zygisk companion process; nothing is sent to logcat. The
  companion socket is closed before `preAppSpecialize` returns, so Zygisk Next
  does not report an FD-leak issue; logs emitted after specialization are not
  persisted. Root-only log example:
  `su -c 'tail -f /data/adb/modules/lineage_hide/lineage_hide.log'`.
  `boot-completed.sh` output appears in the kernel/manager log.

## Design notes

- **Never write into a Binder reply Parcel.** A reply may be a data-reference
  into the binder buffer; rewriting it in place caused `Parcel::writeInt32`
  SIGSEGV in several apps, and in 3.2 still did for `listServices`.  A reply
  is marshalled, filtered and written to a parcel of our own; broadcasts and
  lookups are rewritten in private request copies.  Package replies are read
  with the framework's own classes and written back only after
  `setDataSize(0)`, which releases the binder buffer.
- **Never close fds owned by the resource system.** The overlay/platform-res
  fds inherited from zygote belong to `ZipArchive`; an external `close()`
  triggers fdsan and SIGABRT.  `dup3()` onto the same number keeps the owner.
- **A module update requires a reboot.** Zygote keeps the module `.so` mapped;
  hot-replacing a mapped file mixes old and new pages and crashes zygote.
- **Native boundary.** The in-process hooks only cover Java/framework paths;
  native libc scans, native-only Binder calls and `PendingIntent`-relayed
  broadcasts are out of scope and need SUSFS plus the kernel patch.
- **Keep the hiding surface small.** Every hook is another observable; the
  native-ineffective list0/readlink hooks were removed and only working
  channels remain.
- **Patch `libstagefright.so`, don't hide it.** The installer extracts the
  bundled Python 3.14 runtime and `scripts/rename_symbol.py` and renames the
  detector symbol in place (same string length, ELF layout preserved, GNU/SysV
  hash tables and bloom filter updated, replacement name seeded from
  `/dev/urandom` per installation, mode/xattrs/timestamps preserved, and
  unchanged libraries are not overlaid).  Patched system and APEX copies stay
  visible; `post-mount.sh` wires the APEX copies with VFS rules.
- **Do not change build properties before `boot-completed`.** LineageOS derives
  its package cache key from the partition fingerprints and
  `ro.build.version.incremental`; changing them before `system_server` starts
  looks like an OTA on every boot.
- **A mount-free VFS backend is mandatory.** `common.sh` wraps Hybrid Mount and
  NoMount.  The installer unloads the previous rules before extracting and, for
  Hybrid Mount, writes `default_mode = "vfs"` with the bundled `yq`.
- **Never keep the companion socket past `preAppSpecialize`.** Zygisk Next
  1.3.4+ treats a `connectCompanion()` fd still open when the callback returns
  as a module FD leak, shows `module(s) with issue` in its `module.prop` status
  and forcibly closes the fd. The module therefore calls `log_detach()` before
  returning from `preAppSpecialize`; only hook-installation logs from that
  callback are persisted.
- **The OnePlus 8T service list is a fixed snapshot.** When a ROM update
  changes the service set, the wrapper must be regenerated to match.
- **The original `service` binary stays reachable.** The wrapper runs as the
  application uid, so it must execute the original with that uid; the copy cannot
  be hidden from the same uid.  Its name is random per installation, but an app
  can read it from the wrapper.  Treat it as residual, not as a secret.
- **Replace `cmd` for apps only.** Too much of the system depends on `cmd` to
  replace it globally, but its output bypasses the Zygisk hooks because it runs
  in a process of its own.  NoMount rules limited to UIDs solve both.
- **Set the SUSFS filter before hiding package directories.** SUSFS hides a path
  from every application UID, the ROM's own apps and the launcher included.
- **Never hide a file that zygote holds open without an alias.** That is every
  static overlay of the framework, not only those with `lineage` in their name.
  One missing file stops every App Zygote, for example that of Firefox.
- **Bundled helpers stay offline.** `curl`, `jq`, `yq` and Python are shipped in
  the module ZIP for both ARM variants (`_arm` / `_arm64`), and the installer
  picks the pair matching `$ARCH`, so installation and patching work without
  device-side tools; their provenance and checksums live in
  `module/binary_source.md`.
- **Without the kernel patches**, native scanners can still observe ROM files,
  mappings and properties from application processes.

## Directory structure

```
module/                      Magisk/KernelSU module source
  module.prop                module identity (id=lineage_hide)
  build.gradle.kts           Gradle build; points to zygisk/main/cpp
  customize.sh               installer (checks, VFS setup, wrappers, build.prop, stagefright, Tricky Store)
  common.sh                  functions shared by the scripts (VFS backend, fingerprint, aliases, ROM files)
  post-fs-data.sh            checks the descriptor aliases before zygote starts
  post-mount.sh              post-mount hook: command wrappers per UID, APEX libstagefright copies
  uninstall.sh               restores build.prop, Tricky Store and the browser
  boot-completed.sh          boot-completed stage: property spoofing + ksu_susfs path/map registration
  apps/cmd                   wrapper for cmd and dumpsys, seen by ordinary apps only (NoMount)
  system/bin/pm              pm wrapper (Hybrid Mount)
  system/bin/service         service wrapper (OnePlus 8T static list + output scrubbing)
  bin/{curl,jq,yq}_{arm,arm64}  bundled ARM/ARM64 helper binaries for the installer
  python_arm/                bundled portable Python 3.14 runtime (32-bit ARM)
  python_arm64/              bundled portable Python 3.14 runtime (64-bit ARM)
  zygisk/main/
    AndroidManifest.xml      manifest used by the Gradle module
    cpp/                     Zygisk native code
      entry.cpp              injection decision (uid + system package list) and specialization entry
      binder_hook.{h,cpp}    BinderProxy JNI hook and the table of filtered transactions
      parcel_codec.{h,cpp}   filtering of marshalled replies
      package_filter.{h,cpp} packages, components and certificates in replies
      rom_packages.{h,cpp}   the lists of hidden packages and paths
      cert_scrub.{h,cpp}     certificates that name the ROM
      environment.{h,cpp}    environment variables
      fd_alias.{h,cpp}       aliases for inherited descriptors
      build_fields.{h,cpp}   android.os.Build fields
      service_filter.{h,cpp} service name matching
      service_cache.{h,cpp}  sCache cleanup
      resource_hook.{h,cpp}  resource package, asset path and framework string hiding
      feature_filter.{h,cpp} system features
      broadcast_filter.{h,cpp} protected broadcasts
      reflection_filter.{h,cpp} LINEAGE_APK_PATH reflection and ROM classes
      log.{h,cpp}            logging (root companion -> module root, no logcat)
  docs -> ../docs            symlink to repository docs
  scripts -> ../scripts      symlink to repository scripts
scripts/
  package.sh                 package Lineage_Hide.zip (development only, not packaged)
  rename_symbol.py           install-time ELF symbol renamer (GNU/SysV hash aware, Python)
  patch_osversion.py         Tricky Store TEESimulator-RS classes.dex osVersion patcher
  verify_stealth.sh          ELF symbol and /proc maps helper checks (development only, not packaged)
  kernel_patch/
    add_sus_lineage_hide.sh  kernel procfs path and dirty-suffix scrubbing patch
    selinux_hide_expand.sh   KernelSU selinux_hide privileged-context & setxattr probe guards
tests/run.sh                 host tests for the native parsers, the shell library and the wrappers
docs/                        prop_fixed.md attribute-fixing example
images/                      README screenshots (demo and test results)
```

## License

Copyright (C) 2026 GitHub@3515615107.

This project is licensed under the GNU General Public License v3.0; see
[LICENSE](LICENSE).
