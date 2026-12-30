// Input bitmap channels follow the Blender node's color space, independently of file extension.
uniform sampler2D pigment_map : source_color, hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D data_map : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D relief_map : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool use_bitmap = false;
uniform bool use_data = false;
uniform bool alpha_cut = false;
uniform float normal_power = 0.;
uniform vec3 pigment_add;
uniform vec3 pigment_mul;
uniform vec3 bounce_add;
uniform vec3 bounce_mul;
uniform vec3 surface_id;
// roughness, metal, specular IOR level and coat weight
uniform vec4 finish;

// Keep the anisotropic path cheap. Nearest reads the source level, while the
// isotropic path selects one trilinear footprint from the longer UV derivative.
vec4 bw_sample(sampler2D bitmap, vec2 uv) {
	if (bw_effects.w > 1.5) return texture(bitmap,uv);
	vec2 size = vec2(textureSize(bitmap,0));
	if (bw_effects.w < .5) {
		ivec2 p = ivec2(min(floor(fract(uv)*size),size-vec2(1.)));
		return texelFetch(bitmap,p,0);
	}
	vec2 dx = dFdx(uv)*size;
	vec2 dy = dFdy(uv)*size;
	float lod = .5*log2(max(1.,max(dot(dx,dx),dot(dy,dy))));
	return textureLod(bitmap,uv,lod);
}

vec4 bw_pixel(vec2 uv) {
	if (!use_bitmap) return vec4(1.);
	if (use_data) return bw_sample(data_map, uv);
	return bw_sample(pigment_map, uv);
}

vec3 bw_base(vec3 px) {
	return max(vec3(0.),pigment_add+pigment_mul*px);
}

vec3 bw_fill(vec3 px) {
	return max(vec3(0.),bounce_add+bounce_mul*px);
}
