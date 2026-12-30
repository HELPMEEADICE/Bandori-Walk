extends SceneTree
## Preserve 4.7.2 ImporterMesh screen-space thresholds with their original index buffers.
func _initialize():
	for id in OS.get_cmdline_user_args():
		var source:="res://.work/"+id+"/resources.json"
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://.work/p16/"+id))
		var out:=FileAccess.open("res://.work/p16/"+id+"/levels.bin",FileAccess.WRITE)
		for path in JSON.parse_string(FileAccess.get_file_as_string(source)):
			var bank=ResourceLoader.load(path,"",ResourceLoader.CACHE_MODE_IGNORE)
			for mesh in bank.meshes:
				for surf in mesh.get("_surfaces"):
					var lods:Array=surf.get("lods",[])
					out.store_32(surf.vertex_count)
					out.store_32(surf.index_count)
					out.store_32(lods.size()/2)
					for j in range(0,lods.size(),2):
						out.store_float(lods[j])
						out.store_32(lods[j+1].size())
						out.store_buffer(lods[j+1])
		out.close()
		print("Levels: ",id)
	quit()
