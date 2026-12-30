extends RefCounted
## GPU decoder for VRMC_materials_mtoon and legacy VRM/MToon.
## Color factors stay linear. Only texture samplers tagged source_color
## undergo sRGB decoding. Dynamic shader variants keep solids out of the
## transparent queue. No shader source or paths are read from the avatar.
const Doc = preload("vrm_document.gd")

const SHARED := """
instance uniform float avatar_coverage = 1.0;
uniform sampler2D base_map : source_color, hint_default_white, filter_linear_mipmap;
uniform sampler2D scroll_mask : hint_default_white, filter_linear_mipmap;
uniform vec4 lit;
uniform vec4 uv_transform;
uniform vec3 motion;
uniform float cutoff;
// Match Godot's object dither so the base, outline and glTF surfaces
// all reveal the same background pixels when the camera gets close.
bool fade_pixel(vec2 pixel) {
	float noise = fract(dot(pixel,vec2(0.06711056,0.00583715)));
	return fract(52.9829189*noise) > avatar_coverage;
}
vec2 coord(vec2 uv) {
	vec2 p = uv * uv_transform.xy + uv_transform.zw;
	float t = TIME * texture(scroll_mask,p).b;
	float a = t * motion.z;
	float c = cos(a);
	float s = sin(a);
	return mat2(vec2(c,s),vec2(-s,c)) * (p - vec2(0.5)) + vec2(0.5) + t * motion.xy;
}
"""
const INK := """
uniform sampler2D width_map : hint_default_white, filter_linear_mipmap;
uniform float width;
uniform bool screen_width;
uniform vec4 ink;
uniform float mix_ink;
void vertex() {
	float w = width * textureLod(width_map,UV * uv_transform.xy + uv_transform.zw,0.).g;
	if (screen_width) {
		w *= 2. * abs((MODELVIEW_MATRIX * vec4(VERTEX,1.)).z / PROJECTION_MATRIX[1][1]);
	}
	VERTEX += NORMAL * min(w,0.035) / max(length(MODEL_MATRIX[0].xyz),1.e-5);
}
void fragment() {
	if (fade_pixel(FRAGCOORD.xy)) { discard; }
	vec4 base = texture(base_map,coord(UV)) * lit;
	@ALPHA@
	ALBEDO = ink.rgb * base.rgb * mix_ink;
	EMISSION = ink.rgb * (1. - mix_ink);
	ROUGHNESS = 1.;
}
"""
const TOON := """
uniform sampler2D shade_map : source_color, hint_default_white, filter_linear_mipmap;
uniform sampler2D shift_map : hint_default_white, filter_linear_mipmap;
uniform sampler2D rim_map : source_color, hint_default_white, filter_linear_mipmap;
uniform sampler2D cap_map : source_color, hint_default_black, filter_linear_mipmap;
uniform sampler2D emit_map : source_color, hint_default_white, filter_linear_mipmap;
uniform sampler2D bump_map : hint_normal, filter_linear_mipmap;
uniform float bump;
uniform vec4 shade;
uniform vec4 rim;
uniform vec4 cap;
uniform vec4 glow;
uniform vec4 edge;
uniform vec3 ramp;
varying vec3 dark;
varying vec3 bright;
varying float bias;
varying vec3 sheen;
void fragment() {
	if (fade_pixel(FRAGCOORD.xy)) { discard; }
	vec2 uv = coord(UV);
	vec4 base = texture(base_map,uv) * lit;
	@ALPHA@
	bright = base.rgb;
	ALBEDO = bright * .8;
	ROUGHNESS = 1.;
	if (!FRONT_FACING) { NORMAL = -NORMAL; }
	NORMAL_MAP = texture(bump_map,uv).rgb;
	NORMAL_MAP_DEPTH = bump;
	dark = texture(shade_map,uv).rgb * shade.rgb;
	bias = ramp.x + texture(shift_map,uv).r * ramp.z;
	vec3 x = normalize(vec3(VIEW.z,0.,-VIEW.x));
	vec2 mc = vec2(dot(x,NORMAL),-dot(cross(VIEW,x),NORMAL)) * .495 + .5;
	float f = pow(clamp(1. - dot(NORMAL,VIEW) + edge.x,0.,1.),max(.001,edge.y));
	sheen = (texture(cap_map,mc).rgb * cap.rgb + rim.rgb * f) * texture(rim_map,uv).rgb;
	EMISSION = glow.rgb * texture(emit_map,uv).rgb + sheen * (1. - edge.z);
}
void light() {
	float nl = dot(NORMAL,LIGHT) + bias;
	float band = clamp(.5 + .5 * nl / max(1.-ramp.y,.001),0.,1.);
	vec3 tint = mix(dark,bright,band) + sheen * edge.z;
	// Directional HDR and indoor lamps have different peak powers in the
	// campus renderer. Compress peak luminance while preserving light hue
	// and cast-shadow attenuation. Avoid multiplying the shade by ALBEDO.
	vec3 irradiance = LIGHT_COLOR / PI;
	float peak = max(max(irradiance.r,irradiance.g),irradiance.b);
	if (LIGHT_IS_DIRECTIONAL) {
		irradiance *= ATTENUATION / (1. + peak * .97);
	} else {
		irradiance *= ATTENUATION * (.32 + .68 * max(dot(NORMAL,LIGHT),0.))
			/ (1. + peak * ATTENUATION * 1.35);
	}
	SPECULAR_LIGHT += tint * irradiance;
}
"""

