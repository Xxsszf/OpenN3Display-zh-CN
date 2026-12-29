# OpenN3Display-zh-CN

让 DJI Goggles N3 的模拟图传菜单显示简体中文。基于 [OpenN3Display v0.7.0](https://github.com/nitinbngowda/OpenN3Display/tree/v0.7.0) 的独立社区改版，适配记录来自固件 `01.00.0900` 的一台 N3。

## [下载 Windows x64 中文便携包 · 约 73 MiB](https://github.com/Xxsszf/OpenN3Display-zh-CN/releases/download/v0.7.0-zh-CN.1/OpenN3Display-0.7.0-zh-CN.1-Windows-x64.zip)

**完整解压 ZIP → 打开 `OpenN3Display.exe` → 在 Analog 页按原版向导安装或更新。** 无需另下英文版、安装 Python 或自行编译。请保留同目录下的 `_internal` 等文件夹。

电脑界面仍显示英文和版本号 0.7.0。在眼镜的 **设置 → Analog** 里按摇杆中键，查看中文菜单。

[发行说明与校验值](https://github.com/Xxsszf/OpenN3Display-zh-CN/releases/tag/v0.7.0-zh-CN.1) · **[中文安装与回退教程](docs/INSTALL.md)** · [实测过程](docs/TESTING.md) · [中文词表](src/n3_ui_zh.h) · [上游项目](https://github.com/nitinbngowda/OpenN3Display)

> [!IMPORTANT]
> **开机注意事项 · 每次拔线开机，等画面闪黑后再进设置**
>
> - **安装过程中不要拔线。** 向导确认完成后，安全弹出已挂载的存储卡。此后每次开机前都请拔掉 USB 数据线和充电线，用眼镜电池开机。
> - **开机后先等约 15 秒。** 本机画面会短暂闪黑一次。等画面恢复，再打开 **设置 → Analog**。过早进入设置可能看不到入口，请退出设置后再进。具体等待时间因设备而异。
> - **带线开机可能导致 Persistent Root 未生效。** 若入口一直不出现，先拔线完整关机再开机。单次没看到入口不能证明 Root 已被卸载。
> - **本机恢复记录。** 本机曾在 Root 失效后卸载后装的 OpenN3Display 组件（含 Persistent Root），重新安装并拔线重启后恢复。仅指这套软件的附加组件。请先备份设置和录像，确认没有安装任务未完成，切勿清空存储卡或删除 DJI 系统文件。

![N3 眼镜真机录像第 57 秒。F4 5800 MHz，左侧显示频道、录像、搜频道、画幅、状态栏、设置和退出。](docs/images/analog.png)

*眼镜端 DVR 原帧，1920 × 1080。左侧是中文菜单，底部是接收状态。画面上的飞控 OSD 由视频源提供。*

## 汉化范围

| 位置 | 变化 |
| --- | --- |
| 眼镜内 Analog | 频道搜索、录像、画面、滤镜、天线、带宽、部分状态和错误提示 |
| 字体 | 内置 Noto Sans SC 字形子集，英文和数字沿用上游字体 |
| 其它界面 | Windows 客户端、DJI 设置中的 Analog 入口、飞控 OSD 保持原样 |

便携包保留上游 Windows 程序、安装流程、串流和接收组件。安装资源中的菜单渲染器已换成中文版本，随附对应源码、字体许可和更新后的校验清单。原始录像、个人配置和设备备份均未打包。

**版本提醒**　客户端的更新来源仍指向上游。接受上游更新或用英文包重新部署，可能使眼镜恢复英文。汉化包版本请查看[本项目 Releases](https://github.com/Xxsszf/OpenN3Display-zh-CN/releases)。GitHub 自动生成的 Source code 压缩包只适合开发。

## 开发与许可

翻译在显示时查表，内部选项保持上游值。修改词条时检查 [glyphs.txt](glyphs.txt) 是否包含新字。现成的字形头文件足以构建。若要重新生成，需在仓库根目录准备 NotoSansSC.ttf，检查上游字体生成器和 [适配脚本](make-zh-font.ps1)，在支持 WPF 的 Windows PowerShell 中运行后检查输出。重新编译的二进制会改变，发布前应单独审查和验证新版本。

代码沿用 [GPL-3.0-or-later](LICENSE)，保留上游版权和许可声明。字体许可见 [Noto Sans SC](LICENSE-NotoSansSC.txt) 和 [Barlow](LICENSE-Barlow.txt)。感谢 nitinbngowda 和上游贡献者。本项目与 DJI 及原作者没有官方隶属关系。
