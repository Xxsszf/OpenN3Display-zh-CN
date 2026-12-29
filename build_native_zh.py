# SPDX-License-Identifier: GPL-3.0-or-later
# Local N3 Settings menu translation. Only text and its encoding change.
import hashlib, shutil, subprocess, sys, zipfile
from pathlib import Path

here = Path(sys.argv[3]).resolve()
here.mkdir(parents=True,exist_ok=False)
base, ndk = map(Path,sys.argv[1:3])
dest = here / 'OpenN3Display'
if dest.exists(): raise SystemExit('Choose a new output directory.')
def sha(path): return hashlib.sha256(path.read_bytes()).hexdigest()
def check(cond, msg):
    if not cond: raise SystemExit(msg)
def replace1(s,a,b):
    check(s.count(a)==1,a)
    return s.replace(a,b)

manifest = base/'FILES.sha256'
check(sha(manifest)=='97e5deea011ff48a11c6392a2bf546e433fa89fcacacf5db04884c6aa9e047df','Expected extracted zh-CN.2 release')
old={}
for row in manifest.read_text('utf8').splitlines():
    h,n=row.split(maxsplit=1)
    check(sha(base/n)==h,n)
    old[n]=h
    (dest/n).parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(base/n,dest/n)

src=dest/'source'
c=src/'device/analog-sdr/mod_n3_menu.c'
check(sha(c)=='18238b0af76e7ef69636ffd31670d94aef57943fd94d3603c18a55c04ca40ba1','Unexpected source')
s=c.read_text('utf8')
captions={
'Analog':'模拟图传', 'Analog FPV':'模拟图传', 'Analog Mode':'模拟图传模式',
'Start Analog':'启动模拟图传', 'Launch Analog':'启动模拟图传', 'Starting Analog...':'正在启动模拟图传...',
'Off (Digital O4)':'关闭（数字 O4）', 'Test Color Bars (6s)':'测试彩条（6 秒）',
'Test picture':'测试画面', 'Test picture (6 s)':'测试画面（6 秒）',
'Band':'频段', 'Channel':'频道', 'Before you fly':'飞行前检查',
'Picture shape':'画幅', 'Status line':'状态栏', 'On':'开', 'Off':'关',
'R (Raceband)':'R 频段 (Raceband)', 'F (FatShark)':'F 频段 (FatShark)',
'E (Boscam E)':'E 频段 (Boscam E)', 'B (Boscam B)':'B 频段 (Boscam B)', 'A (Boscam A)':'A 频段 (Boscam A)'
}
for key in captions: check('"'+key+'"' in s,key)
s=s.replace('g_ew_str(', 'menu_text(')
anchor='static fn_ew_str_ansi_t g_ew_str       = NULL;'
code=r'''
/* UI only. Keep the original ASCII captions on runtimes without UTF-8.
 * EwNewStringUtf8 counts bytes excluding the trailing NUL. */
typedef void *(*menu_utf8_fn)(const unsigned char *, int);
static menu_utf8_fn menu_utf8;

static void *menu_text(const char *text)
{
    static const struct { const char *en; const char *zh; } captions[] = {
'''
for en,zh in captions.items():
    code+='        {"'+en+'", "'+zh+'"},\n'
code+=r'''    };
    if (!menu_utf8 || !*text) return g_ew_str(text);
    for (size_t i = 0; i < sizeof captions / sizeof captions[0]; ++i) {
        if (!strcmp(text, captions[i].en)) {
            text = captions[i].zh;
            break;
        }
    }
    return menu_utf8((const unsigned char *)text, (int)strlen(text));
}
'''
s=replace1(s,anchor,anchor+'\n'+code)
a='g_ew_str      = (fn_ew_str_ansi_t)dlsym(RTLD_DEFAULT, "EwNewStringAnsi");'
s=replace1(s,a,a+'''
    menu_utf8 = (menu_utf8_fn)dlsym(RTLD_DEFAULT, "EwNewStringUtf8");
    mlog(menu_utf8 ? "N3 Settings zh-CN: UTF-8 ready" : "N3 Settings: English fallback");''')
