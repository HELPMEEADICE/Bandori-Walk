// x=local root, y=local height, z=1 woody / 2 cloth. Shared by batched materials.
instance uniform vec4 flex : instance_index(0);
instance uniform vec4 weave : instance_index(1);
// Fold pitch follows the carriers. Keep the depth of the original pleats.
vec3 pleat(vec3 v,vec4 c) {
	float h=1.-clamp((v.y-flex.x)/max(.01,flex.y),0.,1.);
	if(c.y>1.5) {
		v.x+=.018*sin(v.z*45.)*h;
		v.z+=v.z*c.x;
		return v;
	}
	if(c.y>.5) {
		// Raised stage drops gather below the fixed overhead rail.
		v.x+=.051*sin(v.y*28.)*h*abs(c.x);
		v.y+=v.y*c.x;
		return v;
	}
	float x=v.x;
	float f=clamp(c.x,0.,1.);
	float edge=sin(x*74.)*.0025*f;
	v.x+=x*c.x+edge;
	v.z+=sin(x*74.)*.008*(1.-f);
	float phase=bw_wind.z*3.3+v.x*3.8-h*2.1;
	float gust=h*h*c.z*(1.-.58*c.w);
	v.z+=gust*(.70+.22*sin(phase)+.08*sin(phase*2.6));
	v.y+=h*(.14*abs(gust)-.011*c.w-.006*abs(sin(v.x*5.)));
	return v;
}
vec3 bend(vec3 p, float local_y, float leaf) {
	float power=min(15.,length(bw_wind.xy));
	if(power<.02 || distance(p,bw_observer.xyz)>122.) return vec3(0.);
	vec2 dir=normalize(bw_wind.xy);
	float t=bw_wind.z;
	float wave=bw_gust(p);
	float fade=1.-smoothstep(63.,122.,distance(p,bw_observer.xyz));
	vec3 sway=vec3(dir.x,0.,dir.y)*power*fade;
	float h=clamp((local_y-flex.x)/max(.01,flex.y),0.,1.);
	if(flex.z>.5 && flex.z<1.5) {
		float stiff=clamp(flex.y*.16,.24,1.);
		float branch=sin(dot(p,vec3(1.2,.79,1.38))-t*2.84);
		float flutter=sin(dot(p,vec3(4.12,3.06,5.04))-t*(6.41+.18*power));
		float anchor=smoothstep(.014,.95,h);
		vec3 bend_base=sway*(.009*wave+.0037*branch)*anchor*stiff;
		return bend_base+(sway*.0033+vec3(0.,.0014*power,0.))*flutter*leaf*anchor*fade;
	}
	if(flex.z>1.5 && flex.z<2.5 && bw_draft.w>.004) {
		float reach=1.-smoothstep(.85,4.6,distance(p,bw_draft.xyz));
		float weight=(1.-h)*(1.-h)*bw_draft.w*reach;
		return sway*(.015*wave+.006*sin(t*3.9+p.x*4.2+p.z*3.1))*weight;
	}
	// Backstroke pennants only, inside the imported bounds and below their line.
	if(bw_flags.w>bw_flags.z && min(abs(p.x-bw_flags.x),abs(p.x-bw_flags.y))<.097 && p.z>bw_flags.z+.26 && p.z<bw_flags.w-.26) {
		float top=bw_flags.x>0.?4.157:2.762;
		if(p.y>top-.94) return sway*.006*wave*sin(t*5.+p.z*2.7)*smoothstep(.07,.46,top-p.y);
	}
	return vec3(0.);
}
