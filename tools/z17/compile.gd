extends "res://tools/perf016/compile.gd"

func _initialize():
	for id in ["tsukinomori","haneoka","hanasakigawa"]:
		var dir="res://.work/z17/"+id+"/"
		var root="res://assets/schools/"+id+"/"
		var patches=JSON.parse_string(FileAccess.get_file_as_string(dir+"patches.json"))
		var info={"source":FileAccess.get_sha256(root+"stream.bw"),"paths":{}}
		for row in patches:
			var src=dir+"%04d.stream"%row[0]
			assert(FileAccess.get_sha256(src)==row[3])
			var f=FileAccess.open(src,FileAccess.READ)
			var bank=Bank.new()
			bank.base_index=int(row[1])
			bank.signature=row[3]
			for j in int(row[2]):
				var item=mesh(f)
				assert(item)
				bank.meshes.append(item)
			assert(f.get_position()==f.get_length())
			var dest=root+"p17_%04d.res"%row[0]
			var old=root+"p16_%04d.res"%row[0]
			assert(ResourceSaver.save(bank,dest,ResourceSaver.FLAG_COMPRESS)==OK)
			var copy=ResourceLoader.load(dest,"",ResourceLoader.CACHE_MODE_IGNORE)
			assert(copy.signature==bank.signature and copy.meshes.size()==bank.meshes.size())
			for j in copy.meshes.size():
				var a=bank.meshes[j]
				var b=copy.meshes[j]
				assert(b.get_surface_count()==a.get_surface_count())
				for k in a.get_surface_count():
					assert(a.surface_get_array_index_len(k)==b.surface_get_array_index_len(k))
			info.paths[old]=dest
		var file=FileAccess.open(root+"depth.bw",FileAccess.WRITE)
		file.store_string(JSON.stringify(info))
		file.close()
		print("PATCHED ",id," ",patches.size())
	quit()