s=replace1(s,'"Ch %d (%u MHz)"','menu_utf8 ? "频道 %d (%u MHz)" : "Ch %d (%u MHz)"')
s=replace1(s,'"Start Analog (%c%d, %u MHz)"','menu_utf8 ? "启动模拟图传 (%c%d, %u MHz)" : "Start Analog (%c%d, %u MHz)"')
s=replace1(s,'    void *item_analog = g_add_item2','    mlog(menu_utf8 ? "N3 Settings zh-CN: creating menu" : "N3 Settings: creating menu in English");\n    void *item_analog = g_add_item2')
c.write_bytes(s.encode())
for b in 'RFEBA':
    for ch in range(1,9):
        check(len(f'启动模拟图传 ({b}{ch}, 5917 MHz)'.encode())<48,'title')
        check(len(f'频道 {ch} (5917 MHz)'.encode())<32,'channel')
print('translated',len(captions),'captions + 2 formats')
rel=Path('device/prebuilt/analog')
lib=src/rel/'mod_n3_menu.so'
subprocess.run([ndk/'clang.exe','--target=aarch64-linux-android28','-shared','-fPIC','-O2','-Wall','-Wextra','-Werror=incompatible-pointer-types','-Werror=format','-o',lib,'device/analog-sdr/mod_n3_menu.c','-ldl'],cwd=src,check=True)
subprocess.run([ndk/'llvm-strip.exe',lib],check=True)
for v in list(captions.values())+['启动模拟图传 (%c%d, %u MHz)','频道 %d (%u MHz)','EwNewStringUtf8']:
    check(v.encode() in lib.read_bytes(),v)
print('Menu',lib.stat().st_size,sha(lib))
sys.path.insert(0,str(src/'src'))
from openn3display.analog import analog_stamp_text, verify_analog_bundle, AnalogController
from openn3display.config import StreamConfig
from openn3display.update import parse_files
for root in (src,dest/'_internal'):
    b=root/rel
    if root!=src: shutil.copyfile(lib,b/lib.name)
    (b/'analog.stamp').write_bytes(analog_stamp_text(b).encode('ascii'))
    m=b/'SHA256SUMS.txt'
    names=[line.split()[1] for line in m.read_text().splitlines() if line.strip()]
    m.write_bytes(''.join(f'{sha(b/n)}  {n}\n' for n in names).encode('ascii'))
    ok,msg=verify_analog_bundle(b)
    check(ok,msg)
    print(msg)
ok,msg=AnalogController(StreamConfig()).validate_menu_binaries()
check(ok,msg)
new={n:sha(dest/n) for n in old}
diff={n for n in old if new[n]!=old[n]}
print('Changed:',sorted(diff))
allow={'source/device/analog-sdr/mod_n3_menu.c'} | {a+'/device/prebuilt/analog/'+b for a in ['source','_internal'] for b in ['mod_n3_menu.so','analog.stamp','SHA256SUMS.txt']}
check(diff==allow,'Unexpected files changed')
listing=''.join(f'{new[n]}  {n}\n' for n in sorted(new))
check(parse_files(listing)==new,'manifest mismatch')
(dest/'FILES.sha256').write_bytes(listing.encode())
z=here/'OpenN3Display-0.7.0-zh-CN.3-Windows-x64.zip'
with zipfile.ZipFile(z,'x',zipfile.ZIP_DEFLATED,compresslevel=3) as f:
    for n in list(new)+['FILES.sha256']: f.write(dest/n,'OpenN3Display/'+n)
with zipfile.ZipFile(z) as f:
    for n,h in new.items(): check(hashlib.sha256(f.read('OpenN3Display/'+n)).hexdigest()==h,n)
z.with_suffix('.zip.sha256').write_text(sha(z)+'  '+z.name+'\n')
print('Package verified',len(new),sha(z))
