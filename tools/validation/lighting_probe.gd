extends Node3D
## Baseline lighting for geometry/import regressions with the full materials.
const Paint=preload("res://scripts/rendering/paint_library.gd")
var library:=Paint.new()
var environment:=Environment.new()
var sun:=DirectionalLight3D.new()

func _ready()->void:
	var w:=WorldEnvironment.new()
	w.environment=environment
	add_child(w)
	var sky:=Sky.new()
	var sky_mat:=ProceduralSkyMaterial.new()
	sky_mat.sky_top_color=Color("488cd7")
	sky_mat.sky_horizon_color=Color("c5e3fa")
	sky_mat.ground_horizon_color=Color("c5e3fa")
	sky_mat.ground_bottom_color=Color("a4b9b1")
	sky.sky_material=sky_mat
	environment.sky=sky
	environment.background_mode=Environment.BG_SKY
	environment.tonemap_mode=Environment.TONE_MAPPER_AGX
	environment.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color=Color("f2f6ff")
	environment.ambient_light_energy=.65
	environment.ssao_enabled=true
	sun.light_color=Color("fff6e6")
	sun.light_energy=2.1
	sun.shadow_enabled=true
	sun.shadow_bias=.025
	sun.shadow_normal_bias=1.2
	sun.directional_shadow_max_distance=98.
	add_child(sun)
	sun.look_at(Vector3(-.4,-1,-.55),Vector3.UP)

func get_material(m:String,attrs:Dictionary)->Material:return library.get_material(m,attrs)
func queue_campus(s:String)->void:library.queue_campus(s)
func campus_progress()->float:return library.campus_progress()
func clear_campus()->void:library.clear_campus()
func set_campus(k:String,_l:Array,r:Dictionary)->void:
	library.set_campus(k,r.texture)
	RenderingServer.global_shader_parameter_set("bw_roof",Vector4(r.rect[0],r.rect[1],r.rect[2],r.rect[3]))
func force_update()->void:pass
