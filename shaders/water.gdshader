shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_lambert, specular_schlick_ggx;
#include "res://shaders/climate.gdshaderinc"
#include "res://shaders/roof.gdshaderinc"
#include "res://shaders/pigment.gdshaderinc"

uniform float opacity;
varying vec3 wp;
void vertex() { wp=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz; }
void fragment() {
	vec3 wn=normalize(mat3(INV_VIEW_MATRIX)*NORMAL);
	vec3 base=bw_base(bw_pixel(UV).rgb);
	vec3 ray=normalize(CAMERA_POSITION_WORLD-wp);
	vec2 xz=wp.xz;
	float t=bw_wind.z;
	float ripples=bw_exposure(wp)*bw_conditions.x;
	if (bw_quality.z > .5) {
		vec2 slope=vec2(
			sin(dot(xz,vec2(4.05,2.638))+t*1.51)+.32*sin(dot(xz,vec2(19.23,-12.39))-t*2.851),
			sin(dot(xz,vec2(-2.73,5.723))+t*1.28)+.26*sin(dot(xz,vec2(13.53,16.33))+t*3.083)
		)*.018;
		if (bw_quality.z>1.5 && ripples>.01) slope+=ripples*.19*bw_ring(xz*2.77,t*1.34);
		NORMAL=normalize(NORMAL+mat3(VIEW_MATRIX)*vec3(slope.x,0.,slope.y));
	}
	if (normal_power>.001 && bw_quality.z>0.) {
		NORMAL_MAP=bw_sample(relief_map, UV).rgb;
		NORMAL_MAP_DEPTH=normal_power;
	} else {
		NORMAL_MAP=vec3(.5,.5,1.);NORMAL_MAP_DEPTH=0.;
	}
	float edge=pow(clamp(1.-abs(dot(wn,ray)),0.,1.),4.);
	vec4 shelter=bw_shelter(wp,wn);
	float covered=bw_roof.z>.001?1.-bw_exposure(wp):0.;
	AO=shelter.a;
	RADIANCE=bw_local_radiance(wp,wn,CAMERA_POSITION_WORLD,0.,finish.x,shelter);
	// Longer paths through indoor pool water attenuate red before blue.
	ALBEDO=base*mix(vec3(1.),vec3(.19,.341,.479),covered);
	SPECULAR= bw_finish.w*(bw_quality.z>.5 ? mix(.64,.32,covered) : finish.z);
	ROUGHNESS=finish.x+.025*ripples;
	EMISSION=bw_fill(bw_pixel(UV).rgb)*bw_conditions.w;
	ALPHA=min(.965,mix(opacity,max(opacity,.808),covered)+.28*edge);
	int mode=int(bw_quality.x);
	if (mode!=0) {
		EMISSION=bw_inspect(mode,base,surface_id,wn,UV,-VERTEX.z,true);
		ALBEDO=vec3(0.);SPECULAR=0.; ALPHA=1.;
	}
}
