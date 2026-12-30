extends SceneTree

func _init()->void:
	var out:=FileAccess.open("res://builds/Godot-LICENSES.txt", FileAccess.WRITE)
	out.store_line("Godot Engine "+str(Engine.get_version_info().string)+"\n")
	out.store_line(Engine.get_license_text())
	for component in Engine.get_copyright_info():
		out.store_line("\n"+str(component.name))
		for part in component.parts:
			for name_ in part.copyright:out.store_line("Copyright "+name_)
			out.store_line(str(part.license))
	var licenses:=Engine.get_license_info()
	for id in licenses:
		out.store_line("\n\n"+str(id)+"\n")
		out.store_line(licenses[id])
	out.close()
	quit()
