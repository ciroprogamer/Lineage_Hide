# Lineage Hide

[English](README.md) | [简体中文](README.zh-CN.md) | [Wiki](https://github.com/3515615107/Lineage_Hide/wiki)

Lineage Hide 是一个 Zygisk 模块，用于隐藏 LineageOS / 自定义 ROM 指纹。
**全部三方应用生效**

**搜索关键词**：Lineage Hide、LineageOS 隐藏、自定义 ROM 隐藏、Zygisk 模块、
BakaSU、KernelSU、SUSFS、Zygisk Next、Android 16 / 17。

> **English**: Lineage Hide is a Zygisk module that hides LineageOS / custom ROM
> fingerprints from third-party apps. The complete English documentation is in
> [README.md](README.md).

> **BakaSU 搭配要求**：本项目需搭配 **BakaSU** 使用；集成内核时建议选择
> BakaSU 的 **`main`** 分支，以获得最大兼容性支持。

## 目录

- [安装](#安装)
- [兼容性](#兼容性)
- [演示](#演示)
- [与 SUSFS 搭配（重要）](#与-susfs-搭配重要)
- [Zygisk Next 重要配置（否则部分应用会闪退）](#zygisk-next-重要配置否则部分应用会闪退)
- [隐藏通道总览](#隐藏通道总览)
- [注入范围（无配置）](#注入范围无配置)
- [安装与启动集成](#安装与启动集成)
- [内核侧路径隐藏](#内核侧路径隐藏)
- [KernelSU SELinux 状态加固](#kernelsu-selinux-状态加固)
- [构建与发布](#构建与发布)
- [分阶段验证](#分阶段验证)
- [设计约束与经验](#设计约束与经验)
- [目录结构](#目录结构)
- [许可证](#许可证)

## 安装

1. 使用 **BakaSU**，启用 **SUSFS**，并安装可在内核中重定向路径的元模块：
   Hybrid Mount（`meta-hybrid_mount`）或 NoMount；安装器会先校验两者，
   根据系统属性判断语言并只显示对应语言的提示，同时动态写入中文或英文的
   `module.prop` `description`（末尾附带 OTA 后需重新安装模块的提示）；
2. 在 BakaSU 模块管理器中刷入 `Lineage_Hide.zip` 并重启。模块要求
   **Android 15（API 35）及以上**；安装器还会检查内核配置项
   `CONFIG_KSU_SUSFS_LINEAGE_HIDE=y`（仅提示）与
   `CONFIG_KSU_SELINUX_HIDE_EXPAND=y`，后者缺失时可按音量键跳转到补丁页面；
   30 秒无操作自动跳过；
3. 需要可用的 Zygisk 实现（BakaSU / KernelSU 上为 Zygisk Next），并按下文
   「Zygisk Next 重要配置」设置三项开关；
4. 完整隐藏还需要 `scripts/kernel_patch/` 下的两个内核补丁，见下文；集成内核时
   建议选择 BakaSU 的 **`main`** 分支，以获得最大兼容性支持；
5. 安装时会检查模块更新，更新后必须重启；版本变更见
   [changelog.md](changelog.md)。

## 兼容性

- **需搭配 BakaSU + SUSFS + Hybrid Mount（VFS）或 NoMount**：
  - 既没有 `/data/adb/ksu/bin/ksu_susfs` 也没有 SUSFS LKM 标记时安装器会中止；
  - Hybrid Mount 必须通过 `hybrid-mount vfs-doctor` 检查；安装器会用
    `default_mode = "vfs"` 写入 `/data/adb/hybrid-mount/config.toml`。
    NoMount 无需配置；
  - 集成内核时建议选择 BakaSU 的 **`main`** 分支，以获得最大兼容性支持；
- 同时支持 **`arm64-v8a`**（64 位 ARM）与 **`armeabi-v7a`**（32 位 ARM）。
  安装器按 `$ARCH` 选择对应资源：`arm` 使用 `bin/{curl,jq,yq}_arm` 与
  `python_arm/` 便携 Python 3.14 运行时，`arm64` 使用
  `bin/{curl,jq,yq}_arm64` 与 `python_arm64/`；来源与校验值见
  [module/binary_source.md](module/binary_source.md)；
- 要求 **Android 15（API 35）及以上**；理论上支持 LineageOS 23.2 及以上版本；
  测试通过：OnePlus 8T，LineageOS 24（Android 17）；
- **安装器会修改系统文件并配置 VFS**：
  - 把 `pm`/`service` wrapper 安装到模块的 `system/bin`，并在同目录以随机名称
    保存原始 `service` 程序；
  - 安装时改写 `/system/build.prop`（以及 `/product/etc`、
    `/system_ext/etc`、`/system/system_dlkm/etc`）：`userdebug` 改为 `user`，
    所有 `ro.product.*.model` 归一到当前机型（保留原厂值 `mainline`），所有
    `*.build.fingerprint` 统一为 ROM 自带的原厂指纹，并把
    `ro.product.product.device` 设为 `ro.lineage.device`。仅当 ROM 没有自带原厂
    指纹时，才按
    `<brand>/<name>/<device>:<release>/<id>/<incremental>:user/release-keys`
    生成。原文件备份在 `/data/adb/lineage_hide/backup`；
  - 使用内置 Python 运行时和 `scripts/rename_symbol.py` 生成
    `/system/lib64/libstagefright.so`、`/system/lib/libstagefright.so` 与对应
    `/apex/com.android.media/lib64/libstagefright.so`、
    `/apex/com.android.media/lib/libstagefright.so` 的符号改写副本；
    `post-mount.sh` 以 VFS 规则注册 APEX 副本。无论改写是否成功，都不会隐藏该库；
  - 如果存在 `/data/adb/modules/tricky_store/classes.dex`，安装器会用
    `scripts/patch_osversion.py` 把 TEESimulator-RS 的 Tag 705
    `osVersion` 回退值改为 `<Android 大版本>0000` 并保留备份；
  - 禁用 `org.lineageos.jelly`，并把系统应用清单导出到模块目录下的
    `system_packages.txt`；
  - 卸载模块时会恢复被修改的文件（期间已被更新替换的除外）并重新启用浏览器；
- 设备相关的属性 / `build.prop` 示例见
  [docs/prop_fixed.md](docs/prop_fixed.md)；
- 安装模块后如果模块挂载或 `/system/bin/service` / `/system/bin/pm` 路径仍暴露，
  需要安装元模块（MetaModule）：
  <https://kernelsu.org/guide/metamodule.html>；
- 一加欧版机型请安装官方“软件商店”，否则部分应用的特征检查会命中：
  <https://www.oppomobile.com/m/store.html>；
- **部分软件无法打开**：请改用这个 Zygisk Next 版本
  <https://t.me/c/2022002916/124739>
  （新版 Zygisk 注入实现在 360 加壳应用上存在自旋问题），并按
  「Zygisk Next 重要配置」设置管理器；

## 演示

本项目隐藏效果演示视频：<https://b23.tv/437BHCi>

<p align="center"><sub>点击任意截图可查看完整大图。</sub></p>

<table align="center">
  <tr>
    <td align="center">
      <a href="images/detector-native.png"><img src="images/detector-native.png" width="220" alt="Native Detector：环境正常"></a>
      <br><sub>Native Detector</sub>
    </td>
    <td align="center">
      <a href="images/detector-duck.png"><img src="images/detector-duck.png" width="220" alt="Duck Detector：无高危项"></a>
      <br><sub>Duck Detector</sub>
    </td>
    <td align="center">
      <a href="images/detector-chunqiu.png"><img src="images/detector-chunqiu.png" width="220" alt="春秋 Native Check：TEE 检测结果"></a>
      <br><sub>春秋 Native Check</sub>
    </td>
  </tr>
  <tr>
    <td align="center">
      <a href="images/detector-maple.png"><img src="images/detector-maple.png" width="220" alt="Maple 检测：278 项检查，2 项危险、2 项可疑"></a>
      <br><sub>Maple 检测</sub>
    </td>
    <td align="center">
      <a href="images/trebuchet-1.png"><img src="images/trebuchet-1.png" width="220" alt="Trebuchet 分屏测试 1"></a>
      <br><sub>Trebuchet 分屏 1</sub>
    </td>
    <td align="center">
      <a href="images/trebuchet-2.png"><img src="images/trebuchet-2.png" width="220" alt="Trebuchet 分屏测试 2"></a>
      <br><sub>Trebuchet 分屏 2</sub>
    </td>
  </tr>
  <tr>
    <td align="center">
      <a href="images/detector-nativetest-plusplus.png"><img src="images/detector-nativetest-plusplus.png" width="220" alt="Native Test ++：无检测结果"></a>
      <br><sub>Native Test ++</sub>
    </td>
  </tr>
</table>

以上为测试用 OnePlus 8T 上收集的检测器与分屏截图。部分检测器仍会报告 TEE 或
root 相关异常，这些截图作为测试记录保留，并不表示所有检测器都通过。

## 与 SUSFS 搭配（重要）

模块只能改变“目标进程内能看到什么”。内核对外报告的内容——路径可见性、已经打开
的 fd、系统属性——依赖 BakaSU / KernelSU 内核上的 SUSFS，本项目内置配套胶水：

- `boot-completed.sh` 每次开机调用系统提供的 `ksu_susfs`：
  - 把带 ROM 关键词的文件注册为 `add_sus_path_loop`，使目录列表与路径查询对应用不可见；
  - 把文件映射与 idmap 注册为 `add_sus_map`，使其从应用 `/proc/self/maps` 中消失；
  - 用 `resetprop` 删除或清洗含 `lineage` 的系统属性；
  - 隐藏模块自身的 `zygisk/arm64-v8a.so`、`zygisk/armeabi-v7a.so` 与 Zygisk 库；
  - SUSFS 以内核模块（LKM）方式提供（`/sys/module/susfs_guard_lkm`）时，
    `add_sus_path*` 与 `add_sus_map` 改为写入 `/proc/susfs_path` 与
    `/proc/susfs_map`；
- 从 zygote 继承的 fd 的 readlink 目标（`/proc/<pid>/fd/*`）由 Zygisk 部分替换，
  见下文「继承的描述符」。`scripts/kernel_patch/add_sus_lineage_hide.sh` 内核补丁
  额外覆盖 `maps` 以及模块未运行的进程；SUSFS 单独不会改写它们。

## Zygisk Next 重要配置（否则部分应用会闪退）

<p align="center">
  <img src="images/zygisk-next-settings.png" width="320" alt="Zygisk Next 设置：Denylist Policy 为 Unmount Only、Use anonymous memory 关闭、Use Zygisk Next linker 开启">
</p>

Zygisk Next 管理器里请按上图设置，否则部分应用（尤其是 360 加壳应用）会在启动时闪退：

- **Denylist Policy** 选 `Unmount Only`，不要用 `Enforce DenyList`；
- **Use anonymous memory** 关闭；
- **Use Zygisk Next linker** 开启。

模块通过 `FORCE_DENYLIST_UNMOUNT` 在应用进程内卸载挂载点，这三项设置需要与之配合。
Zygisk Next 版本选择见上方“兼容性”一节。

## 隐藏通道总览

| 通道 | 机制 |
| --- | --- |
| ServiceManager 服务 | `BinderProxy.transactNative` JNI hook；枚举/调试回复替换为过滤后的副本；应用发起的直接 lookup 在私有请求副本中等长改写。关键词：`lineage`、`crdroid`、`aospa`、`pixelexperience`、`omnirom`、`protonaosp`，精确匹配 `profile` |
| 资源包 | AssetManager 名称/ID 查询把 `lineageos.platform`（资源包 id `0x3f`）按不存在处理 |
| 系统 feature | 改写 `hasSystemFeature` 请求；从 feature 列表中移除所有 `org.lineageos.*` 条目 |
| 已安装软件包 | PackageManager、LauncherApps、AppWidget、输入法、拼写检查、无障碍、device idle、备份与 WebView 服务的回复中不再包含 ROM 自带的软件包；请求中若指定了这些包名则被改写，由服务端按“未知软件包”回答。仍可见的软件包中，overlay 路径与 ROM 权限也会被移除 |
| 签名证书 | 主体为 ROM 的证书替换为结构完整的设备厂商证书，密钥与摘要均不同 |
| 框架资源与类 | 指向 ROM 应用的字符串与资源路径、`android.adbroot.*`，以及 `SYSTEMSERVERCLASSPATH` 中的 ROM jar |
| 文件 | 由 SUSFS 对普通应用隐藏；原厂系统同样具有的文件重定向到大小相同的中性副本 |
| 命令 | `cmd`、`dumpsys`、`pm`、`service` 的输出不含 ROM 名称 |
| 属性索引 | `/dev/__properties__/property_info` 不再包含 `ro.lineage.*` 与 `custom_version_prop` |
| 权限与设置提供者 | ROM 权限的 `getPermissionInfo`，以及 `lineagesettings` 的 `resolveContentProvider`/`getContentProvider`，表现与不存在时一致 |
| 继承的描述符 | 把 zygote 持有的带 ROM 名称的 APK 换成中性名称的副本 |
| `android.os.Build` | 更新 zygote 在属性修正之前缓存的字段 |
| 受保护广播 | 复制外发 `IActivityManager` 广播请求并等长替换 10 个 lineage Action |
| 反射常量 | `AssetManager.LINEAGE_APK_PATH` 从 `getDeclaredField`/`getField`/`getDeclaredFields` 系列中移除（仅对 `AssetManager` 生效） |

所有进程内通道都**常开**、只作用于被注入的应用进程，且不写 Binder 回复缓冲区；
请求中被替换的名称保持长度不变。

软件包清单在开机时生成，保存在模块目录的 `hidden_packages.txt` 中。清单只可能包含
系统软件包，因此用户安装的应用不会因为名称相似而被隐藏。

### 仍然可见的内容

- 检测应用自己的 native 代码可以直接访问 Binder 驱动，读取未过滤的软件包列表；
  可配合 HMA-OSS 等在 `system_server` 中过滤的模块；
- AOSP 组件的 APK 由 ROM 签名，且必须保持可读；自行解析 `framework-res.apk` 或
  `framework.jar` 的应用仍能找到证书或 ROM 专有字符串；
- App Zygote 可以查询 `adbroot` 等 SELinux 类型，只有
  [内核补丁](#kernelsu-selinux-状态加固)能够拒绝；
- 原厂 Pixel 没有的 AOSP 应用，以及缺少的 Google 应用。

## 注入范围（无配置）

模块在满足以下条件时注入一个进程：

1. uid 属于应用范围（`>= 10000`）；
2. 其包名既不在系统包清单中，也不是当前桌面。

`boot-completed.sh` 每次开机用 `pm list packages -s` 刷新系统包清单
（`/data/adb/modules/lineage_hide/system_packages.txt`），因此**只有三方应用**
会被注入。包名取自应用的数据目录；进程名由应用自行决定，不能作为依据。清单缺失时
由一段硬编码回退保护 SystemUI、Settings、权限控制器、核心 providers、核心服务与
`org.lineageos.*` 应用。`FORCE_DENYLIST_UNMOUNT` 始终开启。

如需让某个应用（例如第三方桌面或备份工具）看到 ROM，把包名逐行写入
`/data/adb/lineage_hide/visible_packages.txt` 并重启。该文件在模块更新后保留。

SUSFS 的路径隐藏对同一批软件包放行，但 Google Play 服务、Google 服务框架与
Play 商店除外：它们会检查设备完整性，不应看到本模块或其他模块隐藏的内容。

## 安装与启动集成

持久化的系统文件修改在安装阶段（`customize.sh`）完成：校验 SUSFS、VFS 后端与
内核配置项、检查更新、卸载旧挂载规则、释放 wrapper / 脚本 / Zygisk 库 /
Python 运行时、保存原始 `service` 程序、改写 `libstagefright.so`、把模块的
Hybrid Mount 挂载模式设置为 `vfs`、创建描述符副本、修复四个 `build.prop`、可选
修补 Tricky Store 的 `classes.dex`、禁用 `org.lineageos.jelly` 并导出
`system_packages.txt`。`post-fs-data.sh` 在 zygote 启动前校验副本，
`boot-completed.sh` 处理运行时状态：

1. 使用 NoMount 时，`post-mount.sh` 仅对普通应用的 UID 替换 `cmd`、`dumpsys`
   与 `service`（`pm` 是调用 `cmd` 的脚本）：删除输出中含自定义 ROM 名称的行，
   查询被隐藏的软件包或服务时返回与不存在时相同的错误。Hybrid Mount 不支持 UID
   规则，此时全局替换 `pm` 与 `service`，`cmd` 不受保护；
2. 对应用进程，`service list` 去除 ROM 服务，`check`/`call` 按
   服务不存在处理；其余调用原样交给原始程序。OnePlus 8T
   （`ro.product.model=KB2000`）上 `service list` 返回固定的 392 项列表；
3. 等待 CE 存储（`sys.user.0.ce_available`），并伪装 bootloader / verified boot
   状态：`ro.boot.flash.locked=1`、`ro.boot.verifiedbootstate=green`、
   `ro.boot.vbmeta.device_state=locked`；`ro.boot.vbmeta.{avb_version,hash_alg,size}`
   仅在缺失时补齐。`ro.debuggable`、`ro.force.debuggable`、`ro.secure`、
   `ro.adb.secure`、`ro.build.type`、`ro.build.tags`、recovery 状态的
   `ro.bootmode` 与 `ro.config.ringtone` 仅在存在时修正，并删除
   `init.svc.adb_root`。`ro.rom.version`、`ro.build.version.ota`、
   `ro.build.ota.versionname` 只在 OnePlus、OPPO、realme 上补充；
4. 替换其余属性值中的 `userdebug`、`test-keys`、`dev-keys`，设置
   `ro.product.*.model`、所有 `*.build.fingerprint`、
   `ro.product.product.device` 与 `ro.vendor.build.security_patch`，使 build id 与
   incremental 和指纹一致，并删除名称含 `lineage`/`Lineage` 的系统属性或清洗其值。
   已经正确的属性不会被写入。删除属性会留下空洞，因此随后重建对应区域，并替换
   属性索引中的名称；
5. 把 SUSFS 的 UID 过滤器设置为上述软件包，并对其余应用隐藏：ROM 软件包所在
   目录、各系统分区与 `/data/resource-cache` 中以 ROM 命名的条目，以及只有 ROM
   才有的配置文件。原厂系统同样具有的文件则重定向（`add_open_redirect`）到
   `/data/resource-cache` 中名称已中性化的副本。另外隐藏 `addon.d`、LineageOS
   更新目录、`sqlite3`、`/data/ssh`、模块自身 native 库与 Zygisk 库；LKM 模式写入
   `/proc/susfs_path` 与 `/proc/susfs_map`。没有 UID 过滤器时软件包目录保持可见，
   否则 ROM 自带应用会无法工作。zygote 持有的文件只有在运行中的进程证明副本已生效
   后才会隐藏。`libstagefright.so` 永远不会被隐藏：系统库依赖它，隐藏会破坏流媒体
   播放，并使 `app_process`（以及 Termux:X11）无法启动；
6. `post-mount.sh` 对模块 `apex/` 目录下的所有改写文件调用
   Hybrid Mount（`vfs rule add`）或 NoMount（`nm rule add`）注册 VFS 规则。

卸载模块时由 `uninstall.sh` 还原持久化修改。

### 继承的描述符

zygote 会一直打开 `/vendor/overlay/LineageSdkOverlay*.apk`、
`/system/framework/org.lineageos.platform-res.apk` 等 APK，所有应用都会继承它们。
只隐藏路径有两个问题：读取 `/proc/self/fd` 仍能看到名称；App Zygote 需要按路径重新
打开继承的文件，会因此崩溃。

因此安装器把这些文件以中性名称复制到 `/data/resource-cache`，模块目录中的
`fd_aliases` 记录原文件与副本的对应关系。进程 specialize 时，模块打开副本并用
`dup3()` 放到同一个描述符编号上，内容、偏移与编号的所有权保持不变。

SUSFS 以内核模块（LKM）方式提供时，path/map 注册改用 `/proc/susfs_path`
与 `/proc/susfs_map`。

> **注意：** 直接改写 `build.prop` 在安装阶段进行，要求当时 system 分区已解锁
> （可读写）。如果分区无法重挂为可写，`boot-completed.sh` 中的运行时属性伪装
> 仍能覆盖应用读到的值。

各命令的 wrapper 只对应用进程（uid ≥ 10000，含其他用户空间）去特征，root/shell 仍得到
原始输出。开机步骤可重复执行，安装器也可安全地重复运行。与进程内钩子不同，
属性改写和 SUSFS 注册是全局生效的。

## 内核侧路径隐藏

`scripts/kernel_patch/add_sus_lineage_hide.sh` 会把 procfs 侧的补丁打到任意内核
源码树：开启 `CONFIG_KSU_SUSFS` 时跟随 SUSFS 的可见性判定，只对 KernelSU 标记为
已卸载模块的应用进程（未授予 root 且开启“卸载模块”的应用及隔离进程）生效，并排除
`set_sus_path_uid_filter` 选中的应用；关闭 SUSFS 时回退为 uid ≥ 10000。这些进程
读取 `/proc/<pid>/fd/*`、`map_files/*`、`maps`、`smaps`、`numa_maps` 时，输出的
路径字符串不再包含 LineageOS 关键词。脚本按函数语义定位（不依赖行号）、幂等，
兼容带 vendor/SUSFS 改动的树。它会在 KernelSU Kconfig 中添加
`CONFIG_KSU_SUSFS_LINEAGE_HIDE`（默认 y）：

```bash
scripts/kernel_patch/add_sus_lineage_hide.sh /path/to/kernel          # 应用
scripts/kernel_patch/add_sus_lineage_hide.sh --check /path/to/kernel  # 仅报告状态
scripts/kernel_patch/add_sus_lineage_hide.sh --revert /path/to/kernel # 撤销
```

脚本写入 `include/linux/lineage_hide.h`，修改 `fs/proc/base.c` 的
`do_proc_readlink()` 与 `fs/seq_file.c` 的 `seq_file_path()`，修改过的文件备份
为 `*.lineage_hide.bak`。`lineage`/`Lineage` 会变为 `unknown`/`Unknown`。它还会把
`scripts/setlocalversion` 里的 `-dirty` 后缀置空，避免本地修改状态通过
`uname -r` 暴露。应用后需重新编译并刷入内核；补丁只改显示字符串，不影响
文件访问与资源加载。

## KernelSU SELinux 状态加固

`scripts/kernel_patch/selinux_hide_expand.sh` 加固 KernelSU 的 `selinux_hide`
特性：该特性代替当前（被 KernelSU 修改过的）策略，用开机时留存的策略副本来回答
应用的 selinuxfs 查询。在特性开启（`CONFIG_KSU_SELINUX_HIDE_EXPAND`）的前提下，
脚本在 `kernel/feature/selinux_hide/selinux_hide_auto.c` 中增加守卫，使这些回退
路径对应用进程（uid ≥ 10000）直接返回 `-EINVAL`，不再验证被拦截的特权上下文：

- `my_write_context()`（`/sys/fs/selinux/context`）拒绝被拦截的特权上下文；
- `my_write_access()`（`/sys/fs/selinux/access`）拒绝 `u:r:shell:s0` +
  `u:r:su:s0`、`u:r:fsck_untrusted:s0` 及被拦截上下文；
- `ksu_handle_selinux_setprocattr()`（`/proc/self/attr/current`）拒绝被拦截上下文；
- `ksu_handle_selinux_inode_setxattr()` 在上下文转换前拒绝被拦截上下文，覆盖
  App Zygote 经 `NETLINK_SELINUX` socket 发起的 `security.selinux` setxattr 探针。

被拦截上下文包括 `ksu`/`ksu_file`、`magisk`/`magisk_file`、`lsposed_file`、
`droidspacesd`、`msd_app`/`msd_daemon`、`xposed_data`/`xposed_file`、`adbroot`、
`zygisk_file`、`yukizygisk_file`、`kp`，名称含 `lineage`、`livedisplay` 或
`adbroot` 的所有类型，以及 `custom_version_prop`。环境检测应用常借这些探针确认净化后的策略
背后是否藏着 `su`、`adbroot`、root 隐藏框架等特权域；拒绝后无论内核实际运行哪份
策略，探针都无法得到肯定结果。root/shell 进程（uid < 10000）不受影响。

脚本应用一份固定的上下文补丁，同时去掉 KSU commit SHA 的 `-dirty` 后缀，并且
幂等：重复应用会提示 “already applied”，并保留 `--check`/`--revert` 供自动化
使用：

```bash
scripts/kernel_patch/selinux_hide_expand.sh /path/to/kernel          # 应用
scripts/kernel_patch/selinux_hide_expand.sh --check /path/to/kernel  # 仅报告状态
scripts/kernel_patch/selinux_hide_expand.sh --revert /path/to/kernel # 撤销
```

`<tree>` 为内核源码根目录（KernelSU 克隆在 `KernelSU/` 并软链为
`drivers/kernelsu`）或 KernelSU 仓库根目录。修改过的文件备份为
`*.selinux_hide.bak`；应用后需重新编译并刷入内核。

## 构建与发布

安装 Gradle 8.11.1、JDK 17 与 Android SDK/NDK；仓库内的 `gradlew` 使用 `PATH`
上的 Gradle。

```bash
./gradlew :module:assembleRelease
bash scripts/package.sh
```

`assembleRelease` 从 `module/zygisk/main/cpp`（manifest 位于
`module/zygisk/main/AndroidManifest.xml`）为 `arm64-v8a` 与 `armeabi-v7a` 构建
Zygisk 库。`package.sh` 会把整个 `module/` 目录（解引用 `module/docs`、
`module/scripts` 及文档软链接）连同构建出的 `zygisk/arm64-v8a.so`、
`zygisk/armeabi-v7a.so` 一起打包进 ZIP，排除 `build.gradle.kts`、生成的构建目录
（`build/`、`.cxx/`、`.gradle/`）以及仅用于开发的脚本
`scripts/package.sh` 与 `scripts/verify_stealth.sh`。ZIP 中每个文件都会附带同名
`<file>.sha256`（64 位 SHA-256 十六进制摘要，无换行）；`customize.sh` 在安装时
从 ZIP 中取出对应校验文件并用 `sha256sum` 逐项校验，缺失或校验失败会中止安装。
随附二进制来源与校验值见 [module/binary_source.md](module/binary_source.md)。

`v*` 标签由 GitHub Actions 构建，发布 `Lineage_Hide.zip` 并把根目录
`update.json` 同步到 `main`，因此 Magisk/KernelSU 管理器可以从 Release 检查更新。

## 分阶段验证

1. **模块加载**：三方应用启动后模块根目录的
   `/data/adb/modules/lineage_hide/lineage_hide.log` 应出现
   `enabled uid=<uid> process=<进程名>`（hook 日志只写入该文件，不进入
   logcat）；系统应用（Settings、SystemUI、`org.lineageos.*`）不应出现该行；
2. **ServiceManager**：三方应用内枚举服务列表不应出现关键词服务；
   Settings 等系统应用仍能看到；
3. **资源包**：三方应用内
   `getIdentifier("config_enableLiveDisplay", "bool", "lineageos.platform")`
   返回 `0`；系统应用仍返回真实 ID；
4. **feature**：三方应用内
   `hasSystemFeature("org.lineageos.livedisplay")` 与
   `hasSystemFeature("org.lineageos.accessories")` 均为 `false`，
   `getSystemAvailableFeatures()` 无真实 `org.lineageos.*` 名称；
5. **广播**：三方应用发送
   `lineageos.intent.action.REFRESH_PREFERENCE` 不抛异常，对端收到的广播 action
   已被等长替换（不会命中 `lineageos.*` 特征）；
6. **反射常量**：三方应用内
   `AssetManager.class.getDeclaredField("LINEAGE_APK_PATH")` 抛
   `NoSuchFieldException`；系统应用仍可见；
7. **SUSFS 注册**：`ksu_susfs` 的注册结果可在管理器/SUSFS 状态中查看；
   应用 `/proc/self/maps` 不应出现模块 `.so` 与 lineage 路径；
8. **内核补丁**：应用 `/proc/self/fd/*` 的 readlink 目标含关键词时显示为
   等长改写（如 `unknown`）；root 进程不受影响；
9. **服务列表**：OnePlus 8T 上 `service list` 返回 392 项静态列表；其他机型
   不应出现含 `lineage` 的服务名；root/shell 仍为原始输出；
10. **pm 命令**：应用内 `pm list packages` 输出不含 `lineage`；root/shell 中仍为
    原始输出；
11. **Bootloader 属性**：`getprop ro.boot.flash.locked` 为 `1`，
    `ro.boot.verifiedbootstate` 为 `green`，`ro.boot.vbmeta.device_state`
    为 `locked`，`ro.build.type` 为 `user`，`ro.debuggable` 为 `0`，
    `ro.config.ringtone` 为 `unknown`；`getprop ro.build.fingerprint` 仍应
    包含 `:user/`，不能变成裸 `user`；`ro.build.flavor` 不应被截断为
    `user`；
12. **libstagefright 符号**：成功改写后，`/system/lib64/libstagefright.so` 与
    `/system/lib/libstagefright.so`（以及存在时的 `/apex/com.android.media/lib64`
    或 `/apex/com.android.media/lib` 副本）中不再导出
    `_ZN7android15ANetworkSession10threadLoopEv`，同时流媒体播放与库的其余功能
    正常；
13. **Tricky Store**：如安装了 Tricky Store，`classes.dex` 中不再包含
    `160000` 回退值（该值本身正确时除外），Tag 705 `osVersion` 返回
    `<Android 大版本>0000`；
14. **KSU 特权探针**：开启 `selinux_hide` 后，应用内经
    `/sys/fs/selinux/context`、`/sys/fs/selinux/access`、setprocattr 或
    App Zygote `NETLINK_SELINUX` socket 的 `security.selinux` setxattr 探测
    `u:r:adbroot:s0`、`u:r:su:s0`、`u:r:magisk:s0`、`u:r:ksu:s0` 等被拦截
    上下文均返回 `EINVAL`；root/shell 进程不受影响；
15. **抖音**：抖音可正常启动并通过环境检测（见上方演示截图）；
16. **继承的描述符**：应用内 `/proc/self/fd` 不出现 ROM 名称，使用 App Zygote 的
    应用可正常启动。

## 设计约束与经验

- **不要写 Binder 回复 Parcel。** 回复可能是指向 binder 缓冲区的 data-reference；
  早期实现在回复里原地改写导致多应用 `Parcel::writeInt32` SIGSEGV，3.2 的
  `listServices` 仍有此问题。现在把回复序列化、过滤后写入自有 Parcel，广播与查询
  改写私有请求副本；软件包相关回复用框架自身的类读取，调用 `setDataSize(0)` 释放
  binder 缓冲区之后才写回；
- **不要 close 资源系统持有的 fd。** 从 zygote 继承的 overlay/platform-res fd 归
  `ZipArchive` 所有，外部 `close()` 触发 fdsan 直接 SIGABRT；用 `dup3()` 放到同一
  编号上则不改变所有者；
- **更新模块必须重启。** zygote 常驻映射模块 `.so`，热替换正在映射的文件会让
  新旧页混用并导致 zygote 崩溃；
- **native 边界。** 进程内钩子只覆盖 Java/框架路径；native 直读 libc 的扫描、纯
  native Binder 调用、`PendingIntent` 代发广播不在覆盖内，需要 SUSFS 与内核补丁
  补齐；
- **隐藏本身要尽量小。** 每多一个钩子就多一份可观测面；已移除对 native 无效的
  list0/readlink 钩子，只保留确有作用的通道；
- **不要跨 `preAppSpecialize` 保留 companion socket。** Zygisk Next 1.3.4+ 会把
  `connectCompanion()` 返回后未在回调结束前关闭的 fd 判为模块 FD 泄漏，在
  `zygisksu` 状态中标记 `module(s) with issue` 并自动关闭该 fd。模块因此在
  `preAppSpecialize` 结束前调用 `log_detach()` 关闭日志 socket，日志只记录该回调
  期间发生的 hook 安装信息；`postAppSpecialize` 之后的运行时日志不会写入文件；
- **改写 `libstagefright.so` 而不是隐藏它。** 安装器释放内置 Python 3.14 运行时
  与 `scripts/rename_symbol.py` 原地等长重命名检测特征符号（保持 ELF 布局不变，
  同步更新 GNU/SysV 哈希表与 bloom filter，替换名每次安装由 `/dev/urandom` 随机
  生成，保留权限、xattr 与时间戳，未匹配到目标符号时不覆盖原库），并覆盖
  64 位与 32 位的 system 和 APEX 副本；`post-mount.sh` 通过 VFS 规则接管 APEX
  副本。库对应用和 SUSFS 保持可见，避免隐藏导致的流媒体与
  Termux:X11 故障；
- **不要在 `boot-completed` 之前修改构建属性。** LineageOS 用各分区指纹与
  `ro.build.version.incremental` 计算包缓存标识；在 `system_server` 启动前修改，
  会使每次开机都被当成 OTA；
- **无挂载的 VFS 后端是硬性前置。** `common.sh` 封装了 Hybrid Mount 与 NoMount；
  释放前卸载旧规则，使用 Hybrid Mount 时用内置 `yq` 写入
  `default_mode = "vfs"`；
- **OnePlus 8T 服务列表是静态快照。** ROM 更新改变服务集合后，需要重新生成
  wrapper 才能同步。
- **原始 `service` 程序仍可访问。** wrapper 以应用 uid 运行，因此必须以同一个
  uid 执行原始程序，无法对该 uid 隐藏副本。副本名称每次安装随机生成，但应用可以从
  wrapper 中读到，只应视为残余暴露，而不是秘密。
- **只对应用替换 `cmd`。** 系统对 `cmd` 依赖过多，不宜全局替换；但它在独立进程中
  运行，输出不受 Zygisk 钩子影响。限定 UID 的 NoMount 规则可以兼顾两者。
- **先设置 SUSFS 过滤器，再隐藏软件包目录。** SUSFS 对所有应用 UID 隐藏路径，
  包括 ROM 自带应用与桌面。
- **没有副本时不要隐藏 zygote 持有的文件。** 这包括框架的所有静态 overlay，而不只是
  名称含 `lineage` 的文件；缺少任何一个都会使所有 App Zygote（例如 Firefox）无法
  启动。
- **内置工具离线可用。** `curl`、`jq`、`yq` 与 Python 随模块 ZIP 同时分发
  `_arm` / `_arm64` 两套资源，安装器按 `$ARCH` 选择对应组合，安装与打补丁不依赖
  设备端工具；来源与校验值记录在 `module/binary_source.md`。
- **未打内核补丁时**，native 扫描器仍可能从应用进程观察到 ROM 文件、映射与属性。

## 目录结构

```
module/                      Magisk/KernelSU 模块源码
  module.prop                模块标识（id=lineage_hide）
  build.gradle.kts           Gradle 构建；指向 zygisk/main/cpp
  customize.sh               安装脚本（校验、VFS 配置、wrapper、build.prop、stagefright、Tricky Store）
  common.sh                  各脚本共用函数（VFS 后端、指纹、副本、ROM 文件）
  post-fs-data.sh            在 zygote 启动前校验描述符副本
  post-mount.sh              挂载后脚本：按 UID 替换命令，注册 APEX libstagefright 副本
  uninstall.sh               还原 build.prop、Tricky Store 与浏览器
  boot-completed.sh          启动完成阶段：属性伪装 + ksu_susfs path/map 注册
  apps/cmd                   cmd 与 dumpsys 的 wrapper，仅普通应用可见（NoMount）
  system/bin/pm              pm wrapper（Hybrid Mount）
  system/bin/service         service wrapper（OnePlus 8T 静态列表 + 输出去特征）
  bin/{curl,jq,yq}_{arm,arm64}  安装器使用的 ARM / ARM64 辅助二进制
  python_arm/                内置便携 Python 3.14 运行时（32 位 ARM）
  python_arm64/              内置便携 Python 3.14 运行时（64 位 ARM）
  zygisk/main/
    AndroidManifest.xml      Gradle 模块使用的 manifest
    cpp/                     Zygisk native 代码
      entry.cpp              注入判定（uid + 系统包清单）与 specialization 入口
      binder_hook.{h,cpp}    BinderProxy JNI 钩子与事务过滤规则表
      parcel_codec.{h,cpp}   过滤序列化后的回复
      package_filter.{h,cpp} 回复中的软件包、组件与证书
      rom_packages.{h,cpp}   被隐藏的软件包与路径清单
      cert_scrub.{h,cpp}     带有 ROM 名称的证书
      environment.{h,cpp}    环境变量
      fd_alias.{h,cpp}       继承描述符的副本替换
      build_fields.{h,cpp}   android.os.Build 字段
      service_filter.{h,cpp} 服务名匹配
      service_cache.{h,cpp}  sCache 清理
      resource_hook.{h,cpp}  隐藏资源包、资源路径与框架字符串
      feature_filter.{h,cpp} 系统 feature
      broadcast_filter.{h,cpp} 受保护广播
      reflection_filter.{h,cpp} LINEAGE_APK_PATH 反射与 ROM 类
      log.{h,cpp}            日志（经 root companion 写入模块根目录，不进入 logcat）
  docs -> ../docs            指向仓库 docs 的软链接
  scripts -> ../scripts      指向仓库 scripts 的软链接
scripts/
  package.sh                 打包 Lineage_Hide.zip（仅开发用，不打包进 ZIP）
  rename_symbol.py           安装时 ELF 符号改写工具（兼容 GNU/SysV 哈希表，Python）
  patch_osversion.py         Tricky Store TEESimulator-RS classes.dex osVersion 补丁
  verify_stealth.sh          ELF 符号与 /proc maps 辅助验证（仅开发用，不打包进 ZIP）
  kernel_patch/
    add_sus_lineage_hide.sh  内核 procfs 路径与 -dirty 后缀清理补丁
    selinux_hide_expand.sh   KernelSU selinux_hide 特权上下文与 setxattr 探针防护
tests/run.sh                 主机测试（native 解析、shell 公共库与 wrapper）
docs/                        属性修复示例（docs/prop_fixed.md）
images/                      README 截图（演示、测试结果）
```

## 许可证

Copyright (C) 2026 GitHub@3515615107。

本项目以 GNU General Public License v3.0 发布，详见 [LICENSE](LICENSE)。
