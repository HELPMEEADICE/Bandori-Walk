extends "res://scripts/core/main.gd"
func _ready():
	_args=PackedStringArray(["--qa","--suite=audio_trip"])
	super()
