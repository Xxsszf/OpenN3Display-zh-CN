# OpenN3Display-zh-CN

Windows 客户端和 DJI Goggles N3 眼镜内的模拟图传菜单均支持简体中文。基于 [OpenN3Display v0.7.0](https://github.com/nitinbngowda/OpenN3Display/tree/v0.7.0) 的独立社区改版，适配记录来自固件 `01.00.0900` 的一台 N3。

## [下载 Windows x64 中文便携包 · 约 73 MiB](https://github.com/Xxsszf/OpenN3Display-zh-CN/releases/download/v0.7.0-zh-CN.4/OpenN3Display-0.7.0-zh-CN.4-Windows-x64.zip)

**完整解压 ZIP → 打开 `OpenN3Display.exe` → 在“模拟图传”页按原版向导安装或更新。** 无需另下英文版、安装 Python 或自行编译。请保留同目录下的 `_internal` 等文件夹。

**从旧版升级**　请使用 .4 完整便携包，按原向导更新眼镜组件。若你已安装本次本地录屏与曲目版，无需为公开发布重复安装。

[发行说明与校验值](https://github.com/Xxsszf/OpenN3Display-zh-CN/releases/tag/v0.7.0-zh-CN.4) · **[中文安装与回退教程](docs/INSTALL.md)** · [实测过程](docs/TESTING.md) · [电脑端词表](desktop/zh_cn.py) · [眼镜端词表](src/n3_ui_zh.h) · [上游项目](https://github.com/nitinbngowda/OpenN3Display)

> [!IMPORTANT]
> **开机注意事项 · 每次拔线开机，等画面闪黑后再进设置**
>
> - **安装过程中不要拔线。** 向导确认完成后，安全弹出已挂载的存储卡。此后每次开机前都请拔掉 USB 数据线和充电线，用眼镜电池开机。
> - **开机后先等约 15 秒。** 本机画面会短暂闪黑一次。等画面恢复，再打开 **设置 → 模拟图传**。过早进入设置可能看不到入口，请退出设置后再进。具体等待时间因设备而异。
> - **带线开机可能导致 Persistent Root 未生效。** 若入口一直不出现，先拔线完整关机再开机。单次没看到入口不能证明 Root 已被卸载。
> - **本机恢复记录。** 本机曾在 Root 失效后卸载后装的 OpenN3Display 组件（含 Persistent Root），重新安装并拔线重启后恢复。仅指这套软件的附加组件。请先备份设置和录像，确认没有安装任务未完成，切勿清空存储卡或删除 DJI 系统文件。

## 界面预览

![Windows 中文客户端，模拟图传、串流、设备和日志四个页面入口](docs/images/desktop.png)

*中文版 Windows 客户端窗口截图，缩放 150%。设备连接、电量和频道由离线测试提供。*

![N3 眼镜真机录像第 57 秒。F4 5800 MHz，左侧显示频道、录像、搜频道、画幅、状态栏、设置和退出。](docs/images/analog.png)

*眼镜端 DVR 原帧，1920 × 1080。左侧是中文菜单，底部是接收状态。画面上的飞控 OSD 由视频源提供。*

## 菜单录屏与播放曲目

新增「设置 → 开始录屏」和「设置 → 播放曲目」。菜单画面保存为无声 H.264 MP4，右下角红点指示录制。曲目由眼镜蜂鸣器播放。[操作、限制、源码构建和回退](docs/FEATURES.md)。

![眼镜实测录屏中的模拟图传、播放曲目和停止录屏菜单](docs/images/recording.png)

*取自本次实测 MP4 第 1 秒，1920×1080 原帧，展示新增曲目和录屏入口。*

## 汉化范围

| 位置 | 变化 |
| --- | --- |
| Windows 客户端 | 模拟图传、串流、设备、日志四个页面，以及安装向导、更新提示和确认对话框 |
| 原生设置菜单 | 模拟图传入口、启动按钮、频道及设置项。频段字母、频道号和 MHz 保留原样。 |
| 眼镜内 Analog | 频道搜索、录像、画面、滤镜、天线、带宽、部分状态和错误提示 |
| 字体 | 内置 Noto Sans SC 字形子集，英文和数字沿用上游字体 |
| 保留原文 | 飞控 OSD、设备返回的诊断内容、原始日志、命令行及第三方工具界面 |

本次增加菜单录屏和曲目播放，更新原生菜单组件、监督脚本、启动脚本及校验文件。Windows 客户端、图传渲染器和安装向导沿用上一版。见[启动菜单源码](src/mod_n3_menu.c)。

**版本提醒**　客户端的更新来源仍指向上游。使用内置更新可能把电脑端换回英文版。此后再次部署，眼镜菜单也可能恢复英文。汉化包版本请查看[本项目 Releases](https://github.com/Xxsszf/OpenN3Display-zh-CN/releases)。GitHub 自动生成的 Source code 压缩包只适合开发。

## 开发与许可

[构建中文客户端](docs/INSTALL.md#构建-windows-中文客户端)。电脑端通过 [界面适配脚本](desktop/overlay.py) 在控件绘制时查表翻译，保留原有操作标识。修改眼镜端词条时检查 [glyphs.txt](glyphs.txt) 是否包含新字。现成的字形头文件足以构建。若要重新生成，需在仓库根目录准备 NotoSansSC.ttf，检查上游字体生成器和 [适配脚本](make-zh-font.ps1)，在支持 WPF 的 Windows PowerShell 中运行后检查输出。重新编译的二进制会改变，发布前应单独审查和验证新版本。

代码沿用 [GPL-3.0-or-later](LICENSE)，保留上游版权和许可声明。字体许可见 [Noto Sans SC](LICENSE-NotoSansSC.txt) 和 [Barlow](LICENSE-Barlow.txt)。感谢 nitinbngowda 和上游贡献者。本项目与 DJI 及原作者没有官方隶属关系。

曲目来源与版权范围另见 [功能说明](docs/FEATURES.md#播放曲目)，原作品旋律的权利不包含在代码 GPL 授权内。
