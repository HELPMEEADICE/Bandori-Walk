shader_type sky;
render_mode use_half_res_pass, disable_fog;
#include "res://shaders/climate.gdshaderinc"
uniform sampler3D vapor : filter_linear, repeat_enable;
uniform sampler3D airlight : filter_linear, repeat_enable;
uniform float altitude_slice;
uniform bool image_light;
uniform int profile;
uniform vec3 sun_tint;
uniform float brightness;
uniform float solar_disc;
uniform float mist;
uniform float moon_gain;
uniform float pollution;

float vapor_sample(vec3 p) {
	return textureLod(vapor,p,0.).r;
}

// x optical coverage, y illumination, z high ice. No latitude seam.
vec3 column(vec3 d, bool probe) {
	if(d.y<-.015) return vec3(0.);
	float cover=bw_effects.z;
	float storm=smoothstep(.52,1.,cover);
	vec3 eye=bw_observer.xyz;
	float inv=1./max(.085,d.y);
	vec2 p=eye.xz+d.xz*(190.-eye.y)*inv;
	float edge=.89-.72*cover;
	vec2 shear=vec2(-bw_front.y,bw_front.x);
	vec2 uv=(p-bw_front.xy)*.0083;
	vec2 high=(eye.xz+d.xz*460.*inv-1.47*bw_front.xy-.43*shear)*vec2(.002,.009);
	float ice=smoothstep(.46,.76,.66*bw_noise2(high)+.22*bw_noise2(high*3.4)+.12*bw_noise2(high*8.3));
	ice*=smoothstep(.0,.26,d.y)*(.24+cover*.43);
	float occ=0.;
	float lit=0.;
	if (probe || bw_front.z<1.5) {
		float bank=bw_bank(p)+.24*(bw_noise2(uv*6.4)-.5);
		if(bw_front.z>.5) bank+=.105*(bw_noise2(uv*15.)-.5);
		occ=smoothstep(edge-.068,edge+.086,bank);
		lit=clamp(.64+(bank-bw_bank(p+bw_sun.xz*18.))*1.69-.75*(bank-edge),.05,1.);
	} else {
		// Midpoint integration through an advected slab. Sunward density for
		// single scattering, early termination once the optical depth saturates.
		int count=bw_front.z>2.5?15:8;
		float thickness=mix(48.,108.,storm);
		float ds=thickness*min(inv,4.)/float(count);
		float trans=1.;
		for(int i=0;i<15;i++) {
			if(i>=count || trans<.018) break;
			float y=(float(i)+.5)/float(count);
			vec2 xz=p+d.xz*(y-.38)*thickness*inv;
			vec3 q=vec3(xz-bw_front.xy,thickness*y-bw_wind.z*.83)*.004;
			float deck=bw_bank(xz)-edge;
			float shape=smoothstep(.0,.17,y)*(1.-smoothstep(.37,1.,y));
			float bulb=vapor_sample(q);
			float detail=.32*(bulb-.49)+.137*(vapor_sample(q*3.17+vec3(0.,0.,bw_wind.z*.009))-.5);
			float density=smoothstep(-.071,.16,deck+detail-.29*(1.-shape))*shape;
			float depth=1.-exp(-density*ds*.105);
			float light=vapor_sample(q+bw_sun.xzy*.092);
			float sunward=clamp(.62+(bulb-light)*1.72+.51*y-.69*density,.02,1.);
			lit+=trans*depth*sunward;
			trans*=1.-depth;
		}
		occ=1.-trans;
		lit/=max(.001,occ);
	}
	vec2 lower=(eye.xz+d.xz*102.*inv-.66*bw_front.xy+.23*shear)*.013;
	float scud=smoothstep(.42,.79,.72*bw_noise2(lower)+.28*bw_noise2(lower*3.64))*storm;
	occ=mix(occ,1.,scud*.88);
	lit=mix(lit,.19,scud);
	return vec3(occ*smoothstep(.0,.143,d.y),lit,ice);
}

