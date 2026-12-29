# SPDX-License-Identifier: GPL-3.0-or-later
"""Offline regression checks for desktop translations. No installation or hardware needed."""
import unittest
from zh_cn import TEXT, tr


class ChineseUi(unittest.TestCase):
    def test_controls(self):
        self.assertEqual([tr(x) for x in ("Analog", "Stream", "Device", "Logs")],
                         ["模拟图传", "串流", "设备", "日志"])
        self.assertEqual(tr("Install Analog"), "安装模拟图传")
        self.assertEqual(tr("Start Analog"), "启动模拟图传")
        self.assertEqual(tr("Reinstall"), "重新安装")
        self.assertEqual(tr("Update now"), "立即更新")
        self.assertEqual(tr("Uninstall"), "卸载")

    def test_runtime_values(self):
        self.assertEqual(tr("Analog 0.7.0 is up to date"), "模拟图传 0.7.0 已是最新版")
        self.assertEqual(tr("Step 3 of 4: Install"), "第 3 步，共 4 步 · 安装")
        self.assertEqual(tr("Signal -72 dB. Pick a channel to switch right away."),
                         "信号 -72 dB。选择频道即可切换。")
        self.assertEqual(tr("Downloading 0.7.1, 37%"), "正在下载 0.7.1，已完成 37%")
        self.assertEqual(tr("Automatic (NVENC found)"), "自动（检测到 NVENC）")

    def test_untranslated_identifiers(self):
        for text in ("R5", "5806 MHz", "DJI Goggles N3", "01.00.0900", "h264_nvenc",
                     "Ctrl+Alt+S", "USB driver\nstatus=ok", "", "已连接"):
            self.assertEqual(tr(text), text)

    def test_catalog(self):
        for original, translated in TEXT.items():
            with self.subTest(source=original):
                self.assertTrue(translated.strip())
                self.assertEqual(original.count("{}"), translated.count("{}"))
                self.assertEqual(tr(original.replace("{}", "123")), translated.replace("{}", "123"))


if __name__ == "__main__":
    unittest.main()
