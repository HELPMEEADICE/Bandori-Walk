uniform sampler2D roof_map : hint_default_black, filter_nearest, repeat_disable;
uniform sampler3D room_map : filter_linear, repeat_disable;
uniform bool has_room_map = false;
// x micro-relief, y clearcoat, z glass refraction, w reflections
global uniform vec4 bw_finish;
uniform vec3 probe_origin;
uniform vec3 probe_extent;

float bw_probe_weight(vec3 wp) {
	vec3 edge=probe_extent-abs(wp-probe_origin);
	return smoothstep(.0, min(4.,max(.05,probe_extent.y)), min(edge.x,min(edge.y,edge.z)));
}

vec2 bw_world_uv(vec2 xz) {
	return (xz-bw_roof.xy)/max(vec2(.0001), bw_roof.zw);
}

bool bw_grid_contains(vec2 uv) {
	return bw_roof.z > 0. && bw_roof.w > 0. && all(greaterThanEqual(uv, vec2(0.))) && all(lessThan(uv,vec2(1.)));
}

float bw_height(vec2 xz) {
	vec2 uv = bw_world_uv(xz);
	if (!bw_grid_contains(uv)) return 65000.;
	return textureLod(roof_map, uv, 0.).r;
}

// A column is wet only if the point sits on (or above) its highest surface.
// Damp under awnings fades faster than in exposed paving.
float bw_exposure(vec3 wp) {
	return smoothstep(-.12,-.015,wp.y - bw_height(wp.xz));
}

// A conservative four-corner query stops wind-slanted drops at roofs and eaves.
float bw_rain_limit(vec2 xz) {
	vec2 uv = bw_world_uv(xz);
	if (!bw_grid_contains(uv)) return 65000.;
	vec2 pad = .52/vec2(textureSize(roof_map,0));
	float a = textureLod(roof_map, uv-pad, 0.).r;
	float b = textureLod(roof_map, uv+pad, 0.).r;
	float c = textureLod(roof_map, uv+vec2(pad.x,-pad.y), 0.).r;
	float d = textureLod(roof_map, uv+vec2(-pad.x,pad.y), 0.).r;
	return max(max(a,b),max(c,d));
}

// Sky occlusion follows each face, not the camera. Probe outward, beyond the wall
// thickness. The two distances avoid a hard step across reveals and around eaves.
vec4 bw_shelter(vec3 wp, vec3 wn) {
	if (bw_roof.z < .01) return vec4(0.,0.,0.,1.);
	vec2 uv=bw_world_uv(wp.xz);
	if (!bw_grid_contains(uv)) return vec4(0.,0.,0.,1.);
	vec2 dir=wn.xz/max(vec2(.001),bw_roof.zw);
	float h1=textureLod(roof_map,uv+dir*.31,0.).r;
	float h2=textureLod(roof_map,uv+dir*1.05,0.).r;
	float offset=wp.y+mix(.10,-.08,smoothstep(.44,.99,-wn.y));
	float shade=.46*smoothstep(.0,.21,h1-offset)+.54*smoothstep(.0,.21,h2-offset);
	vec4 profile=bw_shade;
	if (has_room_map && shade>.001 && bw_sun.w>.001 && bw_quality.w>.5) {
		vec4 delta=textureLod(room_map,vec3(uv,(wp.y+2.5)/32.),0.)-vec4(128./255.);
		profile *= max(vec4(.09),vec4(1.)+delta*(4.*bw_sun.w));
	}
	return vec4(profile.rgb*shade,mix(1.,min(1.,profile.a),shade));
}

// A sky-only reflection probe overestimates the solid angle seen by polished trim
// and glazing frames. Keep direct highlights, limit only ambient specular light.
float bw_sky_response(float room, float metal, float roughness, float facing_up) {
	float floor_gloss=(1.-smoothstep(.18,.31,roughness))*smoothstep(.79,.996,facing_up);
	return room*(1.-.756*metal)*(1.-.245*floor_gloss*(1.-room));
}

// Approximate the solid angle of a roof above a reflector. Godot otherwise falls
// back to the open sky on glossy floors, indoor pool water and polished metal.
// Leave local specular lights, Fresnel and any SSR contributions enabled.
vec4 bw_local_radiance(vec3 wp, vec3 wn, vec3 eye, float metal, float rough, vec4 shelter) {
	float polish=1.-smoothstep(.24,.49,rough);
	float response=clamp(polish+.97*metal,0.,1.);
	float fallback=1.-bw_probe_weight(wp);
	if (response<.002 || fallback<.001 || bw_quality.w<.5 || !bw_grid_contains(bw_world_uv(wp.xz))) return vec4(0.,0.,0.,1.-bw_finish.w);
	vec3 ray = reflect(-normalize(eye-wp), wn);
	float covered=1.-smoothstep(.0,.26,wp.y-bw_height(wp.xz+wn.xz*.53)+.23);
	float underside=1.-smoothstep(-.46,.03,ray.y);
	// A grazing ray sees the band of windows at the horizon before it meets
	// the ceiling. Keep more open-sky contribution at those shallow angles.
	float obstruction=max(covered*mix(.48,.89,smoothstep(.0,.77,ray.y)),underside*.39);
	float level=bw_conditions.w;
	vec3 lower=vec3(.135,.157,.178)*level;
	vec3 inside=vec3(.039,.057,.088)*level+.77*shelter.rgb;
	vec3 tint=mix(lower,inside,covered);
	// Blend back to roof attenuation outside the physical capture box. Preserve
	// the local radiance term when the reflection slider tends towards zero.
	float amount=obstruction*response*fallback;
	float weight=1.-(1.-amount)*bw_finish.w;
	return vec4(tint*(amount*bw_finish.w/max(.0001,weight)),weight);
}

