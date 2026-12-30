shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;
#include "res://shaders/climate.gdshaderinc"
#include "res://shaders/roof.gdshaderinc"
varying float opacity;
void vertex() {
	vec3 o=MODEL_MATRIX[3].xyz;
	float kind=MODEL_MATRIX[0].x;
	float seed=bw_hash12(o.xz*11.33);
	float h=bw_height(o.xz);
	float flow=bw_storm.w;
	float period=sqrt(max(.02,o.y-h)*.204)+.27+(1.-flow)*1.2;
	float age=mod(bw_wind.z+seed*8.,period);
	float depth=4.905*age*age;
	vec3 p=o;
	p.y-=depth;
	bool sheet=kind<1.5 && seed<.28 && bw_conditions.x>.58;
	float len=sheet?min(.89,o.y-h):(.036+.135*min(age,1.));
	if(sheet)p.y=o.y-.02;
	len=min(len,max(.0,p.y-h));
	p.y-=UV.y*len;
	float fade=1.-smoothstep(7.,15.,length(CAMERA_POSITION_WORLD-o));
	p+=INV_VIEW_MATRIX[0].xyz*(UV.x-.5)*(sheet?.031:.017);
	opacity=fade*(.25+.5*bw_sun.w)*smoothstep(seed*.69,seed*.69+.3,flow);
	if(sheet)opacity*=.36+.21*sin(UV.y*19.-bw_wind.z*17.);
	bool show=o.y>h+.18 && h> -40. && len>.003 && fade>.0;
	POSITION=show?PROJECTION_MATRIX*VIEW_MATRIX*vec4(p,1.):vec4(3.,3.,3.,1.);
}
void fragment(){
	ALBEDO=vec3(.73,.88,1.);
	ALPHA=opacity*(1.-smoothstep(.02,.5,abs(UV.x-.5)))*sin(PI*UV.y);
}
