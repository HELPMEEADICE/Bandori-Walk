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
