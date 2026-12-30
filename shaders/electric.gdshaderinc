// Grid channels store a circuit address and the diffuse weight at this voxel.
uniform sampler2D electric_grid : hint_default_black, filter_nearest, repeat_disable;
uniform sampler2D electric_power : hint_default_black, filter_nearest, repeat_disable;
vec2 bw_power(vec3 p) {
	vec3 q=floor(p+vec3(192.,2.,224.));
	if(any(lessThan(q,vec3(0.))) || any(greaterThanEqual(q,vec3(384.,30.,384.)))) return vec2(0.);
	#if CURRENT_RENDERER == RENDERER_MOBILE
	float row=q.z+384.*q.y;
	vec3 code=textureLod(electric_grid,(vec2(q.x+384.*mod(row,4.),floor(row*.25))+.5)/vec2(1536.,2880.),0.).rgb;
#else
	vec3 code=textureLod(electric_grid,(vec2(q.x,q.z+384.*q.y)+.5)/vec2(384.,11520.),0.).rgb;
#endif
	float id=dot(round(code.xy*255.),vec2(1.,256.));
	float power=textureLod(electric_power,vec2((id+.5)/2048.,.5),0.).r;
	return vec2(power,power*code.z);
}
