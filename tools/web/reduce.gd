extends RefCounted
## Compact an existing authored LOD. Copy the original packed attributes,
## including tangents, UV scale, colors and compressed normal frames.
static func compact(s:Dictionary,threshold:float)->bool:
	var lods:Array=s.get("lods",[])
	if lods.is_empty() or s.vertex_count<200:return false
	var width:=2 if int(s.vertex_count)<=65536 else 4
	var use:PackedByteArray=s.index_data
	for i in range(0,lods.size(),2):
		if lods[i]>threshold:break
		use=lods[i+1]
	if use.size()>.75*s.index_data.size():return false
	var count:int=s.vertex_count
	var verts:PackedByteArray=s.vertex_data
	var attrib:PackedByteArray=s.get("attribute_data",PackedByteArray())
	var pos:=8 if (int(s.format)&Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES)!=0 else 12
	var stride:=verts.size()/count-pos
	var other:=attrib.size()/count
	if stride<0 or stride%4!=0 or other%4!=0 or verts.size()!=(pos+stride)*count:return false
	var id:=PackedInt32Array()
	id.resize(count)
	id.fill(-1)
	var order:=PackedInt32Array()
	var indices:=PackedInt32Array()
	indices.resize(use.size()/width)
	for i in indices.size():
		var v:=use.decode_u16(i*2) if width==2 else use.decode_u32(i*4)
		if v>=count:return false
		if id[v]<0:
			id[v]=order.size()
			order.append(v)
		indices[i]=id[v]
	var n:=order.size()
	if n<3 or n>=count:return false
	var dst:=PackedByteArray()
	dst.resize(n*(pos+stride))
	var extra:=PackedByteArray()
	extra.resize(n*other)
	for i in n:
		var v:=order[i]
		for j in range(0,pos,4):dst.encode_u32(i*pos+j,verts.decode_u32(v*pos+j))
		for j in range(0,stride,4):dst.encode_u32(n*pos+i*stride+j,verts.decode_u32(count*pos+v*stride+j))
		for j in range(0,other,4):extra.encode_u32(i*other+j,attrib.decode_u32(v*other+j))
	var packed:=PackedByteArray()
	if n<=65536:
		packed.resize(indices.size()*2)
		for i in indices.size():packed.encode_u16(i*2,indices[i])
	else:packed=indices.to_byte_array()
	s.vertex_count=n
	s.vertex_data=dst
	if other:s.attribute_data=extra
	s.index_count=indices.size()
	s.index_data=packed
	s.erase("lods")
	return true

static func preview(mesh:ArrayMesh,threshold:float)->ArrayMesh:
	var data:=mesh._get_surfaces()
	var saved:=0
	for s in data:
		var before:int=s.vertex_count
		if compact(s,threshold):saved+=before-int(s.vertex_count)
	if saved<500:return mesh
	var result:=ArrayMesh.new()
	result._set_surfaces(data)
	assert(result.get_surface_count()==mesh.get_surface_count())
	return result
