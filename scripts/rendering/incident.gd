extends CompositorEffect
## One 16x16 group meters 1024 samples in linear light. The exposure stays on the
## rendering device and is shared with the final pass. Contact rays use metres.
const SHADER:="""
#version 450
layout(local_size_x=16,local_size_y=16) in;
layout(rgba16f,set=0,binding=0) uniform restrict image2D pixels;
layout(set=0,binding=1) uniform sampler2D depth_tex;
layout(std430,set=0,binding=2) buffer Exposure { vec4 value; } meter;
layout(push_constant,std430) uniform Params {
	vec4 proj; // diagonal xy, reversed depth coefficients
	vec4 ray;  // light towards source, contact strength
	vec4 ambient;
	vec4 ctl;  // dispatch mode, dt * speed, enable metering, daylight
} p;
shared vec2 sums[256];

void adapt(ivec2 size) {
	uint id=gl_LocalInvocationIndex;
	vec2 total=vec2(0.);
	for(int j=0;j<4;j++) {
		vec2 uv=(vec2(gl_LocalInvocationID.xy)+vec2(j%2,j/2)*16.+.5)/32.;
		ivec2 at=ivec2(uv*size);
		vec3 col=imageLoad(pixels,at).rgb;
		float lum=clamp(dot(col,vec3(.2126,.7152,.0722)),.009,2.5);
		float weight=exp(-6.*dot(uv-.5,uv-.5))*(texelFetch(depth_tex,at,0).x>1e-7?1.:.13);
		total+=vec2(log2(lum),1.)*weight;
	}
	sums[id]=total;
	barrier();
	for(uint n=128;n>0;n>>=1) {
		if(id<n) sums[id]+=sums[id+n];
		barrier();
	}
	if(id==0) {
		float mean=exp2(sums[0].x/sums[0].y);
		// Limited adaptation preserves the distinction between a night sky and noon.
		float key=mix(.048,.318,p.ctl.w);
		float target=clamp(pow(key/mean,.21),.965,1.36);
		float speed=p.ctl.y*(target>meter.value.x?1.:1.8);
		float gain=mix(meter.value.x,target,1.-exp(-speed));
		// Median of the visible centre handles small props with simplified colliders.
		float samples[9];
		for(int i=0;i<9;i++){
			ivec2 k=size/2+ivec2(i%3-1,i/3-1);
			float item=texelFetch(depth_tex,k,0).x;
			int n=i;
			while(n>0 && samples[n-1]>item){samples[n]=samples[n-1];n--;}
			samples[n]=item;
		}
		float focus=p.proj.w/max(1.e-7,samples[4]+p.proj.z);
		meter.value=vec4(p.ctl.z>.5?gain:1.,mean,target,clamp(focus,.1,250.));
	}
}
float linear_depth(float z){return p.proj.w/max(1.e-7,z+p.proj.z);}
vec3 point_at(ivec2 k,ivec2 size) {
	k=clamp(k,ivec2(0),size-1);
	float z=linear_depth(texelFetch(depth_tex,k,0).x);
	return vec3(((vec2(k)+.5)/size*2.-1.)/p.proj.xy,-1.)*z;
}
// Sample opposite depth derivatives so a silhouette on one side cannot turn
// the normal towards the camera. A fixed spiral keeps stationary edges stable.
float near_occlusion(ivec2 k,ivec2 size,vec3 v) {
	vec3 a=point_at(k+ivec2(1,0),size)-v,b=v-point_at(k-ivec2(1,0),size);
	vec3 c=point_at(k+ivec2(0,1),size)-v,d=v-point_at(k-ivec2(0,1),size);
	vec3 n=cross(abs(a.z)<abs(b.z)?a:b,abs(c.z)<abs(d.z)?c:d);
	n*=sign(n.z)/max(length(n),1e-10);
	float radius=clamp(.22*abs(p.proj.y)*size.y/(-v.z),3.,48.);
	float sum=0.;
	vec2 dir=vec2(.931,.365);
	for(int j=0;j<16;j++) {
		vec2 r=dir*(1.+radius*(float(j)+.25)/16.);
		vec3 diff=point_at(k+ivec2(round(r)),size)-v;
		float len=length(diff);
		float facing=max(0.,dot(diff,n)/max(.001,len)-.095);
		sum+=facing*(1.-smoothstep(.055,.5,len));
		dir=mat2(-.73737,.67549,-.67549,-.73737)*dir;
	}
	return min(.48,sum*.114)*p.ambient.x;
}
void main() {
	ivec2 size=imageSize(pixels);
	if(p.ctl.x==0.) {adapt(size);return;}
	ivec2 at=ivec2(gl_GlobalInvocationID.xy);
	if(any(greaterThanEqual(at,size))) return;
	float z=linear_depth(texelFetch(depth_tex,at,0).x);
	if(z>18. || z<.07) return;
	vec2 uv=(vec2(at)+.5)/vec2(size);
	vec3 pos=vec3((uv*2.-1.)/p.proj.xy,-1.)*z;
	float hit=0.;
	// A short, thickness-bounded trace. Ignore the originating texel and large
	// depth jumps. Subtle cool shadows rather than a second black AO layer.
	if (p.ray.w>0.) for(int i=1;i<=8;i++){
		float t=float(i)*(.009+.0016*z);
		vec3 sample_pos=pos+p.ray.xyz*t;
		vec2 q=sample_pos.xy*p.proj.xy/(-sample_pos.z)*.5+.5;
		if(any(lessThan(q,vec2(0.))) || any(greaterThanEqual(q,vec2(1.)))) break;
		ivec2 k=ivec2(q*size);
		if(all(equal(k,at)))continue;
		float gap=-sample_pos.z-linear_depth(texelFetch(depth_tex,k,0).x);
		float bias=.004+z*.0016+.14*t;
		float blocker=smoothstep(bias,2.*bias,gap)*(1.-smoothstep(.043,.094,gap));
		hit=max(hit,blocker*(1.-float(i)*.093));
	}
	vec4 col=imageLoad(pixels,at);
	float occ=p.ambient.x>.001?near_occlusion(at,size,pos):0.;
	float fade=1.-smoothstep(8.,18.,z);
	col.rgb*=1.-(vec3(.22,.18,.11)*p.ray.w*hit+vec3(.92,.87,.73)*occ)*fade;
	imageStore(pixels,at,col);
}
"""
var lens
var rd:RenderingDevice
var shader:RID
var pipeline:RID
var sampler:RID
var state:RID
var _lock:=Mutex.new()
var _sun:=Vector3.UP
var _options:=Vector4.ZERO
var _ambient:=0.
var _last:=0
var _request_focus:=false
var _focus_distance:=0.
var _last_sample:=0

