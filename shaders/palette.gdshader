shader_type spatial;
render_mode cull_disabled, diffuse_lambert, specular_schlick_ggx;
#include "res://shaders/climate.gdshaderinc"
#include "res://shaders/roof.gdshaderinc"

// Pigment, ambient fill, GGX, ID, additional micro-relief profile.
// UV2.x is a discrete source slot, constant across each triangle.
uniform sampler2D pigment_table : filter_nearest, repeat_disable;
varying vec3 wp;
varying flat vec4 baked_pigment;
varying flat vec4 baked_bounce;
varying flat vec4 baked_finish;
varying flat vec4 surface_rule;
varying flat vec3 surface_id;
#include "res://shaders/breeze.gdshaderinc"
#include "res://shaders/finish.gdshaderinc"
void vertex() {
	micro_local=bw_metres(VERTEX,MODEL_MATRIX);
	micro_axis=NORMAL;
	wp=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	if(flex.z>.5 || bw_flags.w>bw_flags.z) {
		vec3 delta=bend(wp,VERTEX.y,0.);
		wp+=delta;
		VERTEX+=inverse(mat3(MODEL_MATRIX))*delta;
	}
	int index = int(round(UV2.x));
	baked_pigment = texelFetch(pigment_table,ivec2(index,0),0);
	baked_bounce = texelFetch(pigment_table,ivec2(index,1),0);
	baked_finish = texelFetch(pigment_table,ivec2(index,2),0);
	surface_id = texelFetch(pigment_table,ivec2(index,3),0).rgb;
	surface_rule = texelFetch(pigment_table,ivec2(index,4),0);
}
void fragment() {
	vec3 wn = normalize(mat3(INV_VIEW_MATRIX)*NORMAL);
	vec3 base=baked_pigment.rgb;
	vec3 fill=baked_bounce.rgb*bw_conditions.w;
	float rough=baked_finish.x;
	float spec=baked_finish.z;
	float cavity, coat;
	bw_surface(surface_rule,VERTEX,NORMAL,base,rough,spec,cavity,coat);
	bw_moisture(wp, wn, length(VERTEX), mat3(VIEW_MATRIX), base, fill, NORMAL, spec, rough);
	float mask=bw_shadow(wp);
	base*=mask;
	fill*=mask;
	ALBEDO=base;
	ROUGHNESS=rough;
	METALLIC=baked_finish.y;
	SPECULAR=spec*bw_finish.w;
	CLEARCOAT=max(coat,baked_finish.w*bw_finish.y*bw_finish.w);
	CLEARCOAT_ROUGHNESS=.24;
	vec4 shelter=bw_shelter(wp,wn);
	AO=cavity*bw_sky_response(shelter.a,baked_finish.y,rough,wn.y);
	RADIANCE=bw_local_radiance(wp,wn,CAMERA_POSITION_WORLD,baked_finish.y,rough,shelter);
	EMISSION=fill+base*shelter.rgb*(1.-baked_finish.y);
	int mode=int(bw_quality.x);
	if (mode!=0) {
		EMISSION=bw_inspect(mode,base,surface_id,wn,UV,-VERTEX.z,false);
		ALBEDO=vec3(0.);METALLIC=0.;SPECULAR=0.;CLEARCOAT=0.;
	}
}
