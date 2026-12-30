# SPDX-License-Identifier: GPL-3.0-or-later
"""Build .4 from an extracted .3 Windows release. Does not connect to hardware."""
from pathlib import Path
import hashlib,shutil,subprocess,sys,zipfile
ROOT=Path(__file__).resolve().parent
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def check(ok,msg):
    if not ok:raise RuntimeError(msg)
def build(base,ndk,dest):
    check(not dest.exists(),"Output directory must not exist")
    manifest=base/"FILES.sha256"
    check(sha(manifest)=="a02014d3d1b669ed70777405390631714ed02b85b143f1451529960ae809de5e","Expected extracted zh-CN.3 release")
    files={n:h for h,n in (l.split(maxsplit=1) for l in manifest.read_text("utf8").splitlines())}
    for n,h in files.items():
        check(sha(base/n)==h,n)
        (dest/n).parent.mkdir(parents=True,exist_ok=True)
        shutil.copyfile(base/n,dest/n)
    source=dest/"source"
    for n in ("mod_n3_menu.c","n3_menu_supervisor.sh","n3_analog_launcher.sh"):
        shutil.copyfile(ROOT/"src"/n,source/"device/analog-sdr"/n)
    lib=source/"device/prebuilt/analog/mod_n3_menu.so"
    subprocess.run([ndk/"clang.exe","--target=aarch64-linux-android28","-shared","-fPIC","-O2","-Wall","-Wextra","-Werror=incompatible-pointer-types","-Werror=format","-o",lib,"device/analog-sdr/mod_n3_menu.c","-ldl"],cwd=source,check=True)
    subprocess.run([ndk/"llvm-strip.exe",lib],check=True)
    check(sha(lib)=="333e2dcf91b247c3bdf15fd81b78c3f39c92ebf4b17ce2efd5d11d423811c075","Unexpected compiled menu hash")
    sys.dont_write_bytecode=True
    sys.path.insert(0,str(source/"src"))
    from openn3display.analog import analog_stamp_text,verify_analog_bundle
    for root in (source,dest/"_internal"):
        folder=root/"device/prebuilt/analog"
        for n in ("n3_menu_supervisor.sh","n3_analog_launcher.sh"):
            shutil.copyfile(ROOT/"src"/n,folder/n)
        if root!=source:shutil.copyfile(lib,folder/lib.name)
        (folder/"analog.stamp").write_bytes(analog_stamp_text(folder).encode("ascii"))
        sums=folder/"SHA256SUMS.txt"
        names=[l.split()[1] for l in sums.read_text().splitlines() if l.strip()]
        sums.write_bytes("".join(f"{sha(folder/n)}  {n}\n" for n in names).encode("ascii"))
        ok,detail=verify_analog_bundle(folder)
        check(ok,detail)
        print(detail)
    manifest=dest/"FILES.sha256"
    manifest.write_bytes("".join(f"{sha(dest/n)}  {n}\n" for n in sorted(files)).encode())
    out=dest.parent/"OpenN3Display-0.7.0-zh-CN.4-Windows-x64.zip"
    with zipfile.ZipFile(out,"x",zipfile.ZIP_DEFLATED,compresslevel=3) as z:
        for n in [*sorted(files),"FILES.sha256"]:z.write(dest/n,"OpenN3Display/"+n)
    Path(str(out)+".sha256").write_bytes(f"{sha(out)}  {out.name}\n".encode())
    print("OK",out,sha(out))
if __name__=="__main__":
    if len(sys.argv)!=4:raise SystemExit("python build_features.py EXTRACTED_CN3 NDK_BIN NEW_OUTPUT")
    build(*(Path(x).resolve() for x in sys.argv[1:]))
