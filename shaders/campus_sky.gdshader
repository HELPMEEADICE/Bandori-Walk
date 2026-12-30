shader_type sky;
render_mode disable_fog;
#include "res://shaders/climate.gdshaderinc"

uniform sampler2D cloud_map : hint_default_black, filter_linear_mipmap, repeat_enable;
uniform int profile;
uniform vec3 daylight;
uniform vec3 dusk;
uniform vec3 upper_night;
uniform vec3 sun_tint;
uniform float azimuth_shift;

uniform float brightness;
uniform float solar_disc;
uniform float shade;
uniform float mist;
uniform float sun_altitude;

vec3 sky_field(vec3 direction) {
	float az=atan(-direction.z,direction.x)+azimuth_shift;
	vec2 uv=vec2(.5-az/(2.*PI),.5-asin(clamp(direction.y,-1.,1.))/PI);
	uv.x+=bw_optics.w*.00046;
	return texture(cloud_map,uv).rgb;
}

float sky_grain(vec3 x){
	float n=bw_noise3(x);
	n=.6*n+.27*bw_noise3(x*2.01)+.13*bw_noise3(x*4.03);
	return .5+(n-.5)*.58;
}

void sky() {
	vec3 d=normalize(EYEDIR);
	float h=clamp(d.y,0.,1.);
	float visible=smoothstep(-.18,.001,d.y);
	float day=bw_sun.w;
	float light=smoothstep(-.268,.164,sun_altitude);
	vec3 color=vec3(0.);
	float amount=0.;
	float cloud=bw_effects.z;
	vec3 fr=sky_field(d);
	float cos_angle=clamp(dot(d,bw_sun.xyz),0.,1.);
	if (profile==0) {
		color=mix(vec3(1.24,1.88,2.19),vec3(.131,.927,2.12),clamp(h/.2,0.,1.));
		color=mix(color,vec3(.044,.495,1.81),clamp((h-.2)/.33,0.,1.));
		color=mix(color,vec3(.021,.097,.39),clamp((h-.53)/.47,0.,1.));
		color=mix(color,vec3(4.,4.35,4.38),fr.b*.46*smoothstep(0.,.15,cloud));
		amount=fr.r*smoothstep(0.,.15,cloud);
		color=mix(color,mix(vec3(.32,.73,1.3),vec3(4.,4.35,4.38),fr.g),amount);
	} else if (profile==1) {
		color=mix(vec3(.8308,.9301,.9473),vec3(.2232,.5647,.9216),bw_smoother(-.046,.232,h));
		color=mix(color,vec3(.0242,.1878,.5711),bw_smoother(.1,.715,h));
		vec3 loc=vec3(d.x,-d.z,d.y);
		loc.x+=bw_optics.w*.002;
		vec3 p=loc*vec3(1.,1.36,1.29);
		vec3 projected=loc*vec3(.83,1.42,.54)*.788/max(.026,h);
		float deck=.696*sky_grain(p*4.69)+.304*sky_grain(projected*.87);
		float detail=.745*deck+.255*sky_grain(p*21.86);
		float coverage=detail-(.676-.339*min(1.,cloud*2.447));
		amount=bw_smoother(-.019,.046,coverage)*bw_smoother(.0,.148,h)*smoothstep(0.,.15,cloud);
		color=mix(color,vec3(mix(.99,.635,bw_smoother(.488,.697,detail))),amount)*1.56;
	} else {
		float f = sqrt(clamp((h-.008)/.433,0.,1.));
		color=mix(vec3(.928,1.2752,1.31),vec3(.007,.4221,.8317),f);
		amount=smoothstep(.42,.984,fr.r)*smoothstep(0.,.15,cloud);
		float cirrus=clamp((fr.b-.24)/.52,0.,1.)*.137*smoothstep(0.,.15,cloud);
		color=mix(color,vec3(1.0813,1.38,1.38),cirrus);
		color=mix(color,mix(vec3(.3358,.7081,.8553),vec3(2.5),.04+.96*clamp((fr.g-.12)/.73,0.,1.)),amount)*1.5561;
	}
	// The clear sky retains the source pigments. Additional weather layers are independent of location.
	float sun_halo=pow(cos_angle,profile==0?93.:47.)*(profile==0?.58:.42);
	float sun_core=bw_smoother(.99974,.999935,cos_angle)*(1.-amount*.8)*5.;
	float twilight=1.-smoothstep(.04,.39,abs(sun_altitude-.038));
	vec3 evening=mix(dusk,vec3(.138,.236,.532),smoothstep(.0,.69,h));
	evening+=pow(cos_angle,7.)*vec3(1.3,.43,.12);
	color=mix(color*daylight,evening,twilight*.91);
	color+=sun_tint*(sun_core+sun_halo)*solar_disc;
	vec3 night=mix(vec3(.026,.048,.107),upper_night,smoothstep(0.,.64,h));
	float cloud_power=smoothstep(.17,.98,cloud);
	float bank=.5;
	if (cloud_power>.001) {
		vec2 uv=d.xz/max(.094,d.y+.18)*2.84+bw_optics.xy*.00132;
		bank=.68*bw_noise2(uv)+.24*bw_noise2(uv*3.76)+.08*bw_noise2(uv*11.4);
	}
	vec3 front=mix(vec3(.29,.376,.469),vec3(.88,.931,1.01),bank);
	front+=vec3(.077,.072,.064)*(1.-h);
	float threshold=mix(.74,-.5,cloud_power);
	float cover=cloud_power*smoothstep(threshold,threshold+.385,bank);
	color=mix(color,front*shade,cover);
	night+=mix(vec3(.005,.01,.029),vec3(.059,.082,.124),bank)*cover;
	// Stable stars on the upper hemisphere. No billboard or screenshot.
	if (day<.97 && h>.01) {
		vec2 st=d.xz/(.24+h)*137.;
		vec2 center = fract(st)-.5;
		float dots=bw_hash12(floor(st));
		night += smoothstep(.979,.998,dots)*(1.-smoothstep(.025,.169,length(center)))*smoothstep(.05,.5,h)*(1.-cloud)*.57;
		float disc=dot(d,-bw_sun.xyz);
		night+=vec3(.54,.69,.843)*(smoothstep(.99973,.99985,disc)+pow(max(0.,disc),117.)*.06)*(1.-cloud);
	}
	// Between astronomical and civil twilight the horizon retains blue skylight.
	float blue_hour=smoothstep(-.44,-.218,sun_altitude)*(1.-smoothstep(-.204,-.026,sun_altitude));
	night+=mix(vec3(.095,.175,.374),vec3(.003,.023,.093),smoothstep(.015,.58,h))*blue_hour;
	color=mix(night,color,light);
	color=mix(mix(vec3(.006,.011,.028),vec3(.15,.194,.29),day),color,visible);
	color=mix(color,mix(vec3(.033,.05,.105),vec3(.745,.839,.941),day),mist);
	vec3 radiance=max(vec3(.0002),color*brightness);
	// Decorrelate 8-bit display steps across long sky ramps. Keep the probe integrals clean.
	if (!AT_CUBEMAP_PASS) {
		float dither=bw_hash12(floor(SCREEN_UV*vec2(4096.,2304.)))-.5;
		radiance+=dither*(.00032+sqrt(radiance)*.0076);
	}
	COLOR=max(vec3(.0001),radiance);
}
