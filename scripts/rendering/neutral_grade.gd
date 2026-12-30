extends CompositorEffect
## Forward+ scene-linear finishing. The engine renders CanvasItems after this pass.
## Scratch belongs to the viewport, including resize/MSAA invalidation, not the campus.
const CONTEXT := &"bandori_optics"
const SNAPSHOT := &"resolved_hdr"
const USAGE := RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT

# Forward+ resolved HDR images do not necessarily support transfer-source operations.
# Snapshot in a compute pass so tile neighbours never read a concurrently modified pixel.
const COPY := """
#version 450
layout(local_size_x=8,local_size_y=8) in;
layout(rgba16f,set=0,binding=0) uniform restrict readonly image2D src;
layout(rgba16f,set=0,binding=1) uniform restrict writeonly image2D dst;
void main() {
	ivec2 p=ivec2(gl_GlobalInvocationID.xy);
	if(all(lessThan(p,imageSize(src)))) imageStore(dst,p,imageLoad(src,p));
}
"""

const FINISH := """
#version 450
layout(local_size_x=8,local_size_y=8) in;
layout(rgba16f,set=0,binding=0) uniform restrict writeonly image2D surface;
layout(set=0,binding=1) uniform sampler2D scene;
layout(set=0,binding=2) uniform sampler2D z_buffer;
layout(set=0,binding=3) uniform sampler2D velocity;
layout(std430,set=0,binding=4) readonly buffer Meter { vec4 value; } meter;
layout(push_constant, std430) uniform Params {
	vec4 grade;    // exposure, display exponent, Neutral enabled, shutter fraction
	vec4 finish;   // sharpening, vignette, flare, visible solar intensity
	vec4 sun;      // screen UV, projection scale, reversed-Z projection coefficient
	mat4 previous_from_current;
	vec4 diagnostic;
} pc;
shared float sun_visibility;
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

// The visible solar disc must reach the camera through both geometry and clouds.
// A small, angular, occlusion-tested footprint avoids flashing at window mullions.
float solar_visibility(vec2 size) {
	if(pc.finish.z*pc.finish.w<=0.) return 0.;
	vec2 uv=pc.sun.xy;
	vec2 footprint=max(vec2(1.),vec2(.0027*pc.sun.z*size.y))/size;
	vec2 border=min(uv,1.-uv);
	float fade=smoothstep(0.,.045,min(border.x*size.x/size.y,border.y));
	if(fade==0.) return 0.;
	float through=0.;
	for(int j=-1;j<=1;j++)
	for(int i=-1;i<=1;i++) {
		vec2 q=uv+footprint*vec2(i,j);
		if(textureLod(z_buffer,q,0.).x>1.e-7) continue;
		vec3 radiance=textureLod(scene,q,0.).rgb;
		through+=smoothstep(1.1,4.,max(radiance.r,radiance.g));
	}
	return fade*(through/9.)*pc.finish.z*pc.finish.w;
}

vec3 flare(vec2 uv,float aspect) {
	vec2 offset=(uv-.5)*vec2(aspect,1.);
	vec2 axis=(pc.sun.xy-.5)*vec2(aspect,1.);
	vec2 d=offset-axis;
	vec3 veil=vec3(1.,.78,.50)*(.28*exp(-22.*dot(d,d))+.045*exp(-3.*dot(d,d)));
	vec2 ghost=offset+.56*axis;
	vec2 pupil=offset-.34*axis;
	veil+=vec3(.47,.77,.92)*.053*exp(-135.*dot(ghost,ghost));
	veil+=vec3(1.,.58,.40)*.034*exp(-53.*abs(length(pupil)-.048));
	return veil*sun_visibility;
}

vec3 resolve_motion(ivec2 p,vec2 uv,vec2 size,vec3 center,out float blur) {
	blur=0.;
	if(pc.grade.w<=0.) return center;
	vec2 motion=texelFetch(velocity,p,0).xy;
	vec2 delta=motion*size;
	float speed=length(delta);
	// Reject TAA jitter, invalid G-buffer values, and discontinuous teleports.
	if(!(speed>1.25 && speed<.32*size.y)) return center;
	float z=texelFetch(z_buffer,p,0).x;
	if(z<1.e-7) return center;
	// Godot Forward+ stores previous UV minus current UV, with Vulkan Y down.
	// Reproject the static surface independently to identify object/deformation velocity.
	vec4 prev=pc.previous_from_current*vec4(uv*2.-1.,z,1.);
	if(prev.w<=0.) return center;
	vec2 camera_move=prev.xy/prev.w*.5+.5-uv;
	float relative=length((motion-camera_move)*size);
	float dynamic_weight=smoothstep(1.25,4.,relative);
	float h=clamp(size.y/1080.,.6,2.);
	float limit=h*mix(7.5,4.5,dynamic_weight);
	float extent=min(limit,speed*pc.grade.w*mix(1.,.80,dynamic_weight));
	blur=smoothstep(.9,2.9,extent);
	if(blur==0.) return center;
	vec2 trail=motion*(extent/speed);
	vec3 sum=center;
	float weight=1.;
	float denominator=z+pc.sun.w;
	for(int i=-3;i<=3;i++) {
		if(i==0) continue;
		vec2 q=uv+trail*(float(i)/6.);
		if(any(lessThan(q,vec2(0.))) || any(greaterThanEqual(q,vec2(1.)))) continue;
		ivec2 k=ivec2(q*size);
		// Reverse-Z is inverse-linear after adding the projection coefficient.
		float depth=texelFetch(z_buffer,k,0).x;
		float error=abs(depth-z)/max(1.e-7,denominator);
		float tap=1.-smoothstep(.009,.048,error);
		if(tap==0.) continue;
		vec2 other=texelFetch(velocity,k,0).xy;
		float residual=length((motion-other)*size)/max(1.,speed);
		tap*=1.-smoothstep(.09,.36,residual);
		tap*=1.-abs(float(i))*.082;
		// Use the depth-tested texel itself, avoiding bilinear bleed over a silhouette.
		sum+=texelFetch(scene,k,0).rgb*tap;
		weight+=tap;
	}
	return mix(center,sum/weight,blur);
}

vec3 sharpen(ivec2 p,ivec2 size,vec3 center,vec3 color,float gain) {
	if(gain<=0.) return color;
	vec3 e=texelFetch(scene,min(size-1,p+ivec2(1,0)),0).rgb;
	vec3 w=texelFetch(scene,max(ivec2(0),p-ivec2(1,0)),0).rgb;
	vec3 n=texelFetch(scene,min(size-1,p+ivec2(0,1)),0).rgb;
	vec3 s=texelFetch(scene,max(ivec2(0),p-ivec2(0,1)),0).rgb;
	vec3 detail=center-.25*(e+w+n+s);
	vec3 range=max(max(e,w),max(n,s))-min(min(e,w),min(n,s));
	vec3 cap=min(.13*range,.16*center+.004);
	return color+gain*clamp(detail,-cap,cap);
}

void main() {
	ivec2 size=imageSize(surface);
	ivec2 p=ivec2(gl_GlobalInvocationID.xy);
	if(gl_LocalInvocationIndex==0u) sun_visibility=solar_visibility(vec2(size));
	barrier();
	if(any(greaterThanEqual(p,size))) return;
	vec2 uv=(vec2(p)+.5)/vec2(size);
	if(pc.diagnostic.x>0.) {
		float z=texelFetch(z_buffer,p,0).r;
		float denom=max(z+pc.sun.w,1.e-10);
		float metres=pc.diagnostic.y/denom;
		float ulp=uintBitsToFloat(floatBitsToUint(z)+1u)-z;
		float step_um=1.e6*metres*ulp/denom;
		vec3 col=vec3(z);
		if(pc.diagnostic.x==2.) col=mix(vec3(.015,.12,.52),vec3(1.,.09,.01),clamp(log2(1.+step_um)/5.,0.,1.));
		if(pc.diagnostic.x==4.) {
			vec4 prev=pc.previous_from_current*vec4(uv*2.-1.,z,1.);
			vec2 expected=prev.xy/max(prev.w,1.e-6)*.5+.5-uv;
			vec2 motion=texelFetch(velocity,p,0).xy;
			col=vec3(smoothstep(0.75,5.,length((expected-motion)*vec2(size))),min(1.,length(motion*vec2(size))*.05),0.);
		}
		if(pc.diagnostic.x==3.) col=vec3(log2(1.+metres)/10.);
		imageStore(surface,p,vec4(z>0.?col:vec3(0.),1.));
		return;
	}
	vec4 hdr=texelFetch(scene,p,0);
	float blurred;
	vec3 color=resolve_motion(p,uv,vec2(size),hdr.rgb,blurred);
	color=sharpen(p,size,hdr.rgb,color,pc.finish.x*(1.-blurred));
	if(sun_visibility>0.) color+=flare(uv,float(size.x)/float(size.y));
	vec2 d=uv-.5;
	color*=1.-.56*pc.finish.y*smoothstep(.036,.58,dot(d,d));
	color=max(color,vec3(0.))*clamp(meter.value.x,.25,4.);
	if(pc.grade.z>.5) {
		color=from_log_lattice(color*pc.grade.x);
		color=adjust_gamma(max(color,vec3(0.)),pc.grade.y);
	}
	imageStore(surface,p,vec4(color,hdr.a));
}
"""
var _device: RenderingDevice
var _copy_shader: RID
var _finish_shader: RID
var _copy_pipeline: RID
var _finish_pipeline: RID
var _sampler: RID
var _meter: RID
var _unit_meter: RID
var _guard:=Mutex.new()
var _params:=PackedFloat32Array([1.,1.,1.,0.,0.,0.,0.,0.])
var diagnostic:=0:
	set(value):
		_guard.lock()
		diagnostic=value
		_guard.unlock()
