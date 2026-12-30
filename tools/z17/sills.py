from joints import Joints
from window_caps import patch
from pathlib import Path
import json

patch()
floor=Joints('haneoka')
for j in [7694,7757,7771]:
 floor.joint((7692,0,'Wall'),(j,0,'AquaFloor'),1,.333)
floor.save()
Path('reports/z17/floor.json').write_text(json.dumps(floor.log))
