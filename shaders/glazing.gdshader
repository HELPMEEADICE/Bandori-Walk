shader_type spatial;
// Thin solid panes: transparent surfaces do not claim depth or screen-space refraction.
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_lambert, specular_schlick_ggx;
#include "res://shaders/climate.gdshaderinc"
#include "res://shaders/roof.gdshaderinc"
#include "res://shaders/pigment.gdshaderinc"

uniform float opacity;
uniform float framed;
uniform float tower;
uniform float frost;
uniform float reflection = 1.;
uniform float facade;
uniform vec3 outside_normal;
uniform float lesson;
uniform float music;
uniform bool gallery;
uniform int glass_class;
uniform bool thin;
uniform bool etched;
uniform bool smoked;
uniform sampler2D grain_map : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec2 grain_scale;
uniform vec4 grain;
uniform vec2 sill;
varying vec3 wp;
varying vec3 local_ray;

void vertex() {
	wp=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	local_ray=transpose(mat3(MODEL_MATRIX))*(CAMERA_POSITION_WORLD-wp);
}

vec2 raindrop(vec2 coord, float t) {
	vec2 i=floor(coord);
	float seed=bw_hash12(i);
	float phase=fract(t*.26 + seed);
	vec2 p=fract(coord)-vec2(.21+.58*fract(seed*5.9),.28+.42*fract(seed*17.8)-phase*.11);
	float shape=length(p*vec2(1.,1.23));
	float density=step(seed,bw_conditions.x*.89);
	float spot=1.-smoothstep(.016,.113,shape);
	float condensation=smoothstep(.01,.129,phase)*(1.-smoothstep(.45,.975,phase));
	return p*(26.*density*condensation*spot);
}

