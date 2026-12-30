extends CompositorEffect
## Scene-linear Khronos PBR Neutral before display transfer. This is a real HDR pass,
## not a screen overlay. No texture readback and no image-based camera matching.
const KERNEL: String = """
#version 450
layout(local_size_x=8,local_size_y=8,local_size_z=1) in;
layout(rgba16f,set=0,binding=0) uniform restrict image2D surface;
layout(push_constant, std430) uniform Grading { vec4 gains; } grade;

vec3 neutral(vec3 v) {
	float low=min(min(v.r,v.g),v.b);
	float lift=low < .08 ? low - 6.25*low*low : .04;
	vec3 x=max(vec3(0.),v-lift);
	float top=max(max(x.r,x.g),x.b);
	if (top <= .76) return x;
	float compressed=1.-(.24*.24)/(top-.52);
	float retention=1./(1.+.15*(top-compressed));
	return mix(vec3(compressed),x*(compressed/top),retention);
}

// Reconstruct Blender's installed Neutral OCIO log lattice procedurally. The
// four tetrahedron corners are evaluated analytically, no external LUT asset.
vec3 from_log_lattice(vec3 rgb) {
	const float step_log = 19./56.;
	vec3 index = min(vec3(56.),(log2(max(rgb,vec3(1./512.)))+9.)/step_log);
	vec3 corner = exp2(floor(index)*step_log-9.);
	vec3 f = fract(index);
	vec3 forward = step(f.yzx,f);
	vec3 backward = 1.-forward.zxy;
	vec3 high = forward*backward;
	vec3 low = (1.-forward)*(1.-backward);
	float top = max(f.r,max(f.g,f.b));
	float bottom = min(f.r,min(f.g,f.b));
	float middle = dot(f,vec3(1.))-top-bottom;
	vec3 c0 = neutral(corner);
	vec3 c1 = neutral(corner*mix(vec3(1.),vec3(exp2(step_log)),high));
	vec3 c2 = neutral(corner*mix(vec3(exp2(step_log)),vec3(1.),low));
	vec3 c3 = neutral(corner*exp2(step_log));
	return c0*(1.-top)+c1*(top-middle)+c2*(middle-bottom)+c3*bottom;
}

// Blender's view gamma follows the sRGB transfer. Return the result to linear
// so that the viewport's own display transfer is applied exactly once.
vec3 adjust_gamma(vec3 linear,float exponent) {
	if (abs(exponent-1.)<.00001) return linear;
	vec3 srgb=mix(12.92*linear,1.055*pow(linear,vec3(1./2.4))-.055,step(.0031308,linear));
	srgb=pow(max(vec3(0.),srgb),vec3(exponent));
	return mix(srgb/12.92,pow((srgb+.055)/1.055,vec3(2.4)),step(.04045,srgb));
}

void main(){
	ivec2 pixel=ivec2(gl_GlobalInvocationID.xy);
	if (any(greaterThanEqual(pixel,imageSize(surface))))return;
	vec4 hdr=imageLoad(surface,pixel);
	vec3 x=from_log_lattice(hdr.rgb*grade.gains.x);
	x=adjust_gamma(max(vec3(0.),x),grade.gains.y);
	imageStore(surface,pixel,vec4(x,hdr.a));
}
"""
var _device: RenderingDevice
var _shader: RID
var _pipeline: RID
var _guard:=Mutex.new()
var _params:=PackedFloat32Array([1.,1.,0.,0.])

func _init() -> void:
	effect_callback_type=EFFECT_CALLBACK_TYPE_POST_TRANSPARENT
	access_resolved_color=true
	if RenderingServer.get_rendering_device()!=null:
		RenderingServer.call_on_render_thread(_create)

func _create() -> void:
	_device=RenderingServer.get_rendering_device()
	if _device==null:return
	var src:=RDShaderSource.new()
	src.source_compute=KERNEL
	var spirv:=_device.shader_compile_spirv_from_source(src)
	if not spirv.compile_error_compute.is_empty():
		push_error("Neutral grade: "+spirv.compile_error_compute)
		return
	_shader=_device.shader_create_from_spirv(spirv)
	if _shader.is_valid():
		_pipeline=_device.compute_pipeline_create(_shader)

func set_grade(exposure: float, gamma: float) -> void:
	_guard.lock()
	_params[0]=exposure
	_params[1]=1./maxf(.05,gamma)
	_guard.unlock()

func _render_callback(stage: int, data: RenderData) -> void:
	if stage!=EFFECT_CALLBACK_TYPE_POST_TRANSPARENT or not _pipeline.is_valid():
		return
	var buffers:=data.get_render_scene_buffers() as RenderSceneBuffersRD
	if not buffers:return
	var size:=buffers.get_internal_size()
	if size.x<1 or size.y<1:return
	_guard.lock()
	var pc:=_params.to_byte_array()
	_guard.unlock()
	for layer in buffers.get_view_count():
		var color:=buffers.get_color_layer(layer)
		if not color.is_valid():continue
		var target:=RDUniform.new()
		target.uniform_type=RenderingDevice.UNIFORM_TYPE_IMAGE
		target.binding=0
		target.add_id(color)
		var set_id:=UniformSetCacheRD.get_cache(_shader,0,[target])
		var list:=_device.compute_list_begin()
		_device.compute_list_bind_compute_pipeline(list,_pipeline)
		_device.compute_list_bind_uniform_set(list,set_id,0)
		_device.compute_list_set_push_constant(list,pc,pc.size())
		_device.compute_list_dispatch(list,ceili(size.x/8.),ceili(size.y/8.),1)
		_device.compute_list_end()

func _notification(what: int) -> void:
	if what==NOTIFICATION_PREDELETE and _device and _shader.is_valid():
		_device.free_rid(_shader)
		_shader=RID()
		_pipeline=RID()
