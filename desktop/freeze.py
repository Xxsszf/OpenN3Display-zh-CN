# SPDX-License-Identifier: GPL-3.0-or-later
"""Rebuild the Windows UI in a fresh output folder while preserving all device assets."""
from pathlib import Path
import hashlib
import shutil
import subprocess
import sys
import tempfile
from overlay import overlay


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def freeze(root):
    root = root.resolve()
    src = root / "source"
    manifest = root / "FILES.sha256"
    files = {n: h for h, n in (line.split(maxsplit=1) for line in manifest.read_text("utf8").splitlines())}
    if any(digest(root / name) != h for name, h in files.items()):
        raise ValueError("Package differs from its manifest")
    if files.get("OpenN3Display.exe") != "a7f53afd797592058f1bcea986e8c18bcaa0be805eb453cd1cd0929c0d924d64":
        raise ValueError("Expected the original 0.7.0 desktop app in a clean build directory")
    if files.get("_internal/device/prebuilt/analog/n3_analog_disp") != "28c0bb25aefb9eeee33f67946c30dbcc9471a0ac18a462ed865bba0ffc3cc539":
        raise ValueError("Expected the Chinese Analog display package")
    overlay(src)
    with tempfile.TemporaryDirectory(prefix="n3-ui-", dir=root.parent) as tmp:
        work = Path(tmp)
        # Match upstream's onedir and windowed settings. The release already includes
        # its external tools, compatibility data, device binaries and UI assets.
        subprocess.run([
            sys.executable, "-B", "-m", "PyInstaller", "--onedir", "--windowed",
            "--log-level", "WARN", "--noupx", "--name", "OpenN3Display",
            "--specpath", work, "--workpath", work / "work", "--distpath", work / "dist",
            "--paths", src / "src", "--collect-all", "libusb_package", "--collect-all", "usb",
            "--hidden-import", "usb.core", "--hidden-import", "usb.util",
            "--hidden-import", "usb.backend.libusb1", src / "src/openn3display/__main__.py",
        ], cwd=src, check=True)
        generated = work / "dist/OpenN3Display"
        # Refuse to mix in a Python runtime or dependencies from another version.
        for p in (generated / "_internal").rglob("*"):
            if not p.is_file():
                continue
            name = p.relative_to(generated).as_posix()
            if name not in files:
                raise RuntimeError("Missing runtime file in the original package: " + name)
            if (name.endswith((".pyd", "/python312.dll", "/libusb-1.0.dll", "/tk86t.dll", "/tcl86t.dll"))
                    and files[name] != digest(p)):
                raise RuntimeError("Runtime mismatch: " + name)
        from PyInstaller.archive.readers import CArchiveReader
        def modules(exe):
            return CArchiveReader(str(exe)).open_embedded_archive("PYZ.pyz")
        old = modules(root / "OpenN3Display.exe")
        new = modules(generated / "OpenN3Display.exe")
        changed = {"openn3display.app", *("openn3display.ui." + name
                   for name in ("banner", "pages", "taskcard", "widgets", "theme"))}
        missing = set(old.toc) - set(new.toc)
        if missing:
            raise RuntimeError(f"Modules missing: {sorted(missing)}")
        for name in old.toc:
            if name.startswith("openn3display.") and name not in changed:
                if old.extract(name) != new.extract(name):
                    raise RuntimeError("Changed code outside UI: " + name)
        if "openn3display.ui.zh_cn" not in new.toc:
            raise RuntimeError("Missing translations")
        print("All original modules present. Additional modules:", sorted(new.toc.keys() - old.toc.keys()))
        shutil.copyfile(generated / "OpenN3Display.exe", root / "OpenN3Display.exe")
    files["source/src/openn3display/ui/zh_cn.py"] = ""
    manifest.write_bytes("".join(f"{digest(root / name)}  {name}\n" for name in sorted(files)).encode("utf8"))


if __name__ == "__main__":
    freeze(Path(sys.argv[1]))
