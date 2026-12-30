// Off-screen emitter fallback for horizontal polished surfaces only. The lookup
// consists of world-space position and width, RGB power and floor elevation,
// then the measured xmin, zmin, xmax, zmax of the corresponding physical slab.
uniform bool has_reflectors=false;
uniform sampler2D reflectors : hint_default_black, filter_nearest, repeat_disable;
vec3 bw_fixture_reflection(vec3 p, vec3 n, vec3 view, float rough) {
	if(!has_reflectors || n.y<.986 || view.y<.055 || bw_quality.w<1.5 || bw_finish.w<.001 || rough>.56) return vec3(0.);
	vec3 ray=reflect(-view,n);
	float alpha=clamp(rough*rough,.045,.24);
	float fresnel=.04+.96*pow(1.-clamp(view.y,0.,1.),5.);
	vec3 sum=vec3(0.);
	for(int j=0;j<12;j++) {
		vec4 light=texelFetch(reflectors,ivec2(j,0),0);
		if(light.w<.01) break;
		vec4 slab=texelFetch(reflectors,ivec2(j,2),0);
		if(any(lessThan(p.xz,slab.xy)) || any(greaterThan(p.xz,slab.zw))) continue;
		vec4 tint=texelFetch(reflectors,ivec2(j,1),0);
		if(abs(p.y-tint.a)>.12) continue;
		vec3 offset=light.xyz-p;
		float d2=dot(offset,offset);
		vec3 incoming=offset*inversesqrt(max(.01,d2));
		if(dot(incoming,ray)<.84) continue;
		// Convolve the reflected ray with the apparent angular size of the
		// luminaire and a GGX-like roughness lobe. Dividing by lobe area
		// keeps the energy bounded on distant or rough receivers.
		float aperture=light.w*light.w*.093/max(.01,d2);
		float cone=aperture+alpha*alpha;
		float error=max(0.,2.-2.*dot(incoming,ray));
		float shape=cone/(cone+error);
		sum+=tint.rgb*(shape*shape*aperture/cone);
	}
	float fade=1.-smoothstep(.44,.56,rough);
	float local=1.-.48*bw_probe_weight(p);
	return min(vec3(.235),sum*fresnel*2.35)*fade*local*bw_finish.w;
}
