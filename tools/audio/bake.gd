extends SceneTree
## Resolve walkable finishes before the render batches are discarded.
const Geo=preload("res://scripts/world/geometry.gd")
const TYPES={
	"asphalt":"Asphalt StaffAsphalt Tarmac",
	"stone":"Paver BrickWalk StoneTile Terrace Brick WalkBrick Sunbrick Ashlar RoseCourt RoofBrick Limestone venue_LaneBrick",
	"wood":"Oak Maple GymFloor Parquet Deck Plank VarnishedCourt DojoBoards AshWood Cedar Walnut",
	"tile":"Tile AquaFloor ClubTile CoolTile Terrazzo Mosaic PorchFloor",
	"rubber":"Lino Carpet Cork Tatami LibraryCarpet GreenWalk HeadCarpet",
	"metal":"Steel Aluminium Metal Iron Grate OldCopper",
	"soil":"Sand Soil Yamichi",
	"grass":"Lawn venue_TurfEdge venue_TurfA venue_TurfB venue_TurfC venue_TurfD",
	"gravel":"Gravel",
	"concrete":"Concrete Stair RoofSeal RoofSlab"
}
func _initialize():
	for school in ["hanasakigawa","haneoka","tsukinomori"]:
		bake(school)
	quit()

func bake(school):
	var data=JSON.parse_string(FileAccess.get_file_as_bytes("res://assets/schools/"+school+"/campus.bw").decompress_dynamic(67108864,FileAccess.COMPRESSION_DEFLATE).get_string_from_utf8())
	var meshes=[]
	for path in data.banks:
		meshes.append_array(load(path).meshes)
	var table={}
	for k in TYPES:
		for mat in TYPES[k].split(" "):table[mat]=k
	table["Hall / Mint linoleum"]="rubber"
	table["Hall / Stone aggregate"]="stone"
	var faces={}
	var trees=PackedVector3Array()
	var parts={}
	for g in data.draws:
		var mesh=meshes[int(g[0])]
		var names=[]
		for i in g[1]:names.append(data.materials[int(i)][0])
		for instance in g[4]:
			if instance[0]!="":parts[instance[0]]=" ".join(names).to_lower()
			if g[2]==2 and ("Leaf" in " ".join(names) or "Broadleaf" in names or "Bark" in names):
				var bounds=Geo.xf(instance[1])*mesh.get_aabb()
				if bounds.size.y>1.3:trees.append(bounds.get_center())
		for i in names.size():
			if not table.has(names[i]):continue
			var mat=table[names[i]]
			var a=mesh.surface_get_arrays(i)
			var verts=a[Mesh.ARRAY_VERTEX]
			var idx=a[Mesh.ARRAY_INDEX]
			if idx==null:idx=range(verts.size())
			var tris=faces.get(mat,PackedVector3Array())
			for instance in g[4]:
				var xf=Geo.xf(instance[1])
				if (xf*mesh.get_aabb()).size.x<.12 or (xf*mesh.get_aabb()).size.z<.12:continue
				for j in range(0,idx.size(),3):
					var p=xf*verts[idx[j]]
					var q=xf*verts[idx[j+1]]
					var r=xf*verts[idx[j+2]]
					var n=(q-p).cross(r-p)
					if abs(n.y)<.009 or abs(n.y)<n.length()*.72:continue
					tris.append(p)
					tris.append(q)
					tris.append(r)
			faces[mat]=tris
	var doors={}
	for k in data.moving:
		var g=data.moving[k]
		if g.kind!="door":continue
		var names=parts.get(g.parts[0].name,"")
		doors[k]="wood_door" if ("wood" in names or "oak" in names or "maple" in names or "cedar" in names or "walnut" in names) else ("glass_door" if "glass" in names else "metal_door")
	var out=FileAccess.open_compressed("res://assets/audio/"+school+".bw",FileAccess.WRITE,FileAccess.COMPRESSION_ZSTD)
	out.store_var([faces,trees,doors])
	print(school," trees ",trees.size()," mats ",faces.keys()," ",doors.values().count("wood_door")," ",doors.values().count("glass_door"))
