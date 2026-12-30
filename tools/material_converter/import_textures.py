"""Prepare .import configuration after Godot's first import. Preserve Godot-generated UIDs.
Desktop Forward+ uses high-quality BPTC/BC7 in this build, with explicit normal import hints.
Switch --lossless when comparing uncompressed source pixels.
"""
from pathlib import Path
import sys,re,collections
args=sys.argv[1:]
root=Path(next((x for x in args if not x.startswith('--')), Path(__file__).resolve().parents[2])).resolve()
lossless='--lossless' in args
stats=collections.Counter()
for png in (root/'assets'/'materials').glob('*/*.png'):
    target=png.with_name(png.name+'.import')
    if not target.exists():raise SystemExit('Run Godot --headless --editor --import once first: '+str(target))
    text=target.read_text(encoding='utf-8')
    normal=bool(re.search(r'_N_[\da-f]{12}\.png$',png.name))
    cfg={'mipmaps/generate':'true','detect_3d/compress_to':0,
         'compress/mode':0 if lossless else 2,'compress/high_quality':'true',
         'compress/normal_map':1 if (normal and not lossless) else 2,
         'roughness/mode':1,
         'process/fix_alpha_border':'false',
         'process/normal_map_invert_y':'false'}
    for k,v in cfg.items():
        text,count=re.subn('^'+re.escape(k)+'=.*$',k+'='+str(v),text,flags=re.MULTILINE)
        if count!=1:raise ValueError((target,k,count))
    if text!=target.read_text(encoding='utf-8'):
        target.write_text(text,encoding='utf-8',newline='\n')
        stats['changed']+=1
    stats['normal' if normal else 'rgb']+=1
print(dict(stats))