var _logged_depth:=false
var _solar:=Vector3.UP
var _last_target: RID
var _last_size:=Vector2i.ZERO
var _last_pose:=Transform3D.IDENTITY
var _last_projection:=Projection.IDENTITY

func _init() -> void:
	effect_callback_type=EFFECT_CALLBACK_TYPE_POST_TRANSPARENT
	access_resolved_color=true
	access_resolved_depth=true
	if RenderingServer.get_rendering_device()!=null:
		RenderingServer.call_on_render_thread(_create)

func _compile(source:String) -> RID:
	var src:=RDShaderSource.new()
	src.source_compute=source
	var spirv:=_device.shader_compile_spirv_from_source(src)
	if not spirv.compile_error_compute.is_empty():
		push_error("Optics: "+spirv.compile_error_compute)
		return RID()
	return _device.shader_create_from_spirv(spirv)

func _create() -> void:
	_device=RenderingServer.get_rendering_device()
	if _device==null:return
	_copy_shader=_compile(COPY)
	_finish_shader=_compile(FINISH)
	if _copy_shader.is_valid() and _finish_shader.is_valid():
		_copy_pipeline=_device.compute_pipeline_create(_copy_shader)
		_finish_pipeline=_device.compute_pipeline_create(_finish_shader)
		var state:=RDSamplerState.new()
		state.repeat_u=RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
		state.repeat_v=RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
		_sampler=_device.sampler_create(state)
		_unit_meter=_device.storage_buffer_create(16,PackedFloat32Array([1.,1.,1.,1.]).to_byte_array())

