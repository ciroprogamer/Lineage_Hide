# Installation / 安装

## Requirements / 前置条件

- **BakaSU**：本项目需搭配 BakaSU 使用；集成内核时建议选择 BakaSU 的 **`main`** 分支，以获得最大兼容性支持。
- **SUSFS**：完整隐藏需要内核侧 SUSFS，安装器缺少 SUSFS 时会中止；内核配置需包含 `CONFIG_KSU_SUSFS_LINEAGE_HIDE=y` 与 `CONFIG_KSU_SELINUX_HIDE_EXPAND=y`（缺失时安装器会提示按音量上打开对应补丁页面，音量下跳过，见 [SUSFS and Kernel](SUSFS-and-Kernel)）。
- **Hybrid Mount 或 NoMount**：Hybrid Mount（`meta-hybrid_mount`）需通过 `hybrid-mount vfs-doctor` 检查，安装器会把模块挂载规则设置为 `default_mode = "vfs"`；NoMount 无需配置。
- **Zygisk Next**：KernelSU/BakaSU 环境需要安装 Zygisk Next，并按下方设置配置。
- **Architecture**：`arm64-v8a` 与 `armeabi-v7a`；安装器按 `$ARCH` 选择 `_arm` / `_arm64` 辅助工具与 Python 运行时。
- **Android / ROM**：Android 15（API 35）及以上；LineageOS 23.2+；已在 OnePlus 8T、LineageOS 24（Android 17）测试。

## Steps / 安装步骤

1. 在 BakaSU 管理器中刷入最新 `Lineage_Hide.zip` 并重启设备。
2. 在 Zygisk Next 中设置：
   - **Denylist Policy**：`Unmount Only`
   - **Use anonymous memory**：关闭
   - **Use Zygisk Next linker**：开启
3. 安装器会在安装阶段处理：
   - 校验 SUSFS、VFS 后端、Android API 与内核配置项，并检查模块更新；
   - 按系统语言动态设置 `module.prop` 的中/英文 `description`，末尾附加 OTA 后需重新安装模块的提示；
   - 卸载旧模块挂载/APEX VFS 规则，释放 `pm` / `service` wrapper ，并以随机名称保存原始 `service` 程序；
   - 释放内置 Python 3.14 运行时，用 `scripts/rename_symbol.py` 改写 `/system/lib*` 与 `/apex/com.android.media/lib*` 下的 `libstagefright.so`；
   - 使用 Hybrid Mount 时用内置 `yq` 写入 VFS 配置；创建描述符副本；修复四个分区 `build.prop`；
   - 如存在 Tricky Store，则用 `scripts/patch_osversion.py` 修补其 `classes.dex` 的 Tag 705 `osVersion` 回退值；
   - 禁用 `org.lineageos.jelly`，导出 `system_packages.txt`；`post-mount.sh` 会以 VFS 规则注册 APEX `libstagefright.so` 副本。
4. 重启后按 [Verification](Verification) 逐项检查。

> **注意**：模块会修改 `/system`，system 分区不可写时保持原文件不变，由开机脚本修正属性。更新模块后必须重启。

## Updating / 更新

- 从 [Releases](https://github.com/3515615107/Lineage_Hide/releases) 下载新版本或通过管理器检查更新；安装器也会用内置 `curl`/`jq` 读取 `update.json` 检查版本。
- 更新后重启，避免 Zygote 仍映射旧版 `.so`。
- 更新日志见 [changelog.md](https://github.com/3515615107/Lineage_Hide/blob/main/changelog.md)。
