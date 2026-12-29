# SPDX-License-Identifier: GPL-3.0-or-later
"""Apply the text-only desktop overlay to a clean OpenN3Display 0.7.0 source directory."""
from pathlib import Path
import shutil
import sys


def overlay(source: Path) -> None:
    pc = source / "src" / "openn3display"
    if 'version = "0.7.0"' not in (source / "pyproject.toml").read_text("utf-8"):
        raise ValueError("Expected OpenN3Display v0.7.0")
    if (pc / "ui/zh_cn.py").exists():
        raise ValueError("Use a clean source tree")
    edits = {}
    def change(name, before, after, count=1):
        path = pc / name
        text = edits.get(path, path.read_text("utf-8"))
        if text.count(before) != count:
            raise ValueError(f"Unexpected source in {name}: {before}")
        edits[path] = text.replace(before, after)

    for name in ("widgets", "pages", "taskcard", "banner"):
        change(f"ui/{name}.py", "from .theme import ", "from .zh_cn import tr\nfrom .theme import ")
    w = "ui/widgets.py"
    change(w, "super().__init__(parent, text=text,", "super().__init__(parent, text=tr(text),")
    change(w, "    def _wrap(self, event:", '''    def configure(self, cnf=None, **kwargs):
        if "text" in kwargs and isinstance(kwargs["text"], str):
            kwargs["text"] = tr(kwargs["text"])
        return super().configure(cnf, **kwargs)

    config = configure

    def _wrap(self, event:''')
    change(w, '"measure", self._font, self.text', '"measure", self._font, tr(self.text)')
    change(w, "text=self.text, font=", "text=tr(self.text), font=", 2)
    change(w, "text=self.detail, font=", "text=tr(self.detail), font=")
    change(w, 'label=f"  {text}  "', 'label=f"  {tr(text)}  "')
    change("ui/banner.py", 'label["text"] != text:', 'label["text"] != tr(text):')
    for item in ("detail", "right"):
        change("ui/taskcard.py", f'row.{item} != {item}["text"]', f'tr(row.{item}) != {item}["text"]')
    for label in ("Reading the goggles' logs.", "Nothing logged yet.", "The goggles have nothing logged."):
        change("ui/pages.py", f'"{label}"', f'tr("{label}")')
    change("ui/taskcard.py", 'if self._open else "+ ") + text)', 'if self._open else "+ ") + tr(text))')
    change("../../tests/test_app_behaviour.py", 'assert "Copying the last clip" in window.title()',
           'assert "正在复制最近的录像" in window.title()')
    # Keep the logs and the model in their original language for support tooling.
    change("app.py", "from .ui.banner import", "from .ui.zh_cn import tr\nfrom .ui.banner import")
    for label in ("Your goggles are being changed", "Wait until this step has finished, then close the app."):
        change("app.py", f'"{label}",', f'tr("{label}"),')
    change("app.py", 'self.title(f"{__app_name__}: {last}")', 'self.title(f"{__app_name__} · {tr(last)}")')
    change("app.py", 'self.title(f"{__app_name__} v{__version__}")',
           'self.title(f"{__app_name__} v{__version__} · 简体中文")')
    for style, prefix in [("text",""), ("strong"," Semibold"), ("display"," Semibold")]:
        change("ui/theme.py", f"{style} = family(",
               f'{style} = family("Microsoft YaHei UI{prefix}", "Microsoft YaHei UI", "Microsoft YaHei", ')
    for path, text in edits.items():
        path.write_bytes(text.encode("utf-8"))
    shutil.copyfile(Path(__file__).with_name("zh_cn.py"), pc / "ui/zh_cn.py")


if __name__ == "__main__":
    overlay(Path(sys.argv[1]))