# Borrowed from the automatic exposure pass, set/reset on the render thread.
func set_meter(rid:RID) -> void:
	_meter=rid

func set_grade(exposure:float, gamma:float) -> void:
	_guard.lock()
	_params[0]=maxf(0.,exposure)
	_params[1]=1./maxf(.05,gamma)
	_guard.unlock()

# Called on the main thread with the current weather/lighting configuration.
# Projection and pose are read from RenderData for each view, including photo captures.
func configure(settings:Dictionary, neutral:bool, _camera:Camera3D, sun_dir:Vector3, sun_power:float) -> void:
	var shutter:=clampf(settings.get("shutter",.2),0.,1.) if settings.get("motion_blur",true) else 0.
	var vectors:=shutter>0. or diagnostic==4
	if needs_motion_vectors!=vectors:needs_motion_vectors=vectors
	_guard.lock()
	_params[2]=1. if neutral else 0.
	_params[3]=shutter
	_params[4]=clampf(settings.get("sharpen",.2),0.,1.)
	_params[5]=clampf(settings.get("vignette",.1),0.,1.)
	_params[6]=clampf(settings.get("flare",.1),0.,1.)
	_params[7]=clampf(sun_power*.58,0.,1.)*smoothstep(.0,.095,sun_dir.y)
	_solar=sun_dir
	_guard.unlock()

func _uniform(binding:int, rid:RID, sampled:=false) -> RDUniform:
	var u:=RDUniform.new()
	u.binding=binding
	if sampled:
		u.uniform_type=RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
		u.add_id(_sampler)
	else:u.uniform_type=RenderingDevice.UNIFORM_TYPE_IMAGE
	u.add_id(rid)
	return u

func _snapshot(buffers:RenderSceneBuffersRD, size:Vector2i) -> void:
	if buffers.has_texture(CONTEXT,SNAPSHOT):
		if buffers.get_texture_slice_size(CONTEXT,SNAPSHOT,0)==size:return
		buffers.clear_context(CONTEXT)
	buffers.create_texture(CONTEXT,SNAPSHOT,RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT,
		USAGE,RenderingDevice.TEXTURE_SAMPLES_1,size,buffers.get_view_count(),1,false,false)

