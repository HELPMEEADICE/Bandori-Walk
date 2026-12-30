shader_type spatial;
render_mode cull_disabled, diffuse_lambert, specular_schlick_ggx;
#include "res://shaders/climate.gdshaderinc"
#include "res://shaders/roof.gdshaderinc"
#include "res://shaders/pigment.gdshaderinc"
#include "res://shaders/finish.gdshaderinc"
#include "res://shaders/floor_reflections.gdshaderinc"

uniform sampler2D grain_map : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec2 grain_scale;
uniform vec4 grain;
uniform vec2 sill;
uniform float silver;
varying vec3 local_n;
varying vec3 wp;
varying vec3 panel;

// Hanasakigawa 099, source ramp "Silvers", nine control points with EASE interpolation.
vec3 turned(float f) {
	vec3 c = mix(vec3(.574,.613,.721),vec3(.942,1.,1.14),smoothstep(0.,.113,f));
	c = mix(c,vec3(.545,.57,.665),smoothstep(.113,.249,f));
	c = mix(c,vec3(1.169,1.177,1.21),smoothstep(.249,.46,f));
	c = mix(c,vec3(.833,.88,.933),smoothstep(.46,.632,f));
	c = mix(c,vec3(2.19,2.27,2.41),smoothstep(.632,.71,f));
	c = mix(c,vec3(1.1,1.14,1.23),smoothstep(.71,.775,f));
	c = mix(c,vec3(.376,.408,.493),smoothstep(.775,.943,f));
	return mix(c,vec3(.818,.945,1.051),smoothstep(.943,1.,f));
}

void vertex() {
	micro_local=bw_metres(VERTEX,MODEL_MATRIX);
	micro_axis=NORMAL;
	local_n=NORMAL;
	panel=VERTEX;
	wp=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
}
void fragment() {
	vec3 wn=normalize(mat3(INV_VIEW_MATRIX)*NORMAL);
	vec3 raw=bw_pixel(UV).rgb;
	vec3 base=bw_base(raw);
	vec3 fill=bw_fill(raw);
	vec2 grain_uv=vec2(UV.x,1.-UV.y)*grain_scale;
	grain_uv.y=1.-grain_uv.y;
	vec3 drh=bw_sample(grain_map,grain_uv).rgb;
	vec3 tint=vec3(mix(1.-grain.x,1.+grain.x,drh.r));
	if (sill.y>0.) {
		float height=panel.y;
		if (height>3.6) height=mod(wp.y-.15,3.6);
		tint*=mix(vec3(.827,.852,.891),vec3(1.093,1.097,1.132),clamp((height-sill.x)/(sill.y-sill.x),0.,1.));
	}
	if (silver>0.) tint*=mix(vec3(1.),turned(local_n.x*.5+.5),silver);
	float h = drh.b*grain.w;
	// Surface gradient in view space. Using derivatives keeps the original millimetre scale.
	if (bw_quality.w > .5) {
		vec3 dx = dFdx(VERTEX);
		vec3 dy = dFdy(VERTEX);
		vec3 r1 = cross(dy,NORMAL),r2=cross(NORMAL,dx);
		float det=dot(dx,r1);
		vec3 gradient = sign(det)*(dFdx(h)*r1 + dFdy(h)*r2)/max(abs(det),.000000001);
		NORMAL=normalize(NORMAL-gradient);
	}
	float rough=mix(grain.y,grain.z,drh.g);
	float spec=finish.z;
	float cavity, coat;
	bw_surface(micro,VERTEX,NORMAL,base,rough,spec,cavity,coat);
	float mask=bw_shadow(wp);
	base*=mask;
	fill*=mask;
	ALBEDO=base*tint;
	METALLIC=finish.y;
	ROUGHNESS=rough;
	SPECULAR=spec*bw_finish.w;
	ANISOTROPY=finish.y>.2 ? .31*min(1.,bw_finish.x) : 0.;
	ANISOTROPY_FLOW=vec2(1.,0.);
	CLEARCOAT=coat;
	CLEARCOAT_ROUGHNESS=.24;
	vec4 shelter=bw_shelter(wp,wn);
	AO=cavity*bw_sky_response(shelter.a,finish.y,rough,wn.y);
	RADIANCE=bw_local_radiance(wp,wn,CAMERA_POSITION_WORLD,finish.y,rough,shelter);
	// The corridor joinery and linoleum receive soft fill from both window walls.
	float bounce_factor=1.+.65*(1.-smoothstep(.4,.68,finish.x))*(1.-finish.y);
	EMISSION=fill*tint*bw_conditions.w+ALBEDO*shelter.rgb*(1.-finish.y)*bounce_factor;
	EMISSION+=bw_fixture_reflection(wp,wn,normalize(CAMERA_POSITION_WORLD-wp),rough);
	int mode=int(bw_quality.x);
	if (mode!=0) {
		EMISSION=bw_inspect(mode,ALBEDO,surface_id,wn,UV,-VERTEX.z,false);
		ALBEDO=vec3(0.);METALLIC=0.;SPECULAR=0.;CLEARCOAT=0.;
	}
}
