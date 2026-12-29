# OpenN3Display v0.7.0 中文菜单安装与回退

适用环境为 Windows 11 x64、DJI Goggles N3、固件 `01.00.0900`。其它型号或版本未验证。本文仅适用于自己的设备。安装会改动眼镜上的 Analog 组件。请在地面操作，停止录像和图传，保持供电，保留经核验的原版备份。设备与固件、备份或电量检查未通过时停止。

## 1. 先判断需要做什么

- **眼镜已经能显示中文**。直接做第 4 节验证。电脑端保持英文是正常的。
- **眼镜已经安装同版英文 Analog**。按第 2、3 节生成和安装中文组件。请用新目录中的程序。原英文客户端可能把中文资源判定为版本不同。
- **尚未使用过 Analog**。先阅读[上游版本说明](https://github.com/nitinbngowda/OpenN3Display/releases/tag/v0.7.0)和[上游使用说明](https://github.com/nitinbngowda/OpenN3Display/tree/v0.7.0)，确认设备兼容、原版菜单可用且已有可恢复的备份。汉化工具只处理已有便携包的显示资源，不提供固件、权限配置或设备解锁功能。

## 2. 从源码生成中文便携包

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

**成功标志**为两次 `All 13 N3 analog assets verified` 和最后的 `OK`。若出现错误，勿使用半成品。确认版本和路径后以另一个空缺目录重试。额外核验可执行下列命令。

```powershell
Get-FileHash "C:\N3\Chinese\_internal\device\prebuilt\analog\n3_analog_disp" -Algorithm SHA256
```

本版预期 SHA-256 为 `28c0bb25aefb9eeee33f67946c30dbcc9471a0ac18a462ed865bba0ffc3cc539`。出现其他值时，检查 NDK 和源码版本，勿跳过校验。

## 3. 部署中文界面

1. 关闭其它版本的客户端。保持眼镜在主界面，用 USB 数据线直连电脑。启动 `C:\N3\Chinese\OpenN3Display.exe`，确认显示 Goggles N3、正确固件和已连接状态。
2. 打开 **Analog** 页面。若设备仍是同版英文组件，可用中文包的 **Reinstall** 完成组件替换。若页面提供更新，先看计划，确认只更新目标 Analog 组件。若显示权限未就绪、需要修复系统、设备不兼容或备份错误，先停止，保留日志。不要仅凭版本号 0.7.0 判断语言。
3. 等待向导完整结束。更换期间不要同时运行另一个客户端、操作录像、拔线或断电。成功后检查菜单及录像配置。若发生超时，先看第 5 节，避免连续重复写入。
4. 保留完整中文目录及原版目录。两个 EXE 可以相同，安装资源位于各自的子目录，仅复制 EXE 无法带走汉化。

## 4. 冷启动验收

1. 确认没有安装或录像任务。若 Windows 挂载了存储卡，先安全弹出。拔掉 USB，关机再开机，等主界面稳定约 30 秒。
2. 从眼镜的 **设置 → Analog** 进入。按摇杆中键，检查“频道、录像、搜频道、画幅、状态栏、设置、退出”。上下移动高亮，进入设置再返回。长按返回可退出 Analog。
3. 使用已知可正常工作的图传源做地面检查。测试录像时先确认眼镜识别卡，录制短片、停止并在相册回放。检查中文提示、画面与按键分别是否正常。
4. 再关机重开一次，检查无需电脑即可进入中文菜单。用 PC 的 Start Analog 跑通只说明当前会话可用。

## 5. 故障定位与回退

| 现象 | 处理 |
| --- | --- |
| Windows 是英文 | 设计如此。以眼镜内菜单为准。 |
| 原版客户端报资源不同 | 核对打开的目录。用中文包复核，不要用英文包反复修复。 |
| 没有 Analog 入口 | 记录开机状态和客户端日志。检查上游启动服务是否正常，中文文件留存与入口加载分开判断。 |
| 正在加载菜单，之后只剩录像 | 可能是方向输入未就绪。记录是否能确认、返回和上下移动。无摇杆页面按确认可能触发录像。 |
| 插卡却报无卡 | 看 Windows 是否正占用卡。停止操作、安全弹出、断开 USB 后重启眼镜，再独立检查。勿直接格式化。 |
| 切换超时或回退未完成 | 保持供电，保存 Logs，用上游恢复流程核实中断标记和组件状态。未确认恢复完成前勿重启或连续重装。 |

需要恢复英文时，在事务已结束、备份可用且设备空闲的前提下，使用保留的原版同版本目录按上游流程恢复 Analog 组件。原版渲染器 SHA-256 为 `c45ef4d804780684b27a45ad0127a4874c46386af23324628d29a4c9e1dcd9d2`。恢复英文和卸载全部组件是不同操作。不要把别人的分区镜像写入自己的眼镜。
