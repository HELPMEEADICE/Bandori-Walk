shader_type spatial;
// Preserve the original pane response outside the droplet mask.
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_lambert, specular_schlick_ggx;
#include "res://shaders/climate.gdshaderinc"
#include "res://shaders/roof.gdshaderinc"
#include "res://shaders/pigment.gdshaderinc"

#include "res://shaders/electric.gdshaderinc"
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

#if CURRENT_RENDERER != RENDERER_MOBILE
uniform sampler2D scene_color : hint_screen_texture, filter_linear, repeat_disable;
uniform sampler2D opaque_depth : hint_depth_texture, filter_nearest, repeat_disable;

// Refraction only sees the opaque pass. Shrink the offset near the frame and
// reject rays that fetch a foreground mullion (Forward+ uses reversed Z).
vec2 refracted_uv(vec2 uv, vec2 offset, float panel_depth) {
	vec2 margin=min(uv,1.-uv);
	float fade=smoothstep(.002,.025,min(margin.x,margin.y));
	vec2 result=uv+clamp(offset,vec2(-.015),vec2(.015))*fade;
	float z=textureLod(opaque_depth,result,0.).x;
	return z>panel_depth+.000003 ? uv : result;
}
#endif
// Independent bead cells with a growth phase, release and decaying trail.
// Two scales merge by adding their height gradients where the beads touch.
vec3 bead(vec2 grid, float t, float rain, float slide) {
	vec2 id=floor(grid);
	float seed=bw_hash12(id);
	float a=fract(t*(.095+.19*fract(seed*13.))+seed);
	float release=smoothstep(.25,.94,a);
	float trail=slide*release;
	vec2 q=fract(grid)-vec2(.19+.62*fract(seed*6.1),.81-trail*.68);
	q.x+=.046*sin(17.*q.y+seed*31.)*trail;
	float live=smoothstep(seed-.04,seed+.05,rain)*smoothstep(.0,.19,a)*(1.-smoothstep(.88,1.,a));
	float r=.072+.101*fract(19.*seed)+.045*release;
	float spot=1.-smoothstep(.25*r,r,length(q*vec2(1.,1.27+slide*.55)));
	float streak=(1.-smoothstep(.013,.052+.038*rain,abs(q.x)))*smoothstep(0.,.09,q.y)*(1.-smoothstep(.0,.68*trail+.01,q.y));
	return vec3(q/r*spot*2.4+vec2(q.x*7.,0.)*streak,spot+streak*.46)*live;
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
	if(!thin && bw_quality.y>.5) {
		// Schlick Fresnel for a 1.51 IOR plate, conserving the campus-specific
		// coating and retaining the energy of Godot's probe/sky GGX highlight.
		float fresnel=.041+.959*pow(power,5.);
		float live=bw_finish.w*(1.-smoothstep(.32,.72,rough));
		float grazing=fresnel*.59*live;
		alpha+=grazing*(1.-clamp(alpha,0.,1.));
		spec=mix(spec,.51,.54*live);
		// Shift through a 6 mm parallel slab using Snell's law. Keep the direct
		// blend dominant so other transparent surfaces remain visible.
#if CURRENT_RENDERER == RENDERER_MOBILE
		// Preserve transmission without resolving tile color or depth.
		float haze = max(frost, etched ? 1. : smoothstep(.19,.56,rough));
		alpha += (1.-alpha)*haze*.17*bw_finish.z;
		fill += vec3(.10,.13,.16)*haze*sky*bw_finish.z;
#else
		if(bw_quality.y>1.5 && bw_finish.z>.001 && length(VERTEX)<11. && !smoked) {
			vec3 n=dot(NORMAL,VIEW)<0. ? -NORMAL : NORMAL;
			vec3 path=refract(-VIEW,n,1./1.51);
			vec3 shift=path/max(.15,-dot(n,path))+VIEW/max(.21,dot(n,VIEW));
			vec2 offset=(shift.xy+VIEW.xy*shift.z/max(.25,VIEW.z))*.003;
			offset*=vec2(PROJECTION_MATRIX[0][0],-PROJECTION_MATRIX[1][1])/max(.34,-VERTEX.z);
			float diffuse_pane=max(frost,etched?1.:smoothstep(.19,.56,rough));
			float k=(1.-smoothstep(6.,11.,length(VERTEX)))*bw_finish.z;
			k*=mix(.19,.43,diffuse_pane)*(1.-fresnel);
			k*=1.-clamp(alpha,0.,1.);
			vec2 uv=refracted_uv(SCREEN_UV,offset,FRAGCOORD.z);
			vec3 scene=textureLod(scene_color,uv,0.).rgb;
			if(diffuse_pane>.12) {
				vec2 step_size=vec2(1.72,1.27)/VIEWPORT_SIZE*diffuse_pane;
				vec2 mirror_step=vec2(step_size.x,-step_size.y);
				vec3 near4=textureLod(scene_color,refracted_uv(uv,step_size,FRAGCOORD.z),0.).rgb;
				near4+=textureLod(scene_color,refracted_uv(uv,-step_size,FRAGCOORD.z),0.).rgb;
				near4+=textureLod(scene_color,refracted_uv(uv,mirror_step,FRAGCOORD.z),0.).rgb;
				near4+=textureLod(scene_color,refracted_uv(uv,-mirror_step,FRAGCOORD.z),0.).rgb;
				scene=mix(scene,.25*near4,.73*diffuse_pane);
			}
			float share=k/max(.001,alpha+k);
			body*=1.-share;
			fill=mix(fill,scene,share);
			alpha+=k;
		}
#endif
	}
	if(!thin && bw_quality.y>.5 && bw_effects.x>.01 && bw_storm.z>.002 && length(VERTEX)<14. && (facade>.02 || framed>.02)) {
		vec3 out_n=length(outside_normal)>.7?outside_normal:wn;
		if(bw_exposure(wp-out_n*.91)>bw_exposure(wp+out_n*.91)) out_n=-out_n;
		float exposure=max(bw_exposure(wp+out_n*.91),.72*bw_exposure(wp+out_n*1.48));
		if(exposure>.01 && abs(out_n.y)<.26) {
			vec3 tangent=normalize(vec3(-out_n.z,0.,out_n.x));
			float drive=clamp(.68-dot(bw_wind.xy,out_n.xz)*.057,.24,1.);
			float rain=exposure*drive*sqrt(bw_storm.z)*(1.-smoothstep(6.,14.,length(VERTEX)));
			vec2 uv=vec2(dot(wp,tangent),wp.y);
			vec3 drop=bead(uv*vec2(14.,5.),bw_wind.z,rain,1.);
			if(bw_quality.y>1.5){
				drop+=bead(uv*vec2(34.,27.)+7.16,bw_wind.z*.59,rain,.18);
				drop+=bead(uv*vec2(9.,1.3),bw_wind.z*1.92,rain*smoothstep(.53,1.,bw_conditions.x),1.)*1.36;
			}
			vec3 slope=mat3(VIEW_MATRIX)*(tangent*drop.x+vec3(0.,drop.y,0.));
			NORMAL=normalize(NORMAL+slope*.58);
			float edge=clamp(drop.z,0.,1.);
#if CURRENT_RENDERER == RENDERER_MOBILE
			alpha=mix(alpha,.52,edge*bw_finish.z);
			spec+=edge*.16;
#else
			vec2 uv_drop=refracted_uv(SCREEN_UV,slope.xy*.009/max(.8,length(VERTEX)*.56),FRAGCOORD.z);
			vec3 refracted=textureLod(scene_color,uv_drop,0.).rgb;
			alpha=mix(alpha,.85,edge*bw_finish.z);
			body*=1.-.88*edge*bw_finish.z;
			fill=mix(fill,refracted,edge*bw_finish.z);
#endif
			fill+=vec3(.36,.43,.51)*max(.0,slope.y)*(.27+.73*sky)*edge*bw_finish.w;
			rough=mix(rough,.052,edge);
		}
	}
	if (bw_quality.y<.5) {spec*=.32;fill*=.58;}
	fill+=ext*vec3(1.,.71,.385)*bw_effects.y*bw_power(wp).y*.53;
	ALBEDO=body;
	METALLIC=finish.y;
	SPECULAR=spec*bw_finish.w;
	ROUGHNESS=rough;
	vec4 shelter=bw_shelter(wp,wn);
	RADIANCE=bw_local_radiance(wp,wn,CAMERA_POSITION_WORLD,finish.y,rough,shelter);
	EMISSION=fill;
	// Closed Blenders panes contribute a front and a back fragment. Preserve target transmission.
	ALPHA=thin ? clamp(alpha,.005,.994) : 1.-sqrt(1.-clamp(alpha,.003,.997));
	int mode=int(bw_quality.x);
	if (mode!=0) {
		EMISSION=bw_inspect(mode,body,surface_id,wn,UV,-VERTEX.z,true);
		ALBEDO=vec3(0.);METALLIC=0.;SPECULAR=0.;ALPHA=1.;
	}
}
