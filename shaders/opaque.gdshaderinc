// Included from surface and detail. The cel-paint highlights are local to the original surfaces.
uniform vec3 bounced_color;
uniform int bounced_region = 0;
uniform bool lamp = false;
#include "res://shaders/electric.gdshaderinc"
uniform bool mapped_tube=false;
uniform bool split_lamp=false;
uniform float lamp_gain = 1.;
#ifdef BW_DETAIL
uniform int detail_kind = 0;
#endif
varying vec3 wp;
varying vec3 local_ray;

#include "res://shaders/breeze.gdshaderinc"
#include "res://shaders/finish.gdshaderinc"
#include "res://shaders/floor_reflections.gdshaderinc"
void vertex() {
	if(flex.z<-.5 && VERTEX.z<-.026 && VERTEX.y>.04 && VERTEX.y<.065) {
		vec2 pin=vec2(weave.x,.053);
		float c=cos(weave.y), s=sin(weave.y);
		mat2 turn=mat2(vec2(c,s),vec2(-s,c));
		VERTEX.xy=pin+turn*(VERTEX.xy-pin);
		NORMAL.xy=turn*NORMAL.xy;
	}
	if(flex.z>2.5) VERTEX=pleat(VERTEX,flex.w>.5?INSTANCE_CUSTOM:weave);
	micro_local=bw_metres(VERTEX,MODEL_MATRIX);
	micro_axis=NORMAL;
	wp = (MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	if(flex.z>.5 || bw_flags.w>bw_flags.z) {
		vec3 delta=bend(wp,VERTEX.y,0.);
		wp+=delta;
		VERTEX+=inverse(mat3(MODEL_MATRIX))*delta;
	}
	local_ray=transpose(mat3(MODEL_MATRIX))*(CAMERA_POSITION_WORLD-wp);
}

void fragment() {
	vec4 pixel = bw_pixel(UV);
	if (alpha_cut && pixel.a < .48) { discard; }
	vec3 wn = normalize(mat3(INV_VIEW_MATRIX)*NORMAL);
	vec3 base = bw_base(pixel.rgb);
	vec3 fill = bw_fill(pixel.rgb);
	float rough = finish.x;
	float spec = finish.z;
	int inspect_mode = int(bw_quality.x);
	vec3 camera_ray = normalize(CAMERA_POSITION_WORLD-wp);
	#ifdef BW_DETAIL
	if (detail_kind == 1) {
		// Tsuki.Burnished. The authored cylindrical gate bell catches a narrow golden reflection.
		float h = dot(reflect(camera_ray,wn),vec3(-.84,0.,-.542));
		vec3 alloy = mix(vec3(.4851,.227,.0356),vec3(1.,.7835,.1912),smoothstep(.896,.988,h));
		base = alloy + mix(.03,1.,clamp((h-.977)/.02,0.,1.))*vec3(4.9,4.5575,2.5829);
		fill = base*.117;
	} else if (detail_kind == 2) {
		vec2 coord = vec2(UV.x,1.-UV.y)*vec2(174.,56.724);
		float stroke = .66*bw_noise2(coord)+.34*bw_noise2(coord*2.12);
		vec3 tone = mix(vec3(.755,.926,.773),vec3(1.26,1.076,1.209),smoothstep(.31,.69,stroke));
		base *= mix(vec3(1.),tone,.674);
		fill = mix(base*vec3(.61,.944,1.3),vec3(.522,.237,.66),.696)*.08384;
	} else {
		vec2 uv = vec2(UV.x,1.-UV.y)*6.57;
		float clay = .396*bw_noise2(uv)+.274*bw_noise2(uv*2.)+.189*bw_noise2(uv*4.)+.141*bw_noise2(uv*8.);
		vec3 ox = mix(vec3(.722,.74,.829),vec3(1.25,1.204,1.121),clamp((clay-.31)/.382,0.,1.));
		base *= mix(vec3(1.),ox,.823);
		fill *= mix(vec3(1.),ox,.823);
	}
	#endif
	if (bounced_region > 0) {
		float incoming = mix(1.,.11,smoothstep(20.32,24.70,wp.x))*smoothstep(33.18,33.73,-wp.z);
		incoming *= mix(1.,.062,smoothstep(8.22,9.37,wp.y));
		if (bounced_region==2) incoming *= smoothstep(-.018,.18,-normalize(local_ray).z);
		fill += bounced_color*incoming;
	} else {
		fill += bounced_color;
	}
	vec2 electricity=bw_power(wp);
	float drive=split_lamp ? electricity.x : lamp_gain;
	fill *= lamp ? drive : bw_conditions.w;
	if(mapped_tube) fill=base*electricity.x*1.35;

	if (normal_power > 0. && bw_quality.w > .5) {
		NORMAL_MAP = bw_sample(relief_map, UV).rgb;
		NORMAL_MAP_DEPTH = normal_power;
	} else {
		NORMAL_MAP = vec3(.5,.5,1.);
		NORMAL_MAP_DEPTH = 0.;
	}
	float cavity, coat;
	bw_surface(micro,VERTEX,NORMAL,base,rough,spec,cavity,coat);
	if (!lamp) bw_moisture(wp, wn, length(VERTEX), mat3(VIEW_MATRIX), base, fill, NORMAL, spec, rough);
	if(soil_kind==4) {
		float wave=bw_gust(wp)-.73;
		base*=1.+.23*wave*smoothstep(.1,6.,length(bw_wind.xy));
	}
	float mask=lamp?1.:bw_shadow(wp);
	base*=mask;
	fill*=mask;
	if(bw_spill.w>.001 && wn.y>.7) {
		vec3 dv=(wp-bw_spill.xyz)*vec3(1.,9.,1.);
		vec3 ds=(wp-bw_sill.xyz)*vec3(1.,5.,1.);
		float patch=min(length(dv),length(ds)*1.7)+.05*sin(wp.x*33.)*sin(wp.z*22.);
		float film=bw_spill.w*(1.-smoothstep(.09,.16+.44*bw_spill.w,patch));
		base*=1.-film*.29;
		rough=mix(rough,.115,film);
	}
	fill*=1.-.37*bw_curtain.w*(1.-smoothstep(.4,3.8,distance(wp,bw_curtain.xyz)));
	ALBEDO=base;
	METALLIC=finish.y;
	SPECULAR=spec*bw_finish.w;
	ROUGHNESS=rough;
	vec4 shelter=bw_shelter(wp,wn);
	AO=cavity*bw_sky_response(shelter.a,finish.y,rough,wn.y);
	RADIANCE=bw_local_radiance(wp,wn,CAMERA_POSITION_WORLD,finish.y,rough,shelter);
	EMISSION=fill+base*shelter.rgb*(1.-finish.y);
	if(!lamp && shelter.a<.999) {
		EMISSION+=base*electricity.y*vec3(.029,.026,.021)*smoothstep(.0,.55,1.-shelter.a);
	}
	EMISSION+=bw_fixture_reflection(wp,wn,camera_ray,rough);
	CLEARCOAT=max(coat,finish.w*bw_finish.y*bw_finish.w);
	CLEARCOAT_ROUGHNESS=.208;
	if (inspect_mode!=0) {
		EMISSION=bw_inspect(inspect_mode,base,surface_id,wn,UV,-VERTEX.z,false);
		ALBEDO=vec3(0.);METALLIC=0.;SPECULAR=0.;CLEARCOAT=0.;
	}
}
