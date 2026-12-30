// Shared values are uploaded once per frame. All colours in shaders are scene-linear.
// x rain, y water film, z puddles, w sky fill multiplier
global uniform vec4 bw_conditions;
// xz horizontal velocity, z animation clock in seconds, w terminal velocity
global uniform vec4 bw_wind;
// xyz direction towards sun, w light above horizon
global uniform vec4 bw_sun;
// x inspection mode, y glass, z water, w surface quality
global uniform vec4 bw_quality;
// x drops on windows, y night glazing, z cloud amount, w bitmap filtering
global uniform vec4 bw_effects;
// xz lower corner and size of roof grid in metres
global uniform vec4 bw_roof;
// rgb diffuse interreflection for covered faces, w residual sky contribution
global uniform vec4 bw_shade;
// x wind displacement x, y wind displacement z, z rain displacement, w atmospheric phase
global uniform vec4 bw_optics;

float bw_hash12(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float bw_noise2(vec2 p) {
	vec2 i = floor(p);
	vec2 t = fract(p);
	t = t*t*(3.0 - 2.0*t);
	return mix(
		mix(bw_hash12(i), bw_hash12(i + vec2(1., 0.)), t.x),
		mix(bw_hash12(i + vec2(0., 1.)), bw_hash12(i + vec2(1.)), t.x), t.y);
}

float bw_noise3(vec3 p) {
	vec3 i = floor(p);
	vec3 t = fract(p);
	t = t*t*(3.0 - 2.0*t);
	// Both cells sharing a lattice plane must hash the same coordinates bit-for-bit.
	// Derive each plane directly from its integer index, and offset corners first.
	vec2 a = vec2(29.23, 61.71)*i.z;
	vec2 b = vec2(29.23, 61.71)*(i.z+1.);
	vec2 x = i.xy+vec2(1.,0.);
	vec2 y = i.xy+vec2(0.,1.);
	vec2 xy = i.xy+vec2(1.);
	return mix(
		mix(mix(bw_hash12(i.xy+a), bw_hash12(x+a),t.x),
		    mix(bw_hash12(y+a), bw_hash12(xy+a),t.x),t.y),
		mix(mix(bw_hash12(i.xy+b), bw_hash12(x+b),t.x),
		    mix(bw_hash12(y+b), bw_hash12(xy+b),t.x),t.y), t.z);
}

float bw_smoother(float lo, float hi, float val) {
	float f = clamp((val-lo)/(hi-lo),0.,1.);
	return f*f*f*(f*(f*6.-15.)+10.);
}

vec3 bw_inspect(int mode, vec3 original, vec3 surface_id, vec3 wn, vec2 uv, float eye_depth, bool transparent) {
	if (mode == 2) return max(original, vec3(0.));
	if (mode == 3) return wn*0.5 + 0.5;
	if (mode == 4) return vec3(1.0 - exp(-eye_depth * 0.045));
	if (mode == 5) return surface_id;
	if (mode == 6) return vec3(fract(uv), 0.14 + 0.48 * mod(floor(uv.x)+floor(uv.y), 2.));
	if (mode == 12) return transparent ? vec3(0.04, 0.64, 0.93) : vec3(0.021, 0.029, 0.045);
	return original;
}
global uniform vec4 bw_front;
global uniform vec4 bw_storm;
global uniform vec4 bw_moon;
global uniform vec4 bw_reservoir;
global uniform vec4 bw_draft;
global uniform vec4 bw_sill;
global uniform vec4 bw_spill;
global uniform vec4 bw_curtain;
global uniform vec4 bw_step_a;
global uniform vec4 bw_step_b;
global uniform vec4 bw_flags;
global uniform vec4 bw_observer;

// Kilometre-scale forms compressed to campus scale. Keep CPU solar transmission
// and the shadow footprint on the same lattice as the base of the cumulus slab.
float bw_cell(vec2 p) {
	vec2 i=mod(p,251.);
	float v=mod(i.x*47.+i.y*113.+i.x*i.y*3.,251.);
	return mod(v*v+v*13.,251.)/251.;
}
float bw_weather(vec2 p) {
	vec2 i=floor(p), f=smoothstep(vec2(0.),vec2(1.),fract(p));
	return mix(mix(bw_cell(i),bw_cell(i+vec2(1.,0.)),f.x),
		mix(bw_cell(i+vec2(0.,1.)),bw_cell(i+1.),f.x),f.y);
}
float bw_bank(vec2 xz) {
	vec2 p=(xz-bw_front.xy)*.0083+vec2(13.36,41.58);
	return .69*bw_weather(p)+.31*bw_weather(p*2.63+vec2(bw_wind.z*.009,17.));
}
float bw_footprint(vec3 p) {
	if (bw_sun.y<=.015 || bw_front.w<.01 || bw_effects.z<.025) return 0.;
	vec2 q=p.xz+bw_sun.xz*(190.-p.y)/max(.085,bw_sun.y);
	float edge=.89-.72*bw_effects.z;
	return smoothstep(edge-.11,edge+.115,bw_bank(q))*bw_front.w*smoothstep(.015,.14,bw_sun.y);
}
float bw_shadow(vec3 p) {
	return 1.-.33*bw_footprint(p)*(1.-smoothstep(.69,.98,bw_effects.z));
}
float bw_gust(vec3 p) {
	vec2 w=normalize(bw_wind.xy+vec2(.00001));
	float travel=dot(p.xz,w)*.49-bw_wind.z*1.83;
	return .65+.31*sin(travel+.57*sin(.31*p.z))+.18*sin(travel*1.63+p.x*.34)+.19*bw_noise2(p.xz*.58-bw_wind.z*.74);
}