vec3 atmosphere(vec3 d,vec3 clouds,bool cube) {
	float h=max(0.,d.y);
	float alt=bw_sun.y;
	float day=smoothstep(-.215,.163,alt);
	float angle=clamp(dot(d,bw_sun.xyz),0.,1.);
	float gold=1.-smoothstep(.023,.315,abs(alt-.048));
	float dusk=gold*smoothstep(-.24,-.021,alt);
	float storm=smoothstep(.39,.99,bw_effects.z);
	vec3 top=profile==0?vec3(.028,.264,.91):(profile==1?vec3(.037,.232,.73):vec3(.013,.321,.79));
	vec3 middle=profile==0?vec3(.13,.81,1.97):vec3(.16,.63,1.28);
	vec3 horizon=profile==0?vec3(1.37,1.92,2.26):vec3(1.27,1.54,1.7);
	vec3 clear=mix(horizon,middle,smoothstep(-.04,.29,h));
	clear=mix(clear,top,smoothstep(.17,.83,h));
	vec3 evening=mix(vec3(1.69,.58,.25),vec3(.127,.15,.42),smoothstep(.0,.52,h));
	evening+=vec3(1.83,.52,.076)*pow(angle,8.);
	clear=mix(clear,evening,dusk);
	// Relative azimuth aligns all eight sunless HDRIs with the weather clock.
	if (image_light) {
		vec2 axis=normalize(bw_sun.xz+vec2(0.,.00001));
		float a=atan(dot(d.xz,vec2(axis.y,-axis.x)),dot(d.xz,axis)+.000001);
		float v=sqrt(asin(clamp(h,.0,1.))*(2./PI));
		vec3 scatter=textureLod(airlight,vec3(.5+a/TAU,clamp(v,.00521,.99479),altitude_slice),0.).rgb;
		clear=mix(clear,scatter,(cube?.71:.19)*smoothstep(-.095,.04,alt));
	}
	// Only the background contains a disc. Direct irradiance comes from Daylight.
	if(!cube) clear+=sun_tint*(pow(angle,36.)*.42+pow(angle,410.)*.83+smoothstep(.99981,.99994,angle)*10.)*solar_disc;
	vec3 night=mix(vec3(.006,.012,.043),vec3(.0017,.004,.022),h);
	night+=vec3(.085,.054,.063)*pollution*exp(-h*7.);
	night+=mix(vec3(.19,.33,.66),vec3(.004,.02,.116),smoothstep(.0,.55,h))*smoothstep(-.36,-.174,alt);
	if(day<.999 && h>.0) {
		vec2 st=d.xz/(.43+h)*239.;
		vec2 centre=fract(st)-.5;
		night+=vec3(.65,.8,1.)*smoothstep(.977,1.,bw_hash12(floor(st)))*(1.-smoothstep(.014,.192,length(centre)))*smoothstep(.1,.57,h);
		float disc=max(0.,dot(d,bw_moon.xyz));
		vec3 side=normalize(cross(bw_moon.xyz,vec3(0.,1.,0.)));
		vec2 xy=vec2(dot(d,side),dot(d,cross(side,bw_moon.xyz)))/.021;
		float phase=bw_moon.w*TAU;
		float sunward=xy.x*sin(phase)-sqrt(max(0.,1.-dot(xy,xy)))*cos(phase);
		float disk=(1.-smoothstep(.91,1.,length(xy)))*smoothstep(.998,.999,disc);
		night+=vec3(.88,.93,1.)*moon_gain*(disk*(.042+2.6*smoothstep(-.045,.045,sunward))+.073*(1.-cos(phase))*pow(disc,180.));
	}
	vec3 sky=mix(night,clear,day);
	sky=mix(sky,vec3(.51,.59,.72)*(.044+.86*day),storm*.86);
	float rim=(1.-clouds.x)*pow(angle,9.);
	vec3 body=mix(vec3(.47,.717,1.17),vec3(2.25,2.39,2.51),clouds.y);
	body=mix(body,mix(vec3(.235,.221,.42),vec3(2.36,.94,.372),clouds.y),dusk);
	body+=sun_tint*rim*(cube?1.15:3.6);
	body=mix(body,mix(vec3(.175,.218,.302),vec3(.69,.75,.84),clouds.y),storm);
	body=mix(vec3(.013,.023,.061)+pollution*vec3(.061,.043,.047)*exp(-h*3.),body,day);
	sky=mix(sky,body,clouds.z);
	sky=mix(sky,body,clouds.x);
	if(bw_storm.x>.0001){
		float az=atan(d.z,d.x);
		float jag=.074*(bw_noise2(vec2(h*25.,bw_storm.y))-.5)+.026*(bw_noise2(vec2(h*84.,bw_storm.y))-.5);
		float dx=abs(atan(sin(az-bw_storm.y+jag),cos(az-bw_storm.y+jag)));
		float bolt=exp(-dx*540.)*(1.-smoothstep(.27,.55,h));
		sky+=bw_storm.x*vec3(.64,.77,1.)*(.36+3.*exp(-dx*3.)+bolt*10.);
	}
	sky=mix(mix(vec3(.013,.02,.046),vec3(.19,.245,.31),day),sky,smoothstep(-.16,.01,d.y));
	return mix(sky,mix(vec3(.039,.05,.093),vec3(.73,.82,.93),day),mist)*brightness;
}
void sky(){
	vec3 dir=normalize(EYEDIR);
	if(AT_HALF_RES_PASS){
		COLOR=column(dir,AT_CUBEMAP_PASS);
		ALPHA=1.;
	} else {
		vec3 data=HALF_RES_COLOR.rgb;
		if(AT_CUBEMAP_PASS) data=column(dir,true);
		COLOR=max(vec3(.0001),atmosphere(dir,data,AT_CUBEMAP_PASS));
	}
}