void fragment() {
	vec3 wn=normalize(mat3(INV_VIEW_MATRIX)*NORMAL);
	vec3 ray=normalize(CAMERA_POSITION_WORLD-wp);
	vec3 local_view=normalize(local_ray);
	float power=clamp(1.-abs(dot(wn,ray)),0.,1.);
	float f=pow(power,2.6);
	float day=bw_sun.w;
	float sky=day*(1.-.35*bw_effects.z);
	vec3 source=bw_pixel(UV).rgb;
	vec3 body=bw_base(source);
	vec3 fill=bw_fill(source)*bw_conditions.w;
	float alpha=opacity;
	float spec=finish.z;
	float rough=finish.x;
	float ext=0.;
	float interior=0.;
	if (glass_class==1) {
		// Hana Sky Film. Blender Generated X/Z is supplied per face via UV2.
		float incline=bw_smoother(-.045,.54,ray.y);
		float edge=framed*bw_smoother(.282,.498,max(abs(UV2.x-.5),abs(UV2.y-.5)*.858));
		float glossy=mix(mix(.482,.033,bw_smoother(-.33,.387,ray.y)),.746,f);
		ext=framed;
		float blue_film=sky*(.096+framed*.076)*(1.-.77*incline);
		alpha=mix(.044,.136,incline)+glossy*.23+edge*.157+blue_film;
		body=mix(vec3(.098,.293,.403),vec3(.839,.828,.7),incline);
		fill=(mix(vec3(.16,.35,.48),vec3(3.33,2.16,1.67),incline)+edge*vec3(8.2,10.58,12.35)*.51)*.2557*sky;
		fill+=sky*mix(vec3(.087,.223,.308),vec3(.061,.104,.159),incline);
		if (gallery) fill*=.88;
		spec=.27+.37*glossy;
	} else if (glass_class==2) {
		// HNK: account for inward views, height, east/west court coating and exterior exposure.
		float product=dot(outside_normal,ray);
		float side=abs(outside_normal.x);
		ext=facade*smoothstep(-.002,.096,product)*(1.-side*.46);
		interior=facade*(1.-smoothstep(-.087,.001,product));
		float h=clamp((wp.y-.95)/19.65,0.,1.);
		vec3 a=mix(vec3(.025,.087,.233),vec3(.132,.412,.604),h);
		vec3 b=mix(vec3(.061,.175,.236),vec3(.431,.61,.589),h);
		float flux=mix(.118,1.,sky);
		float tint=ext*flux;
		alpha=.043+.042*tower+.36*f+tint*(.506+.084*tower+.13*(1.-h));
		vec3 pigment=mix(vec3(.35,.491,.509),mix(a,b,side),tint);
		body=pigment*.473;
		float low=mix(1.,.092,clamp((ray.y-.056)/.679,0.,1.));
		fill=mix(pigment,vec3(.611,.908,1.),interior)*(.076+.712*tint+interior*low*1.87)*sky;
		spec=.34;
	} else if (glass_class==3) {
		// Tsuki.Window.Outer / Partition. Each local ray sees the coating on its own side.
		ext=facade*(1.-smoothstep(-.02,.02,-local_view.z));
		interior=facade-ext;
		float reflectivity=(.034+.19*f+.172*ext)*reflection;
		vec3 transmission=mix(vec3(.8469,.9387,.9734),vec3(.2874,.4851,.7379),ext);
		transmission=mix(transmission,vec3(.2789,.4564,.6105),frost);
		body=mix(transmission,vec3(.4072,.5583,.624),lesson);
		float low=1.-clamp((ray.y+.47)/.73,0.,1.);
		vec3 blue=mix(vec3(.0152,.063,.1413),vec3(.0887,.2705,.7305),low);
		vec3 color=mix(vec3(.7011,.8963,1.),blue,ext);
		color=mix(color,vec3(.6654,.855,1.),lesson);
		color=mix(color,vec3(1.,.9387,.6172),music);
		float scatter=.8496*(.117+.057*facade+.63*f+.12*ext+.19*frost);
		fill=color*(scatter+(.817*music+.112*lesson)*(1.-ext))*sky;
		alpha=reflectivity+.068+.264*frost+.246*lesson+.16*ext*sky+.08*music;
		// Cycles adds Painted sky tint to a transparent lobe. Godot multiplies every
		// fragment by opacity. Compensate for this once for the entire solid pane.
		fill*=mix(1.,.69,ext)/max(.06,alpha);
		body*=mix(.13,.28,ext);
		spec=.49;
	} else if (etched) {
		vec2 q=vec2(UV.x,1.-UV.y)*grain_scale;
		q.y=1.-q.y;
		vec3 drh=bw_sample(grain_map,q).rgb;
		rough=mix(grain.y,grain.z,drh.g);
		float wash=clamp((mod(wp.y-.15,3.6)-sill.x)/max(.02,sill.y-sill.x),0.,1.);
		vec3 tint=mix(vec3(.827,.852,.891),vec3(1.093,1.097,1.132),wash)*mix(1.-grain.x,1.+grain.x,drh.r);
		body*=tint;
		fill*=tint;
	} else if (smoked) {
		// Automotive safety glass is denser than the school windows.
		body*=vec3(.52,.72,.84);
		alpha=.932+.059*f;
		spec=.145;
	} else if (!thin) {
		alpha+=f*.21*(1.-opacity);
	}
	if (!thin && bw_quality.y>.5 && bw_effects.x>.01 && bw_conditions.x>.01 && length(VERTEX)<16. && (facade>.02 || framed>.02)) {
		vec3 out_n=length(outside_normal)>.7?outside_normal:wn;
		float sky_side=max(bw_exposure(wp+out_n*.73),bw_exposure(wp-out_n*.73));
		if(sky_side>.02) {
			float horizon=dot(wp.xz,normalize(vec2(-out_n.z,out_n.x)+vec2(.0001,.0001)));
			vec2 q=vec2(horizon,wp.y)*vec2(23.,13.);
			vec2 slope=raindrop(q,bw_wind.z);
			if (bw_quality.y>1.5) {
				slope+=raindrop(q*1.87+vec2(.38,.53),bw_wind.z*1.162)*.83;
			}
			vec3 tangent=vec3(-out_n.z,0.,out_n.x);
			NORMAL=normalize(NORMAL+mat3(VIEW_MATRIX)*(tangent*slope.x+vec3(0.,slope.y,0.))*.61);
			float edge=min(1.,length(slope));
			alpha+=edge*.22;
			fill+=edge*.35*(.1+.9*sky);
		}
	}
	if (bw_quality.y<.5) {spec*=.32;fill*=.58;}
	fill+=ext*vec3(1.,.71,.385)*bw_effects.y*.23;
	ALBEDO=body;
	METALLIC=finish.y;
	SPECULAR=spec;
	ROUGHNESS=rough;
	EMISSION=fill;
	// Closed Blenders panes contribute a front and a back fragment. Preserve target transmission.
	ALPHA=thin ? clamp(alpha,.005,.994) : 1.-sqrt(1.-clamp(alpha,.003,.997));
	int mode=int(bw_quality.x);
	if (mode!=0) {
		EMISSION=bw_inspect(mode,body,surface_id,wn,UV,-VERTEX.z,true);
		ALBEDO=vec3(0.);METALLIC=0.;SPECULAR=0.;ALPHA=1.;
	}
}
