extends "res://scripts/core/main.gd"
func _ready():
	_args=PackedStringArray(["--qa","--suite=weather"])
	super()
