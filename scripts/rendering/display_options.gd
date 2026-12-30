extends RefCounted
## All viewport toggles take effect on the active window. Headless tests never claim GPU metrics.
var window:Window
var settings:Dictionary
var attributes:=CameraAttributesPractical.new()
var throttled:=false
var mobile:=RenderingServer.get_current_rendering_method()=="mobile"
var _timer:=0.
var _budget:=0.
var _samples:=0
var _measured:=false
var _applied:Dictionary={}

func setup(win:Window,config:Dictionary,camera:Camera3D) -> void:
	window=win
	settings=config
	camera.attributes=attributes
	_measured=RenderingServer.get_rendering_device()!=null
	if _measured:
		RenderingServer.viewport_set_measure_render_time(window.get_viewport_rid(),true)
		if not mobile:window.min_size=Vector2i(720,450)
	apply()
	depth()

func changed(key:String) -> bool:
	var flag:bool=_applied.get(key)!=settings[key]
	_applied[key]=settings[key]
	return flag

func apply() -> void:
	if not _measured:return
	if OS.has_feature("web"):
		settings.occlusion=false
		settings.msaa=0
	if not mobile and changed("fullscreen"):
		window.mode=Window.MODE_FULLSCREEN if settings.fullscreen else Window.MODE_WINDOWED
		_applied.erase("resolution")
	if not mobile and changed("resolution") and not settings.fullscreen:
		var size_:Vector2i=settings.resolution
		if window.size!=size_:
			window.size=size_
			var rect:=DisplayServer.screen_get_usable_rect(window.current_screen)
			window.position=rect.position+Vector2i(Vector2(rect.size-size_)*.5).max(Vector2i.ZERO)
	if changed("vsync"):DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if settings.vsync else DisplayServer.VSYNC_DISABLED)
	if changed("fps_limit"):Engine.max_fps=settings.fps_limit
	# Retire the temporal upscaler before toggling TAA/MSAA in another preset.
	if not settings.fsr2 and window.scaling_3d_mode==Viewport.SCALING_3D_MODE_FSR2:
		window.scaling_3d_mode=Viewport.SCALING_3D_MODE_BILINEAR
	if changed("msaa"):window.msaa_3d=settings.msaa
	if not mobile and changed("taa"):window.use_taa=settings.taa
	if changed("fxaa"):window.screen_space_aa=Viewport.SCREEN_SPACE_AA_FXAA if settings.fxaa else Viewport.SCREEN_SPACE_AA_DISABLED
	if changed("deband"):window.use_debanding=settings.deband
	var refresh:=changed("fsr")
	refresh=changed("fsr2") or refresh
	if refresh:
		window.scaling_3d_mode=Viewport.SCALING_3D_MODE_FSR2 if settings.fsr2 and not mobile else (Viewport.SCALING_3D_MODE_FSR if settings.fsr else Viewport.SCALING_3D_MODE_BILINEAR)
		window.fsr_sharpness=.43
	if changed("dynamic_scale"):
		_applied.erase("render_scale")
		_timer=-.5
		_budget=0.
		_samples=0
	if changed("render_scale"):window.scaling_3d_scale=settings.render_scale
	if changed("anisotropy"):window.anisotropic_filtering_level=settings.anisotropy
	if changed("occlusion"):window.use_occlusion_culling=settings.occlusion
	if changed("lod_bias"):window.mesh_lod_threshold=1.6/maxf(.1,settings.lod_bias)
	if changed("shadow_quality"):
		var quality:int=settings.shadow_quality
		RenderingServer.directional_shadow_atlas_set_size([2048,2048,4096,8192][quality],true)
		RenderingServer.directional_soft_shadow_filter_set_quality([0,1,3,4][quality])
		RenderingServer.positional_soft_shadow_filter_set_quality([0,1,2,3][quality])

		if mobile:return
		RenderingServer.environment_set_ssao_quality([0,1,2,3][quality],quality<2,.55,2,32.,70.)
		RenderingServer.environment_set_ssil_quality([0,1,2,3][quality],quality<3,.6,2,16.,35.)
		RenderingServer.environment_set_ssr_half_size(quality<3)
		RenderingServer.environment_set_volumetric_fog_volume_size([64,80,112,144][quality],[48,56,72,96][quality])

# Prefer GPU timestamps, with a frame-time fallback on Mobile. Require a sustained miss and quantize changes to avoid reallocating every frame.
func adapt(dt:float) -> void:
	if not _measured or not settings.dynamic_scale or window.disable_3d:return
	_timer+=dt
	if _timer<0.:return
	var gpu:=RenderingServer.viewport_get_measured_render_time_gpu(window.get_viewport_rid())
	if gpu<=0. or gpu>200.:
		if not mobile:return
		gpu=dt*1000.
	_budget+=gpu
	_samples+=1
	if _timer<1.0 or _samples<20:return
	var load_ratio:float=(_budget/_samples)*settings.target_fps*.001
	_timer=0.
	_samples=0
	_budget=0.
	var top:float=minf(.68,settings.render_scale) if throttled else settings.render_scale
	var now:=window.scaling_3d_scale
	var target:=minf(now,top)
	if load_ratio>1.035:target=maxf(minf(.6,top),target-.0625)
	elif load_ratio<.75:target=minf(top,now+.0625)
	if absf(target-now)>.001:
		window.scaling_3d_scale=target
		_timer=-.65

func depth() -> void:
	var focus:float=settings.focus_distance
	attributes.dof_blur_far_enabled=settings.dof
	attributes.dof_blur_far_distance=focus+.3
	attributes.dof_blur_far_transition=maxf(.75,focus*.6)
	attributes.dof_blur_near_enabled=settings.dof
	attributes.dof_blur_near_distance=maxf(.06,focus-.32)
	attributes.dof_blur_near_transition=maxf(.05,focus*.26)
	attributes.dof_blur_amount=.12

func add_metrics(info:Dictionary) -> void:
	if not _measured:return
	var id:=window.get_viewport_rid()
	var gpu:=RenderingServer.viewport_get_measured_render_time_gpu(id)
	var cpu:=RenderingServer.viewport_get_measured_render_time_cpu(id)
	if cpu>0:info.cpu_ms=cpu
	if gpu>0:info.gpu_ms=gpu
	var mem:=Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)
	if mem>0:info.vram_mb=mem/1048576.
	info.passes="%d  /  %d"%[window.get_render_info(0,2),window.get_render_info(1,2)]
	info.compiles="%d · %d · %d"%[Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_SURFACE),Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_DRAW),Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_SPECIALIZATION)]
	info.physics_ms=Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)*1000.
	info.triangles=Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
	info.objects=Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)
	info.draw_calls=Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
