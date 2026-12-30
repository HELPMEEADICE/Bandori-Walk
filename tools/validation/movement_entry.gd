extends "res://scripts/core/main.gd"
## MCP accepts a scene but no user arguments. Run the production game in its QA mode.
@export_enum("Matrix", "Lifts", "Campus") var suite:=0

func _ready() -> void:
	_args=PackedStringArray(["--qa","--suite=movement"])
	super()

func _run_tests() -> void:
	if suite==0:
		super()
		return
	if suite==2:
		var runner=load("res://tools/validation/movement.gd").new()
		runner.tag="campus"
		add_child(runner)
		runner.start(self)
		return
	var lift=load("res://tools/validation/real_lifts.gd").new()
	lift.args=PackedStringArray(["--lift-photo"])
	add_child(lift)
	lift.start(self)
