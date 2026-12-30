// Opt-in micro-relief over the Blender pigments. The first normal retains its
// original UVs and MikkTSpace basis. This second slope lives in local metres,
// so an unwrapped wall, a batched handle and a moving door can share a layer.
uniform sampler2DArray finish_map : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 micro = vec4(0.);
varying vec3 micro_local;
varying vec3 micro_axis;

vec3 bw_metres(vec3 p, mat4 model) {
	return p*vec3(length(model[0].xyz),length(model[1].xyz),length(model[2].xyz));
}

vec2 bw_planar(vec3 p, vec3 a) {
	return (a.y>=max(a.x,a.z)) ? p.xz : ((a.x>a.z) ? p.zy : p.xy);
}

void bw_surface(vec4 rule, vec3 vertex, inout vec3 normal, inout vec3 base,
		inout float roughness, inout float specular, out float cavity, out float coat) {
	cavity=1.;
	coat=rule.z*bw_finish.y*bw_finish.w;
	// Compute screen derivatives in uniform control flow, before per-pixel culling.
	vec3 vx=dFdx(vertex);
	vec3 vy=dFdy(vertex);
	vec3 axis=abs(micro_axis);
	vec2 lx=bw_planar(dFdx(micro_local),axis);
	vec2 ly=bw_planar(dFdy(micro_local),axis);
	if (rule.x<.5 || bw_quality.w<.5 || bw_finish.x<.001 || bw_quality.x>.5) return;
	int id=int(rule.x)-1;
	float amount=rule.y*bw_finish.x;
	float reach=1.-smoothstep(5.,bw_quality.w>1.5 ? 20. : 11.,length(vertex));
	roughness=clamp(roughness+rule.w*amount,.065,.99);
	if (reach<.003) return;
	// Metres per tile. The layer order is shared with tools/render014/finish.py.
	float period=id==0 ? .85 : (id==1 ? .70 : (id==2 ? .55 : (id==3 ? .52 : (id==4 ? .65 : .76))));
	vec2 coord=bw_planar(micro_local,axis)/period;
	vec4 sample_d=textureGrad(finish_map,vec3(coord,float(id)),lx/period,ly/period);
	// Perturb the normal along the two planar axes projected onto the actual
	// surface. Use signed screen Jacobian to preserve orientation on both sides.
	vec3 r1=cross(vy,normal);
	vec3 r2=cross(normal,vx);
	float det=dot(vx,r1);
	vec2 slope=(sample_d.rg-.5)*.5;
	vec3 grad=(r1*dot(slope,lx)+r2*dot(slope,ly))*sign(det)/max(1.e-10,abs(det));
	float gain=amount*reach;
	normal=normalize(normal+grad*(gain/max(1.,length(grad)*8.)));
	float low=max(0.,.475-sample_d.a);
	float porous=(id==1 || id==5) ? 1. : .43;
	cavity=clamp(1.-low*.28*gain*porous,.83,1.);
	base*=1.+(sample_d.a-.5)*.132*gain*porous;
	roughness=clamp(roughness+(sample_d.b-.5)*.164*gain,.06,.995);
	specular=min(.92,specular+coat*.35*gain);
}
