extends CompositorEffect
## Test-only Forward+ depth readback. A read-only pass copies resolved depth to
## tightly packed float32 metres (camera Z distance). The colour buffer is untouched.

const KERNEL := """
#version 450
layout(local_size_x=8,local_size_y=8,local_size_z=1) in;
layout(set=0,binding=0) uniform sampler2D source_depth;
layout(set=0,binding=1,std430) restrict writeonly buffer Pixels { float value[]; } metres;
layout(push_constant,std430) uniform Lens { vec2 clips; vec2 dims; } lens;
void main() {
    ivec2 q = ivec2(gl_GlobalInvocationID.xy);
    if (any(greaterThanEqual(q,ivec2(lens.dims)))) return;
    float z = texelFetch(source_depth,q,0).r;
    float n = lens.clips.x, f = lens.clips.y;
    metres.value[q.y*int(lens.dims.x)+q.x] = z <= 0.0 ? 0.0 : n*f/(n + z*(f-n));
}
"""
var _armed := false
var _clips := Vector2.ZERO
var _lock := Mutex.new()
var _ready_bytes := PackedByteArray()
var _dims := Vector2i.ZERO
var _error := ""
var _previous: Compositor


func _init() -> void:
	effect_callback_type = EFFECT_CALLBACK_TYPE_POST_OPAQUE
	access_resolved_depth = true


func install(camera: Camera3D) -> void:
	_previous = camera.compositor
	var stack := Compositor.new()
	var layers: Array[CompositorEffect] = []
	if _previous != null:
		layers.assign(_previous.compositor_effects)
	layers.append(self)
	stack.compositor_effects = layers
	camera.compositor = stack


func remove(camera: Camera3D) -> void:
	camera.compositor = _previous
	_previous = null


func capture(camera: Camera3D, path: String) -> bool:
	if camera.projection != Camera3D.PROJECTION_PERSPECTIVE:
		push_error("Only perspective captures are supported.")
		return false
	_lock.lock()
	_clips = Vector2(camera.near, camera.far)
	_ready_bytes.clear()
	_error = ""
	_armed = true
	_lock.unlock()
	for attempt in range(24):
		await RenderingServer.frame_post_draw
		_lock.lock()
		var done := not _ready_bytes.is_empty() or not _error.is_empty()
		_lock.unlock()
		if done:
			break
	_lock.lock()
	var bytes := _ready_bytes
	var dims := _dims
	var error := _error
	_armed = false
	_lock.unlock()
	if not error.is_empty() or bytes.is_empty():
		push_error("Depth readback failed: " + (error if not error.is_empty() else "timeout"))
		return false
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_buffer(bytes)
	file.close()
	var metadata := {"width":dims.x, "height":dims.y, "near":camera.near, "far":camera.far,
		"fov":camera.fov, "encoding":"linear camera distance in metres, 0 for sky, little-endian float32"}
	var info := FileAccess.open(path + ".json", FileAccess.WRITE)
	if info == null:
		return false
	info.store_string(JSON.stringify(metadata, "  "))
	info.close()
	return true


func _render_callback(pass_kind: int, data: RenderData) -> void:
	if pass_kind != effect_callback_type:
		return
	_lock.lock()
	var should_capture := _armed
	var clips := _clips
	_armed = false
	_lock.unlock()
	if not should_capture:
		return
	var rd := RenderingServer.get_rendering_device()
	var buffers := data.get_render_scene_buffers() as RenderSceneBuffersRD
	var dimensions := buffers.get_internal_size()
	var depth := buffers.get_depth_layer(0, false)
	var src := RDShaderSource.new()
	src.source_compute = KERNEL
	var spirv := rd.shader_compile_spirv_from_source(src, true)
	if not spirv.compile_error_compute.is_empty():
		_lock.lock()
		_error = spirv.compile_error_compute
		_lock.unlock()
		return
	var shader := rd.shader_create_from_spirv(spirv, "BandoriWalkDepthCopy")
	var pipeline := rd.compute_pipeline_create(shader)
	var output := rd.storage_buffer_create(dimensions.x * dimensions.y * 4)
	var sampler := rd.sampler_create(RDSamplerState.new())
	var input_depth := RDUniform.new()
	input_depth.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
	input_depth.binding = 0
	input_depth.add_id(sampler)
	input_depth.add_id(depth)
	var output_bytes := RDUniform.new()
	output_bytes.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
	output_bytes.binding = 1
	output_bytes.add_id(output)
	var uniforms := rd.uniform_set_create([input_depth, output_bytes], shader, 0)
	var push := PackedFloat32Array([clips.x, clips.y, dimensions.x, dimensions.y]).to_byte_array()
	var commands := rd.compute_list_begin()
	rd.compute_list_bind_compute_pipeline(commands, pipeline)
	rd.compute_list_bind_uniform_set(commands, uniforms, 0)
	rd.compute_list_set_push_constant(commands, push, push.size())
	rd.compute_list_dispatch(commands, ceili(float(dimensions.x) / 8.0), ceili(float(dimensions.y) / 8.0), 1)
	rd.compute_list_end()
	var bytes := rd.buffer_get_data(output)
	for handle in [uniforms, output, sampler, pipeline, shader]:
		if handle.is_valid():
			rd.free_rid(handle)
	_lock.lock()
	_dims = dimensions
	_ready_bytes = bytes
	_lock.unlock()