func sample_focus(active:bool) -> float:
	_lock.lock()
	_request_focus=active
	var result:=_focus_distance if active and Time.get_ticks_msec()-_last_sample<240 else 0.
	if not active:_focus_distance=0.
	_lock.unlock()
	return result

func _receive_focus(bytes:PackedByteArray) -> void:
	if bytes.size()<16:return
	_lock.lock()
	_focus_distance=bytes.decode_float(12)
	_last_sample=Time.get_ticks_msec()
	_lock.unlock()

func _init(target) -> void:
	lens=target
	effect_callback_type=EFFECT_CALLBACK_TYPE_PRE_TRANSPARENT
	access_resolved_color=true
	access_resolved_depth=true
	RenderingServer.call_on_render_thread(_create)

func _create() -> void:
	rd=RenderingServer.get_rendering_device()
	if not rd:return
	var src:=RDShaderSource.new()
	src.source_compute=SHADER
	var spv:=rd.shader_compile_spirv_from_source(src)
	if not spv.compile_error_compute.is_empty():
		push_error(spv.compile_error_compute)
		return
	shader=rd.shader_create_from_spirv(spv)
	pipeline=rd.compute_pipeline_create(shader)
	sampler=rd.sampler_create(RDSamplerState.new())
	state=rd.storage_buffer_create(16,PackedFloat32Array([1.,.18,1.,1.]).to_byte_array())
	lens.set_meter(state)

func configure(config:Dictionary,sun:Vector3,power:float,day:float) -> void:
	_lock.lock()
	_sun=sun
	_ambient=float(config.ao_strength)*.58 if config.ssao and config.contact else 0.
	_options=Vector4(clampf(power*.72,0.,1.) if config.contact and config.shadows else 0.,config.meter_speed,float(config.auto_exposure),day)
	_lock.unlock()

func _render_callback(stage:int,data:RenderData) -> void:
	if stage!=effect_callback_type or not pipeline.is_valid():return
	var b:=data.get_render_scene_buffers() as RenderSceneBuffersRD
	if not b:return
	var color:=b.get_color_layer(0)
	var depth:=b.get_depth_layer(0)
	if not color.is_valid() or not depth.is_valid():return
	var size:=b.get_internal_size()
	var scene:=data.get_render_scene_data()
	var proj:=scene.get_cam_projection()
	_lock.lock()
	var ray:=scene.get_cam_transform().basis.inverse()*_sun
	var cfg:=_options
	var ao:=_ambient
	var focus:=_request_focus
	_request_focus=false
	_lock.unlock()
	var now:=Time.get_ticks_usec()
	var dt:=minf(.08,(now-_last)*.000001)
	_last=now
	var u:=RDUniform.new()
	u.uniform_type=RenderingDevice.UNIFORM_TYPE_IMAGE
	u.add_id(color)
	var d:=RDUniform.new()
	d.uniform_type=RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
	d.binding=1
	d.add_id(sampler)
	d.add_id(depth)
	var m:=RDUniform.new()
	m.uniform_type=RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
	m.binding=2
	m.add_id(state)
	var group:=UniformSetCacheRD.get_cache(shader,0,[u,d,m])
	var list:=rd.compute_list_begin()
	rd.compute_list_bind_compute_pipeline(list,pipeline)
	rd.compute_list_bind_uniform_set(list,group,0)
	for mode in (2 if cfg.x+ao>.001 else 1):
		if mode:rd.compute_list_add_barrier(list)
		var pc:=PackedFloat32Array([proj.x.x,proj.y.y,proj.z.z,proj.w.z,ray.x,ray.y,ray.z,cfg.x,ao,0.,0.,0.,mode,dt*cfg.y,cfg.z,cfg.w]).to_byte_array()
		rd.compute_list_set_push_constant(list,pc,pc.size())
		rd.compute_list_dispatch(list,ceili(size.x/16.) if mode else 1,ceili(size.y/16.) if mode else 1,1)
	rd.compute_list_end()
	if focus:rd.buffer_get_data_async(state,_receive_focus)

func _notification(what:int) -> void:
	if what==NOTIFICATION_PREDELETE and rd:
		for rid in [shader,sampler,state]:
			if rid.is_valid():rd.free_rid(rid)
