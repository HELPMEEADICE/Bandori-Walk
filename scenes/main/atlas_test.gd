extends "res://scripts/core/main.gd"
func _ready():
	_args.append("--qa")
	_args.append("--suite=atlas")
	super._ready()
