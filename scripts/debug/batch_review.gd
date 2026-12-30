extends Node3D
# Diagnostic material only. Restore overrides before changing modes.
var debug_material:=ShaderMaterial.new()
var tracked:Dictionary={}
var thresholds:Dictionary={}
var show_lod:=false
var campus:Node3D

func setup(owner_node:Node3D,mode:int):
	campus=owner_node
	show_lod=mode==22
	var path="res://assets/schools/"+campus.school+"/lod_review.bw"
	if show_lod and FileAccess.file_exists(path):
		thresholds=JSON.parse_string(FileAccess.get_file_as_string(path))
	var shader=Shader.new()
	shader.code="""
shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;
instance uniform vec4 errors : instance_index(2);
instance uniform float batch : instance_index(3);
uniform bool lod;
uniform float threshold;
varying flat vec3 tint;
void vertex(){
	float key=batch*4096.0+float(INSTANCE_ID);
	tint=fract(vec3(.1031,.11369,.13787)*mod(key,4093.)+vec3(.17,.48,.36)*floor(key/4093.));
	if(lod){
		float scale=max(length(MODEL_MATRIX[0].xyz),max(length(MODEL_MATRIX[1].xyz),length(MODEL_MATRIX[2].xyz)));
		float projected=.5*VIEWPORT_SIZE.y*abs(PROJECTION_MATRIX[1][1])*scale/max(.001,length(MODELVIEW_MATRIX[3].xyz));
		float level=dot(step(errors*projected,vec4(threshold)),vec4(1.));
		tint=level<.5?vec3(.04,.72,.34):level<1.5?vec3(.03,.44,1.):level<2.5?vec3(.9,.55,.03):level<3.5?vec3(.93,.08,.02):vec3(.71,.04,.93);
	}
}
void fragment(){ALBEDO=tint;}
"""
	debug_material.shader=shader
	debug_material.set_shader_parameter("lod",show_lod)
	debug_material.set_shader_parameter("threshold",get_viewport().mesh_lod_threshold)
	for n in campus.find_children("Batch*","GeometryInstance3D",true,false):bind_batch(n)
	get_tree().node_added.connect(bind_batch)

func bind_batch(n:Node):
	if not n is GeometryInstance3D or not str(n.name).begins_with("Batch") or not campus.is_ancestor_of(n):return
	if tracked.has(n) or n.cast_shadow==GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:return
	tracked[n]=n.material_override
	n.material_override=debug_material
	var e=thresholds.get(str(n.name),[1e12,1e12,1e12,1e12])
	n.set_instance_shader_parameter("errors",Vector4(e[0],e[1],e[2],e[3]))
	n.set_instance_shader_parameter("batch",float(str(n.name).trim_prefix("Batch")))

func restore():
	if get_tree().node_added.is_connected(bind_batch):get_tree().node_added.disconnect(bind_batch)
	for n in tracked:
		if is_instance_valid(n):
			n.set_instance_shader_parameter("errors",null)
			n.set_instance_shader_parameter("batch",null)
			n.material_override=tracked[n]
	tracked.clear()

func _exit_tree():
	restore()
