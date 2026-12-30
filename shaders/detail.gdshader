shader_type spatial;
render_mode cull_disabled, diffuse_lambert, specular_schlick_ggx;
#define BW_DETAIL
#include "res://shaders/climate.gdshaderinc"
#include "res://shaders/roof.gdshaderinc"
#include "res://shaders/pigment.gdshaderinc"
#include "res://shaders/opaque.gdshaderinc"