func _render_callback(stage:int, data:RenderData) -> void:
	if stage!=EFFECT_CALLBACK_TYPE_POST_TRANSPARENT or not _finish_pipeline.is_valid():return
	var buffers:=data.get_render_scene_buffers() as RenderSceneBuffersRD
	if not buffers:return
	var size:=buffers.get_internal_size()
	if size.x<1 or size.y<1:return
	_guard.lock()
	var values:=_params.duplicate()
	var solar:=_solar
	var inspect:=diagnostic
	_guard.unlock()
	if not inspect and not _meter.is_valid() and values[2]+values[3]+values[4]+values[5]+values[6]<=0.:return
	var scene:=data.get_render_scene_data()
	var pose:=scene.get_cam_transform()
	var proj:=scene.get_cam_projection()
	var id:=buffers.get_render_target()
	# Suppress motion on cuts, teleports, resolution changes and interleaved viewports.
	if id!=_last_target or size!=_last_size or pose.origin.distance_squared_to(_last_pose.origin)>9. \
		or _last_pose.basis.z.dot(pose.basis.z)<.80 or absf(proj.y.y-_last_projection.y.y)>.10:
		values[3]=0.
	var relative:=Projection(_last_pose.affine_inverse()*pose)
	var reprojection:=_last_projection*relative*proj.inverse()
	_last_pose=pose
	_last_target=id
	_last_projection=proj
	_last_size=size
	var ray:=pose.basis.inverse()*solar
	var disc:=proj*Vector4(ray.x,ray.y,ray.z,0.)
	var uv:=Vector2(disc.x,disc.y)*(.5/disc.w)+Vector2(.5,.5) if disc.w>.001 else -Vector2.ONE
	values.append_array([uv.x,uv.y,absf(proj.y.y),proj.z.z])
	for col in [reprojection.x,reprojection.y,reprojection.z,reprojection.w]:
		values.append_array([col.x,col.y,col.z,col.w])
	values.append_array([float(inspect),proj.w.z,0.,0.])
	_snapshot(buffers,size)
	var cols:=ceili(size.x/8.)
	var rows:=ceili(size.y/8.)
	for layer in buffers.get_view_count():
		var color:=buffers.get_color_layer(layer)
		var depth:=buffers.get_depth_layer(layer)
		if not color.is_valid() or not depth.is_valid():continue
		if not _logged_depth and OS.get_environment("ZTAG")!="":
			_logged_depth=true
			var raw:=buffers.get_depth_layer(layer,true) if buffers.get_msaa_3d()!=RenderingServer.VIEWPORT_MSAA_DISABLED else depth
			print("ATTACHMENT ",_device.texture_get_format(raw).format," R32=",RenderingDevice.DATA_FORMAT_R32_SFLOAT)
			print("DEPTH_PROBE ",_device.texture_get_format(depth).format," D32=",RenderingDevice.DATA_FORMAT_D32_SFLOAT," D32S8=",RenderingDevice.DATA_FORMAT_D32_SFLOAT_S8_UINT," ",proj)
		var motion:=buffers.get_velocity_layer(layer) if values[3]>0. or inspect==4 else RID()
		if not motion.is_valid():
			values[3]=0.
			motion=depth
		var scratch:=buffers.get_texture_slice(CONTEXT,SNAPSHOT,layer,0,1,1)
		var target:=_uniform(0,color)
		var read:=UniformSetCacheRD.get_cache(_copy_shader,0,[target,_uniform(1,scratch)])
		var meter:=RDUniform.new()
		meter.uniform_type=RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
		meter.binding=4
		meter.add_id(_meter if _meter.is_valid() else _unit_meter)
		var write:=UniformSetCacheRD.get_cache(_finish_shader,0,[target,_uniform(1,scratch,true),_uniform(2,depth,true),_uniform(3,motion,true),meter])
		var pc:=values.to_byte_array()
		var list:=_device.compute_list_begin()
		_device.compute_list_bind_compute_pipeline(list,_copy_pipeline)
		_device.compute_list_bind_uniform_set(list,read,0)
		_device.compute_list_dispatch(list,cols,rows,1)
		_device.compute_list_add_barrier(list)
		_device.compute_list_bind_compute_pipeline(list,_finish_pipeline)
		_device.compute_list_bind_uniform_set(list,write,0)
		_device.compute_list_set_push_constant(list,pc,pc.size())
		_device.compute_list_dispatch(list,cols,rows,1)
		_device.compute_list_end()

func _notification(what:int) -> void:
	if what==NOTIFICATION_PREDELETE and _device:
		for rid in [_copy_shader,_finish_shader,_sampler,_unit_meter]:
			if rid.is_valid():_device.free_rid(rid)