var textures := {}
var materials := {}
static var _variants := {}

static func v4(value: Variant, fallback: Vector4) -> Vector4:
	var a := Doc.arr(value)
	if a.size() < 3:
		return fallback
	return Vector4(float(a[0]),float(a[1]),float(a[2]),float(a[3]) if a.size() >= 4 else fallback.w)

func _shader(cull: String, alpha: String, zwrite: bool, ink: bool) -> Shader:
	var key := [cull,alpha if alpha in ["MASK","BLEND"] else "OPAQUE",zwrite and alpha=="BLEND",ink]
	if not _variants.has(key):
		var code := "shader_type spatial;\nrender_mode "+cull
		if alpha == "BLEND" and zwrite:
			code += ",depth_draw_always"
		var test := ""
		if alpha == "MASK":
			test = "if (base.a < cutoff) { discard; }"
		elif alpha == "BLEND":
			test = "ALPHA = base.a;"
		var shader := Shader.new()
		var shared:=SHARED.replace("instance uniform float avatar_coverage","uniform float avatar_coverage") if OS.has_feature("web") else SHARED
		shader.code = code+";\n"+shared+(INK if ink else TOON).replace("@ALPHA@",test)
		_variants[key] = shader
	return _variants[key]

func _tex(info: Variant) -> Texture2D:
	var index := Doc.idx(info.get("index")) if info is Dictionary else Doc.idx(info)
	return textures.get(index)

func build(doc: Doc) -> void:
	var images := doc.state.get_images()
	var maps := doc.state.get_textures()
	for i in maps.size():
		var index := maps[i].get_src_image()
		if index >= 0 and index < images.size():
			textures[i] = images[index]
	var items: Array = doc.source.get("materials",[])
	var old := Doc.arr(doc.vrm.get("materialProperties"))
	for i in items.size():
		var legacy := Doc.dict(old[i]) if i < old.size() else {}
		var toon := Doc.dict(Doc.dict(items[i].get("extensions")).get("VRMC_materials_mtoon"))
		if not toon.is_empty() or legacy.get("shader") == "VRM/MToon":
			materials[i] = _make(items[i],toon,legacy)

