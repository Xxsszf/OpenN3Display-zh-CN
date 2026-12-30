# OpenN3Display v0.7.0 中文菜单安装与回退

适用环境为 Windows 11 x64、DJI Goggles N3、固件 `01.00.0900`。其它型号或版本未验证。本文仅适用于自己的设备。安装会改动眼镜上的 Analog 组件。请在地面操作，停止录像和图传，保持供电，保留经核验的原版备份。设备与固件、备份或电量检查未通过时停止。

> [!IMPORTANT]
> **开机注意事项 · 每次拔线开机，等画面闪黑后再进设置**
>
> - **安装过程中不要拔线。** 向导确认完成后，安全弹出已挂载的存储卡。此后每次开机前都请拔掉 USB 数据线和充电线，用眼镜电池开机。
> - **开机后先等约 15 秒。** 本机画面会短暂闪黑一次。等画面恢复，再打开 **设置 → 模拟图传**。过早进入设置可能看不到入口，请退出设置后再进。具体等待时间因设备而异。
> - **带线开机可能导致 Persistent Root 未生效。** 若入口一直不出现，先拔线完整关机再开机。单次没看到入口不能证明 Root 已被卸载。
> - **本机恢复记录。** 本机曾在 Root 失效后卸载后装的 OpenN3Display 组件（含 Persistent Root），重新安装并拔线重启后恢复。仅指这套软件的附加组件。请先备份设置和录像，确认没有安装任务未完成，切勿清空存储卡或删除 DJI 系统文件。

## 1. 下载与解压

**从旧版升级**　如果眼镜的设置页仍显示 Analog，请用新版客户端按向导更新眼镜组件。若已显示“设置 → 模拟图传”且启动菜单正常，无需重复安装。

