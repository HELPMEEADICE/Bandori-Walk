from pathlib import Path
import sys
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import sources as s
s.ASSET_ROOT=s.P.parent
for k in s.SCHOOLS:s.blender(k,'lights010/lighting_scan.py')
