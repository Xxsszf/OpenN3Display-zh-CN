# OpenN3Display-zh-CN

让 DJI Goggles N3 的模拟图传菜单显示简体中文。基于 [OpenN3Display v0.7.0](https://github.com/nitinbngowda/OpenN3Display/tree/v0.7.0) 的独立社区改版，适配记录来自固件 `01.00.0900` 的一台 N3。

**[中文安装与回退教程](docs/INSTALL.md)** · [实测过程](docs/TESTING.md) · [中文词表](src/n3_ui_zh.h) · [上游项目](https://github.com/nitinbngowda/OpenN3Display)

![N3 眼镜真机录像第 57 秒。F4 5800 MHz，左侧显示频道、录像、搜频道、画幅、状态栏、设置和退出。](docs/images/analog.png)

*眼镜端 DVR 原帧，1920 × 1080。左侧是中文菜单，底部是接收状态。画面上的飞控 OSD 由视频源提供。*

## 汉化范围

| 位置 | 变化 |
| --- | --- |
| 眼镜内 Analog | 频道搜索、录像、画面、滤镜、天线、带宽、部分状态和错误提示 |
| 字体 | 内置 Noto Sans SC 字形子集，英文和数字沿用上游字体 |
| 其它界面 | Windows 客户端、DJI 设置中的 Analog 入口、飞控 OSD 保持原样 |

这里只发布汉化源码和本地构建工具。下载仓库 ZIP 后按教程生成中文便携包。原始录像、个人配置、分区备份和第三方安装程序均未随仓库分发。汉化不改变射频算法，也不解决启动服务和摇杆接管问题。

## 开发与许可

翻译在显示时查表，内部选项保持上游值。修改词条时检查 [glyphs.txt](glyphs.txt) 是否包含新字。现成的字形头文件足以构建。若要重新生成，需在仓库根目录准备 NotoSansSC.ttf，检查上游字体生成器和 [适配脚本](make-zh-font.ps1)，在支持 WPF 的 Windows PowerShell 中运行后检查输出。重新编译的二进制会改变，发布前应单独审查和验证新版本。

代码沿用 [GPL-3.0-or-later](LICENSE)，保留上游版权和许可声明。字体许可见 [Noto Sans SC](LICENSE-NotoSansSC.txt) 和 [Barlow](LICENSE-Barlow.txt)。感谢 nitinbngowda 和上游贡献者。本项目与 DJI 及原作者没有官方隶属关系。