// Local radial ripples are tied to independent world-space cells.
vec2 bw_ring(vec2 p, float clock) {
	vec2 i = floor(p);
	float seed = bw_hash12(i);
	vec2 centre = vec2(.32 + .36 * fract(seed*17.), .32 + .36 * fract(seed*11.));
	vec2 xy = fract(p)-centre;
	float r = length(xy);
	float t = fract(clock + seed);
	float d = r - t*.29;
	float ring = cos(d*99.) * exp(-abs(d)*39.) * (1.-smoothstep(.06,.9,t));
	return xy * ring / max(.032,r);
}

uniform sampler2D basin_map : filter_linear, repeat_disable;
uniform int soil_kind = 0;
float bw_shaded(vec3 p) {
	vec3 ray=bw_sun.xyz/max(.01,length(bw_sun.xz));
	float cover=bw_footprint(p);
	for(int i=0;i<4;i++) {
		vec3 q=p+ray*(1.5*exp2(float(i)));
		cover=max(cover,smoothstep(.08,.72,bw_height(q.xz)-q.y));
	}
	return cover;
}
vec2 bw_step_wave(vec3 wp, vec4 hit) {
	float age=bw_wind.z-hit.w;
	if(hit.w<=0. || age<0. || age>1. || abs(wp.y-hit.y)>.092) return vec2(0.);
	vec2 p=wp.xz-hit.xz;
	float r=length(p);
	float d=r-.64*age;
	return p/max(.015,r)*cos(86.*d)*exp(-abs(d)*17.)*(1.-age);
}
void bw_moisture(vec3 wp, vec3 wn, float camera_distance, mat3 to_view, inout vec3 albedo, inout vec3 emission, inout vec3 normal, inout float spec, inout float rough) {
	if(max(bw_conditions.y,bw_reservoir.x)<.001 || wn.y<.32 || bw_roof.z<.01) return;
	float exposed=bw_exposure(wp);
	if(exposed<.01) return;
	vec2 water_state=bw_conditions.yz;
	if(distance(bw_reservoir.xy,water_state)>.001) water_state=mix(water_state,bw_reservoir.xy,bw_shaded(wp));
	float wet=exposed*smoothstep(.32,.96,wn.y)*water_state.x;
	float terrain=textureLod(basin_map,bw_world_uv(wp.xz),0.).r-.502;
	float patch=.64*bw_weather(wp.xz*.87)+.36*bw_weather(wp.xz*3.03)+terrain;
	float drain=soil_kind==3?.42:(soil_kind==4?.08:(soil_kind==2?.86:1.));
	float depth=water_state.y*drain*smoothstep(.958,.999,wn.y);
	// A film fills hollows before it spans the paving. Once a depression is
	// filled, its interface is water even when the surrounding stone is drying.
	float water=smoothstep(.18,.67,wet)*smoothstep(.79-.41*depth,.89-.41*depth,patch)*smoothstep(.08,.56,depth);
	float film=wet*(.68+.32*patch);
	float dark=soil_kind==1?.46:(soil_kind==3?.53:(soil_kind==4?.22:.35));
	albedo*=1.-dark*film-.29*water;
	emission*=1.-.42*film-.25*water;
	rough=mix(rough,min(rough,soil_kind>=3?.49:.33),film);
	// Water levels the mineral grain. Keep shallow ripples at a distance from
	// turning into a subpixel mirror and retain dark pores around puddle edges.
	float blur=smoothstep(9.,38.,camera_distance);
	rough=mix(rough,.062+.058*blur,water);
	spec=mix(spec,max(.48,spec),wet)+water*.22;
	normal=normalize(mix(normal,to_view*wn,.88*water));
	if(water>.008 && bw_quality.z>.5 && camera_distance<38.) {
		float t=bw_wind.z;
		vec2 rain=bw_ring(wp.xz*2.31,t*1.47)+bw_ring(wp.zx*3.55,t*1.06).yx;
		vec2 slope=rain*bw_conditions.x*.155+(bw_step_wave(wp,bw_step_a)+bw_step_wave(wp,bw_step_b))*.34;
		normal=normalize(normal+to_view*vec3(slope.x,0.,slope.y)*water*(1.-smoothstep(9.,38.,camera_distance)));
	}
}