1. 从 [v0.7.0-zh-CN.4 发行页](https://github.com/Xxsszf/OpenN3Display-zh-CN/releases/tag/v0.7.0-zh-CN.4) 的 **Assets** 获取 [OpenN3Display-0.7.0-zh-CN.4-Windows-x64.zip](https://github.com/Xxsszf/OpenN3Display-zh-CN/releases/download/v0.7.0-zh-CN.4/OpenN3Display-0.7.0-zh-CN.4-Windows-x64.zip)。选择 Windows x64 便携包。文件名为 Source code 的两个压缩包仅供开发使用。
2. 在新目录完整解压，例如 `C:\N3\Chinese`。进入解压得到的 `OpenN3Display` 文件夹，确认能看到 `OpenN3Display.exe`、`_internal`、`bin` 和 `source`。不要混合覆盖英文版目录。
3. 本包已包含中文 Windows 客户端和眼镜端中文资源，日常使用无需下载原版、Python 或 NDK。可选校验如下，在下载目录打开 PowerShell 执行。

```powershell
Get-FileHash ".\OpenN3Display-0.7.0-zh-CN.4-Windows-x64.zip" -Algorithm SHA256
```

对照 [SHA-256 文件](https://github.com/Xxsszf/OpenN3Display-zh-CN/releases/download/v0.7.0-zh-CN.4/OpenN3Display-0.7.0-zh-CN.4-Windows-x64.zip.sha256)，结果应为 `32c5f090aac4756506a70115c879042656de91a8f9bc9b17b091c3e495b5ae47`。不一致时停止使用该副本，重新下载。

## 2. 按原版向导安装或更新

关闭其它版本客户端，等眼镜进入主界面，用 USB 数据线直连电脑。运行新目录中的 **OpenN3Display.exe**，进入 **模拟图传** 页，核对型号与固件。安装前查看向导计划，原版完整安装可能包含持久化 Root（Persistent Root）和开机菜单等系统改动。若不接受，取消操作。

| 当前状态 | 操作 |
| --- | --- |
| 首次安装 | 确认原版向导列出的检查和改动，使用 **安装模拟图传**。不必先装一遍英文版。 |
| 已经安装英文版 | 若向导显示 **更新模拟图传**，点击 **立即更新**。相同版本号也可能因资源不同而提示更新。无需先卸载。 |
| 已安装旧版中文 | 如需录屏和曲目功能，按 .4 新版向导更新。已装本次本地功能版则无需重复安装。 |
| 只有 **启动模拟图传** 或提示已是最新版 | 先核对启动目录和眼镜实际语言。**启动模拟图传** 用于启动会话，不会重新安装菜单。 |
| 提示 **修复模拟图传**、安装中断、版本更高或设备不兼容 | 暂停操作，在 **日志** 页选择 **保存报告**。检查提示原因与[上游说明](https://github.com/nitinbngowda/OpenN3Display/tree/v0.7.0)，不要强制降级或连续重装。 |

安装期间保持供电和 USB 连接，等待向导确认完成。若安装超时，参见第 4 节。保留完整目录，今后使用此目录内的程序。上游自动更新未改动，更新电脑程序后再次部署可能恢复英文。

## 3. 冷启动验收

1. 确认没有安装或录像任务。若 Windows 挂载了存储卡，先安全弹出。拔掉所有 USB 和充电线，关机再开机。等约 15 秒，画面闪黑并恢复后再进入设置。
2. 从眼镜的 **设置 → 模拟图传** 进入。按摇杆中键，检查“频道、录像、搜频道、画幅、状态栏、设置、退出”。上下移动高亮，进入设置再返回。长按返回可退出 Analog。
3. 使用已知可正常工作的图传源做地面检查。测试录像时先确认眼镜识别卡，录制短片、停止并在相册回放。检查中文提示、画面与按键分别是否正常。
4. 再关机重开一次，检查无需电脑即可进入中文菜单。用电脑端的 **启动模拟图传** 跑通只说明当前会话可用。

## 4. 故障定位与回退

| 现象 | 处理 |
| --- | --- |
| Windows 是英文 | 检查窗口标题是否有“简体中文”。退出旧程序，从新版目录运行，避免使用旧快捷方式。原始日志、命令行、设备返回信息以及第三方工具仍可能是英文。 |
| 原版客户端报资源不同 | 核对打开的目录。用中文包复核，不要用英文包反复修复。 |
| 没有模拟图传入口 | 先退出设置等候加载，再进设置。若仍无入口，按上方注意事项检查是否带线开机。记录客户端状态和日志，区分启动未生效与文件缺失。 |
| 正在加载菜单，之后只剩录像 | 可能是方向输入未就绪。记录是否能确认、返回和上下移动。无摇杆页面按确认可能触发录像。 |
| 插卡却报无卡 | 看 Windows 是否正占用卡。停止操作、安全弹出、断开 USB 后重启眼镜，再独立检查。勿直接格式化。 |
| 切换超时或回退未完成 | 保持供电，保存日志，用上游恢复流程核实中断标记和组件状态。未确认恢复完成前勿重启或连续重装。 |

仅需切换电脑端语言时，退出新版并打开保留的英文客户端即可，无需连接眼镜或执行安装操作。

需要恢复眼镜端英文时，在事务已结束、备份可用且设备空闲的前提下，使用保留的原版同版本目录按上游流程恢复 Analog 组件。原版渲染器 SHA-256 为 `c45ef4d804780684b27a45ad0127a4874c46386af23324628d29a4c9e1dcd9d2`。恢复英文和卸载全部组件是不同操作。不要把别人的分区镜像写入自己的眼镜。

## 附录 · 可选的源码构建

以下仅供开发者复现。已下载 Windows 便携包的用户可跳过。

准备以下文件。示例路径可替换，空格路径要保留引号。

1. 从上游 v0.7.0 Releases 获取 Windows x64 原版便携包，完整解压到 `C:\N3\original`。确认其下的 `OpenN3Display` 目录同时有 `OpenN3Display.exe`、`FILES.sha256`、`source`、`_internal`。上游的 Source code ZIP 不能代替便携包。
2. 从[本仓库下载源码](https://github.com/Xxsszf/OpenN3Display-zh-CN/archive/refs/heads/main.zip)，完整解压，找到含有 `build.py` 的目录。
3. 准备 [Python 3.12 x64](https://www.python.org/downloads/windows/) 和 [Android NDK r26b Windows 版](https://github.com/android/ndk/wiki/Unsupported-Downloads#r26b)，版本号 26.1.10909125。示例 NDK 根目录为 `C:\N3\android-ndk-r26b`。直接使用仓库中的字形表即可。
4. 在含有 `build.py` 的文件夹打开 PowerShell。执行下面两行。最后一个参数必须是尚不存在的目录。

```powershell
python --version
python .\build.py "C:\N3\original\OpenN3Display" "C:\N3\android-ndk-r26b" "C:\N3\Chinese"
```

若 Windows 使用 Python 启动器，可将 `python` 换成 `py -3.12`。脚本只在电脑上构建，不连接眼镜。它验证原包清单，复制清单内文件，替换汉化源码，编译 AArch64 渲染器，再用上游函数重建版本标记并校验两份资源。

**眼镜端构建成功标志**为两次 `All 13 N3 analog assets verified` 和最后的 `OK`。若出现错误，勿使用半成品。确认版本和路径后以另一个空缺目录重试。额外核验可执行下列命令。

```powershell
Get-FileHash "C:\N3\Chinese\_internal\device\prebuilt\analog\n3_analog_disp" -Algorithm SHA256
```

本版预期 SHA-256 为 `28c0bb25aefb9eeee33f67946c30dbcc9471a0ac18a462ed865bba0ffc3cc539`。出现其他值时，检查 NDK 和源码版本，勿跳过校验。

### 构建 Windows 中文客户端

上一步的输出仍带有上游英文客户端。在仓库根目录打开 PowerShell，使用独立的 Python 3.12.10 x64 环境执行以下命令。也可以将 `$root` 指向刚解压的 `v0.7.0-zh-CN.1` 便携包中包含 EXE 的目录。请使用一份新的构建副本，脚本会直接更新该副本的客户端和随附源码。

```powershell
$root = "C:\N3\Chinese"
py -3.12 -m venv .venv
$python = ".\.venv\Scripts\python.exe"
& $python -m pip install -r "$root\source\requirements.txt" "pyinstaller-hooks-contrib==2026.11"
& $python -B .\desktop\test_zh_cn.py
& $python -B .\desktop\freeze.py $root
```

本版使用 PyInstaller 6.22.3。构建脚本先校验输入目录及两个可执行文件，再对 v0.7.0 的界面源码应用翻译并重建 Windows 程序。它核对模块和运行库，更新 `FILES.sha256`。构建成功后，打开目录中的 `OpenN3Display.exe` 检查标题和四个中文页面。不要单独分发 EXE。

### 构建 .3 原生菜单包（历史步骤）

上面的步骤构建到电脑端汉化。复现本次增量时，请将 [zh-CN.2 正式包](https://github.com/Xxsszf/OpenN3Display-zh-CN/releases/tag/v0.7.0-zh-CN.2) 全新解压到 C:\N3\CN2。脚本核对基线清单，需要使用该发行包。第三个参数指定尚不存在的输出目录。

~~~powershell
py -3.12 -B .\build_native_zh.py "C:\N3\CN2\OpenN3Display" "C:\N3\android-ndk-r26b\toolchains\llvm\prebuilt\windows-x86_64\bin" "C:\N3\CN3"
~~~

验证时打开眼镜设置，检查“模拟图传”、启动按钮及频道列表。若固件缺少所需的 UTF-8 接口，菜单会回退到英文。


## 构建当前 .4 版

上方为历史构建步骤。当前录屏和曲目版使用 .3 为基线，执行 build_features.py。详见 [功能说明和构建命令](FEATURES.md)。
