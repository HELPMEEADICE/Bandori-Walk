shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix, fog_disabled, shadows_disabled;
#include "res://shaders/climate.gdshaderinc"
#include "res://shaders/roof.gdshaderinc"

// The observer can be indoors. World-aligned sample positions wrap at a box centred on
// the camera, never on a room flag. Each whole streak is rejected independently at eaves.
uniform bool impact;
varying float brightness;
varying float opacity;
varying float age;
varying float spray;
void vertex() {
	float id = float(INSTANCE_ID)+.37;
	vec3 u = vec3(bw_hash12(vec2(id,2.104)),bw_hash12(vec2(id,3.255)),bw_hash12(vec2(id,5.618)));
	float k = bw_hash12(vec2(id,4.391));
	float gust = bw_hash12(vec2(id,11.762));
	vec3 cam=CAMERA_POSITION_WORLD;
	vec3 extent=vec3(43.,26.,43.);
	float rate=.74+gust*.5;
	vec3 offset=vec3(bw_reservoir.z*.23,-bw_optics.w*rate,bw_reservoir.w*.23);
	vec3 pos=u*extent+offset;
	pos=cam+mod(pos-cam+extent*.5,extent)-extent*.5;
	float strength=bw_conditions.x;
	float range=length(pos-cam);
	vec3 p=pos;
	bool live=strength>.002 && k<strength;
	age=0.;
	spray=0.;
	opacity=0.;
	brightness=.36+.64*bw_sun.w;
	vec3 right=INV_VIEW_MATRIX[0].xyz;
	if (!impact && live) {
		float len=mix(.115,.28,gust)*clamp(bw_wind.w/12.,.41,1.42);
		float speed=max(1.,bw_wind.w*rate);
		vec3 velocity=vec3(bw_wind.x*.23,-speed,bw_wind.y*.23);
		vec3 delta=normalize(velocity)*len;
		vec3 head=pos-delta;
		float h=max(bw_rain_limit(pos.xz),bw_rain_limit(head.xz));
		live=pos.y>h+.04 && pos.y>bw_rain_limit(pos.xz-velocity.xz*.074)+.04;
		vec3 across=cross(normalize(cam-pos),velocity);
		across=length(across)<.01?right:normalize(across);
		// Project at least one pixel across the streak to avoid discontinuities when seen
		// through a window or rendered below native resolution.
		float pixel_scale=2./max(1.,abs(PROJECTION_MATRIX[1][1])*VIEWPORT_SIZE.y);
		float width=clamp(range*max(.00147,pixel_scale*1.48),.004,.056)*mix(.91,1.18,gust);
		p=mix(head,pos,UV.y)+across*width*(UV.x-.5);
		opacity=(.238+.31*gust)*smoothstep(.38,1.75,range)*(1.-smoothstep(11.5,21.,range));
	} else if (impact && live) {
		float phase=bw_wind.z*2.18+u.y;
		vec2 span=vec2(25.);
		vec2 seed=vec2(id,floor(phase));
		vec2 column=vec2(bw_hash12(seed),bw_hash12(seed+17.71))*span;
		vec2 xz=cam.xz+mod(column-cam.xz+span*.5,span)-span*.5;
		float h=bw_height(xz);
		live=abs(h-cam.y)<9. && h> -500. && h<500.;
		age=fract(phase);
		vec3 anchor=vec3(xz.x,h+.013,xz.y);
		float fade=1.-smoothstep(5.,12.,length(anchor-cam));
		if (gust<.48) {
			// A broken wave front expands on the actual top surface. No camera-facing arc.
			live=live && age<.63;
			float radius=(.026+.106*age*1.68)*(.81+gust);
			p=anchor+vec3(UV.x-.5,0.,UV.y-.5)*radius*2.;
			opacity=.268*(1.-smoothstep(.04,.62,age))*fade;
		} else {
			// A single secondary drop follows a ballistic path after impact.
			spray=1.;
			float seconds=age/2.18;
			float lift=(1.28*gust-4.905*seconds)*seconds;
			live=live && lift>.001;
			float azimuth=6.2831853*u.z;
			vec2 scatter=vec2(cos(azimuth),sin(azimuth))*(.267+.14*u.y)*seconds;
			vec3 centre=anchor+vec3(scatter.x,lift,scatter.y);
			float size=.007+.017*gust;
			p=centre+size*(right*(UV.x-.5)+INV_VIEW_MATRIX[1].xyz*(.5-UV.y)*1.48);
			opacity=.59*(1.-smoothstep(.19,.54,age))*fade;
		}
	}
	POSITION=live?PROJECTION_MATRIX*VIEW_MATRIX*vec4(p,1.):vec4(3.,3.,3.,1.);
}
void fragment() {
	float x=abs(UV.x-.5)*2.;
	float profile=(1.-smoothstep(.09,1.,x))*smoothstep(0.,.55,UV.y)*(1.-smoothstep(.875,1.,UV.y));
	if (impact) {
		vec2 local=UV*2.-1.;
		float r=length(local);
		if (spray>.5) {
			profile=1.-smoothstep(.115,1.,r);
		} else {
			float ripple=abs(r-.736);
			float arc=bw_noise2(local*1.97+age*2.07);
			profile=(1.-smoothstep(.028,.17,ripple))*smoothstep(.31,.62,arc);
		}
	}
	ALBEDO=vec3(.692,.829,.983)*brightness;
	ALPHA=opacity*profile;
}
