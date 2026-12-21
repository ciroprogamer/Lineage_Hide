# Hidden Channels / 隐藏通道

Lineage Hide 在第三方应用进程中处理以下通道（所有进程内通道只对 `uid >= 10000` 且不在系统包清单中的第三方应用生效）：

| 通道 | 机制 |
| --- | --- |
| ServiceManager 服务 | `BinderProxy.transactNative` JNI hook；枚举/调试回复替换为过滤后的副本；直接 lookup 在私有请求副本中等长改写。关键词：`lineage`、`crdroid`、`aospa`、`pixelexperience`、`omnirom`、`protonaosp`，精确匹配 `profile` |
| 资源包 | `AssetManager` 资源名/ID 查询把 `lineageos.platform`（资源包 ID `0x3f`）按不存在处理 |
| 系统 feature | 改写 `hasSystemFeature` 请求；从 feature 列表中移除所有 `org.lineageos.*` 条目 |
| 已安装软件包与签名 | 各系统服务的回复中移除 ROM 自带软件包，并替换主体为 ROM 的签名证书 |
| 框架资源与类 | 移除指向 ROM 应用的字符串与路径，`android.adbroot.*` 按不存在处理 |
| 文件 | SUSFS 对普通应用隐藏 ROM 文件，或重定向到大小相同的中性副本 |
| 权限与设置提供者 | ROM 权限与 `lineagesettings` 的查询表现与不存在时一致 |
| 继承的描述符 | 把 zygote 持有的带 ROM 名称的 APK 换成中性名称的副本 |
| `android.os.Build` | 更新 zygote 在属性修正之前缓存的字段 |
| 受保护广播 | 复制外发 `IActivityManager` 广播请求，等长替换 10 个 LineageOS Action |
| 反射常量 | 从 `AssetManager` 的反射结果中移除 `LINEAGE_APK_PATH` |
| 系统属性 | 属性伪装与 `lineage` 名称/值清理，见 [SUSFS and Kernel](SUSFS-and-Kernel) |
| `libstagefright.so` | 安装时由内置 Python 运行时与 `scripts/rename_symbol.py` 原地等长重命名 `_ZN7android15ANetworkSession10threadLoopEv` 并维护 GNU/SysV 哈希表 |
| 命令 wrapper | `cmd` / `dumpsys` / `pm` / `service` 对应用进程去除含 ROM 名称的条目（`cmd` 与 `dumpsys` 需要 NoMount） |

> 请求中被替换的名称保持长度不变；模块不会直接写入 Binder 回复缓冲区。详见仓库 [README](https://github.com/3515615107/Lineage_Hide/blob/main/README.zh-CN.md)。
