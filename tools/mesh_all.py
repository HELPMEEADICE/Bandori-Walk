from sources import *
for k in [i for i in sys.argv if i in SCHOOLS] or SCHOOLS:
    blender(k,'blender/mesh_stream.py')
