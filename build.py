# SPDX-License-Identifier: GPL-3.0-or-later
"""Build a new PC-side package from an unmodified v0.7.0 portable directory."""
from pathlib import Path
import hashlib
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parent
MANIFEST = "0ba9b5ef41175acaadd395384550bfcdc3940a1d5dd06cdd684d65fa53b319a5"
DISPLAY = "28c0bb25aefb9eeee33f67946c30dbcc9471a0ac18a462ed865bba0ffc3cc539"


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def check(condition, message):
    if not condition:
        raise SystemExit(message)


def build(original, ndk, dest):
    check(not dest.exists() and not dest.is_relative_to(original),
          "Choose a NEW output directory outside the original package.")
    manifest = original / "FILES.sha256"
    check(sha(manifest) == MANIFEST, "Expected the original v0.7.0 Windows portable release.")
    tools = ndk / "toolchains/llvm/prebuilt/windows-x86_64/bin"
    check((tools / "clang.exe").is_file(), "NDK r26b not found.")
    for line in manifest.read_text(encoding="utf8").splitlines():
        digest, name = line.split(maxsplit=1)
        check(sha(original / name) == digest, "Original file mismatch: " + name)
        target = dest / name
        target.parent.mkdir(exist_ok=True, parents=True)
        shutil.copyfile(original / name, target)
    src = dest / "source"
    for name in ("n3_analog_disp.c", "n3_dvr.h", "n3_ui_draw.h", "n3_ui_zh.h", "n3_ui_zh_font.h"):
        shutil.copyfile(ROOT / "src" / name, src / "device/analog-sdr" / name)
    shutil.copyfile(ROOT / "LICENSE-NotoSansSC.txt", dest / "licenses/LICENSE-NotoSansSC.txt")
    rel = Path("device/prebuilt/analog")
    renderer = src / rel / "n3_analog_disp"
    subprocess.run([tools / "clang.exe", "--target=aarch64-linux-android28", "-O3",
                    "-mcpu=cortex-a55", "-mno-outline-atomics", "-Wall", "-Wextra",
                    "-Werror=incompatible-pointer-types", "-I", "device/pc-display/include",
                    "-Wno-cpp", "-o", renderer, "device/analog-sdr/n3_analog_disp.c",
                    "-ldl", "-lm"], cwd=src, check=True)
    subprocess.run([tools / "llvm-strip.exe", renderer], check=True)
    check(sha(renderer) == DISPLAY, "Unexpected build hash. Do not install this output.")
    sys.dont_write_bytecode = True
    sys.path.insert(0, str(src / "src"))
    from openn3display.analog import analog_stamp_text, verify_analog_bundle
    for directory in (src / rel, dest / "_internal" / rel):
        if directory != renderer.parent:
            shutil.copyfile(renderer, directory / renderer.name)
        (directory / "analog.stamp").write_bytes(analog_stamp_text(directory).encode("ascii"))
        sums = directory / "SHA256SUMS.txt"
        names = [row.split()[1] for row in sums.read_text().splitlines() if row]
        sums.write_bytes("".join(f"{sha(directory / n)}  {n}\n" for n in names).encode("ascii"))
        ok, detail = verify_analog_bundle(directory)
        check(ok, detail)
        print(detail)
    files = sorted(p for p in dest.rglob("*") if p.is_file())
    (dest / manifest.name).write_bytes("".join(
        f"{sha(p)}  {p.relative_to(dest).as_posix()}\n" for p in files).encode("utf8"))
    print("OK:", dest / "OpenN3Display.exe")


if __name__ == "__main__":
    if len(sys.argv) != 4:
        raise SystemExit("python build.py ORIGINAL_DIR NDK_DIR NEW_OUTPUT_DIR")
    build(*(Path(p).resolve() for p in sys.argv[1:]))
