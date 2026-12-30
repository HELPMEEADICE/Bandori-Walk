shader_type spatial;
render_mode cull_disabled, diffuse_lambert, specular_schlick_ggx;
#include "res://shaders/climate.gdshaderinc"
#include "res://shaders/roof.gdshaderinc"
#include "res://shaders/pigment.gdshaderinc"

uniform int leaf_kind;
varying vec3 wp;
varying float crown_height;

void vertex() {
	wp = (MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	crown_height = clamp(UV2.y,0.,1.);
	// Only leaf materials are deformed. Stems, branch skins and trunk meshes remain anchored.
	vec2 wind = bw_wind.xy;
	float gust = .73+.27*sin(dot(wp.xz,vec2(.626,.387))+.84*bw_wind.z);
	float tip = sin(dot(wp,vec3(2.781,.831,1.643))+bw_wind.z*(2.284+.115*length(wind)));
	vec2 offset = (gust*.0075+tip*.0022)*wind*smoothstep(.04,.89,crown_height);
	float speed=length(offset);
	offset*=min(1.,.183/max(.0001,speed));
	vec3 delta=vec3(offset.x,tip*.008*min(1.,speed*13.),offset.y);
	POSITION = PROJECTION_MATRIX*MODELVIEW_MATRIX*vec4(VERTEX,1.) + PROJECTION_MATRIX*VIEW_MATRIX*vec4(delta,0.);
}

void fragment() {
	vec3 wn=normalize(mat3(INV_VIEW_MATRIX)*NORMAL);
	vec4 pix=bw_pixel(UV);
	vec3 base=bw_base(pix.rgb);
	vec3 fill=bw_fill(pix.rgb);
	if (leaf_kind==3) {
		// Tsuki.Canopy, two bands of world-space marks plus Generated Z and the sun-facing wash.
		vec3 loc=vec3(wp.x,-wp.z,wp.y)*vec3(1.12,1.,1.71);
		float wash=bw_noise3(loc*1.34);
		float stroke=bw_noise3(loc*10.3);
		if (bw_quality.w>1.5 && length(VERTEX)<68.) {
			wash=wash*.68+bw_noise3(loc*2.68)*.32;
			stroke=stroke*.59+bw_noise3(loc*20.6)*.28+bw_noise3(loc*41.2)*.13;
		}
		wash = .5 + (wash-.5)*.71;
		stroke = .5 + (stroke-.5)*.63;
		float combined=wash*.52+stroke;
		vec3 mottled = mix(vec3(.37,.69,.89),vec3(1.31,1.39,1.10),smoothstep(.62,.94,combined));
		base *= mottled;
		float tip_light = mix(.014,.193,clamp((crown_height-.18)/.76,0.,1.))+.092*smoothstep(.785,.844,combined);
		base += tip_light*vec3(.3968,.9047,.1912);
		base = mix(base,vec3(.0075,.0844,.147),.092);
		float facing=smoothstep(.446,.533,.132*dot(wn,bw_sun.xyz)+wash);
		float irradiance=smoothstep(.258,.96,.48*facing+.52*smoothstep(.24,.94,crown_height));
		base*=mix(vec3(.28,.48,1.19),vec3(1.096,1.13,.861),irradiance);
		float haze=.366*smoothstep(4.79,8.51,wp.y)*smoothstep(.435,.974,crown_height);
		base=mix(base*vec3(.534,.718,.973),vec3(.3467,.807,.6654),haze);
		base+=.115*smoothstep(.796,1.018,combined)*irradiance*vec3(.4564,.9473,.1912);
		fill=.195*mix(base,vec3(.0091,.0865,.1779),.26);
	}
	// Thin leaves scatter some back light. The curve is limited to the real sun-facing side.
	float thin=leaf_kind==3 ? .26 : (leaf_kind==1 ? .146 : 0.);
	float back=max(0.,-dot(wn,bw_sun.xyz))*bw_sun.w*(1.-bw_effects.z*.72);
	fill += thin*back*base*.42;
	float wet = bw_conditions.y>.001 ? bw_conditions.y*bw_exposure(wp) : 0.;
	base*=1.-.11*wet;
	ALBEDO=base;
	METALLIC=0.;
	ROUGHNESS=max(.035,finish.x-wet*.187);
	SPECULAR=finish.z;
	EMISSION=fill*bw_conditions.w;
	int mode=int(bw_quality.x);
	if(mode!=0) {
		EMISSION=bw_inspect(mode,base,surface_id,wn,UV,-VERTEX.z,false);
		ALBEDO=vec3(0.);SPECULAR=0.;
	}
}