func _make(src: Dictionary, m: Dictionary, legacy: Dictionary) -> ShaderMaterial:
	var v := Doc.dict(legacy.get("vectorProperties"))
	var f := Doc.dict(legacy.get("floatProperties"))
	var t := Doc.dict(legacy.get("textureProperties"))
	var pbr := Doc.dict(src.get("pbrMetallicRoughness"))
	var mode := str(src.get("alphaMode","OPAQUE"))
	var cull := "cull_disabled" if src.get("doubleSided",false) else "cull_back"
	var write := bool(m.get("transparentWithZWrite",false))
	var queue := int(m.get("renderQueueOffsetNumber",0))
	var width := float(m.get("outlineWidthFactor",0))
	var kind := str(m.get("outlineWidthMode","none"))
	var shift := float(m.get("shadingShiftFactor",0))
	var toony := float(m.get("shadingToonyFactor",.9))
	var uv := Vector4(1,1,0,0)
	var base := Doc.dict(pbr.get("baseColorTexture"))
	var transform := Doc.dict(Doc.dict(base.get("extensions")).get("KHR_texture_transform"))
	var scale := Doc.arr(transform.get("scale"))
	var offset := Doc.arr(transform.get("offset"))
	if scale.size() == 2:
		uv.x = scale[0]
		uv.y = scale[1]
	if offset.size() == 2:
		uv.z = offset[0]
		uv.w = offset[1]
	if not legacy.is_empty():
		var blend := int(f.get("_BlendMode",-1))
		if blend in [0,1,2,3]:
			mode = ["OPAQUE","MASK","BLEND","BLEND"][blend]
			write = blend == 3
		if f.has("_CullMode"):
			cull = ["cull_disabled","cull_front","cull_back"][clampi(int(f._CullMode),0,2)]
		kind = ["none","worldCoordinates","screenCoordinates"][clampi(int(f.get("_OutlineWidthMode",0)),0,2)]
		width = .01 * float(f.get("_OutlineWidth",0))
		queue = int(legacy.get("renderQueue",3000))-3000
		# 0.x stores the lower edge and a fraction of the remaining range.
		var old_shift := float(f.get("_ShadeShift",0))
		var old_toony := float(f.get("_ShadeToony",.9))
		var half_width := .5 * (1. - old_shift) * (1. - old_toony)
		shift = -old_shift - half_width
		toony = 1. - half_width
		var tex_st := v4(v.get("_MainTex"),Vector4(0,0,1,1))
		uv = Vector4(tex_st.z,tex_st.w,tex_st.x,tex_st.y)
		if uv.x == 0 or uv.y == 0:
			uv = Vector4(1,1,0,0)
	var mat := ShaderMaterial.new()
	mat.shader = _shader(cull,mode,write,false)
	mat.render_priority = clampi(queue,-100,100) if mode == "BLEND" else 0
	var common := {
		"base_map":_tex(t.get("_MainTex",base)),
		"scroll_mask":_tex(t.get("_UvAnimMaskTexture",m.get("uvAnimationMaskTexture"))),
		"lit":v4(v.get("_Color",pbr.get("baseColorFactor")),Vector4.ONE),
		"cutoff":float(f.get("_Cutoff",src.get("alphaCutoff",.5))),
		"motion":Vector3(f.get("_UvAnimScrollX",m.get("uvAnimationScrollXSpeedFactor",0)),
			f.get("_UvAnimScrollY",m.get("uvAnimationScrollYSpeedFactor",0)),
			f.get("_UvAnimRotation",m.get("uvAnimationRotationSpeedFactor",0))),
		"uv_transform":uv
	}
	var shift_info := Doc.dict(m.get("shadingShiftTexture"))
	var normal := Doc.dict(src.get("normalTexture"))
	var emissive := Doc.dict(Doc.dict(src.get("extensions")).get("KHR_materials_emissive_strength"))
	var props := {
		"shade_map":_tex(t.get("_ShadeTexture",m.get("shadeMultiplyTexture"))),
		"shift_map":_tex(shift_info),
		"rim_map":_tex(t.get("_RimTexture",m.get("rimMultiplyTexture"))),
		"cap_map":_tex(t.get("_SphereAdd",m.get("matcapTexture"))),
		"emit_map":_tex(t.get("_EmissionMap",src.get("emissiveTexture"))),
		"bump_map":_tex(t.get("_BumpMap",normal)),
		"bump":float(f.get("_BumpScale",normal.get("scale",1))) if _tex(t.get("_BumpMap",normal)) else 0.,
		"shade":v4(v.get("_ShadeColor",m.get("shadeColorFactor")),Vector4.ONE),
		"rim":v4(v.get("_RimColor",m.get("parametricRimColorFactor")),Vector4.ZERO),
		"cap":v4(m.get("matcapFactor"),Vector4.ONE),
		"glow":v4(v.get("_EmissionColor",src.get("emissiveFactor")),Vector4.ZERO) * float(emissive.get("emissiveStrength",1.)),
		"edge":Vector4(f.get("_RimLift",m.get("parametricRimLiftFactor",0)),
			f.get("_RimFresnelPower",m.get("parametricRimFresnelPowerFactor",5)),
			f.get("_RimLightingMix",m.get("rimLightingMixFactor",1)),0),
		"ramp":Vector3(shift,toony,float(shift_info.get("scale",1.)) if not shift_info.is_empty() else 0.)
	}
	for k in common:
		mat.set_shader_parameter(k,common[k])
	for k in props:
		mat.set_shader_parameter(k,props[k])
	if kind != "none" and width > 0:
		var outline := ShaderMaterial.new()
		outline.shader = _shader("cull_front",mode,write,true)
		outline.render_priority = mat.render_priority
		for k in common:
			outline.set_shader_parameter(k,common[k])
		outline.set_shader_parameter("width_map",_tex(t.get("_OutlineWidthTexture",m.get("outlineWidthMultiplyTexture"))))
		outline.set_shader_parameter("width",width)
		outline.set_shader_parameter("screen_width",kind == "screenCoordinates")
		outline.set_shader_parameter("ink",v4(v.get("_OutlineColor",m.get("outlineColorFactor")),Vector4.ZERO))
		outline.set_shader_parameter("mix_ink",float(f.get("_OutlineLightingMix",m.get("outlineLightingMixFactor",1.))))
		mat.next_pass = outline
	return mat
