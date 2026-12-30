extends RefCounted
## Physical sliders in SI units. Weather is independent of room selection.
const FIELDS := ["rain","rain_speed","wind_direction","wind_speed","cloud","fog_density","wetness","puddles"]
const PRESETS := [
	[.0,12.,20.,1.8,.15,.001,.0,.0],
	[.0,12.,36.,3.2,.46,.0021,.0,.0],
	[.0,12.,42.,4.1,.85,.0036,.0,.0],
	[.25,10.,12.,3.0,.79,.0042,.49,.19],
	[.61,14.,-28.,5.4,.93,.0068,.81,.53],
	[1.,19.5,-48.,10.9,1.,.012,.99,.94],
	[.0,12.,11.,2.6,.43,.0036,.71,.62],
	[.0,12.,0.,1.25,.78,.036,.27,.11]
]
const ANCHORS := {"hanasakigawa":12.,"haneoka":9.60,"tsukinomori":9.58}
var current := {}
var target := {}
var uid := -1
var elapsed := 0.
var wind := Vector2.ZERO
var drift := Vector2.ZERO
var fall := 0.
var phase := 0.
var light_direction := Vector3.UP
var daylight := 1.
var twilight := 0.
var sun_factor := 1.
var _host


func bind(host) -> void:
	_host=host

func assign_preset(index: int, config: Dictionary) -> void:
	uid=clampi(index,0,PRESETS.size()-1)
	for i in FIELDS.size():
		var key: String=FIELDS[i]
		var value:float=PRESETS[uid][i]
		config[key]=value
		if _host!=null:
			_host.set_value(key,value)

func advance(delta: float, config: Dictionary, school: String, profile: Dictionary, force: bool) -> void:
	var hour:=float(config.hour)
	if config.auto_time and not config.freeze_time and delta>0.:
		hour=fposmod(hour+delta*float(config.time_scale)/3600.,24.)
		config.hour=hour
		if _host!=null:
			_host.set_value("hour",hour)

	var preset:=clampi(int(config.weather),0,PRESETS.size()-1)
	if uid<0:
		# Do not overwrite individually saved custom weather on startup.
		var custom:=false
		for i in FIELDS.size():
			if not is_equal_approx(float(config[FIELDS[i]]),float(PRESETS[0][i])):
				custom=true
		if not custom and preset!=0:assign_preset(preset,config)
		uid=preset
	if preset!=uid:assign_preset(preset,config)
	var seconds:=maxf(float(config.transition),0.)
	var transition_weight:=1. if force or seconds<.001 else (1.-exp(-4.6*delta/seconds))
	for key in FIELDS:
		var value:=float(config[key])
		target[key]=value
		if force or not current.has(key):
			current[key]=value
		elif not config.freeze_weather:
			var before:float=current[key]
			var weight:=transition_weight
			if key in ["wetness","puddles"] and before>value and seconds>0.:
				weight=1.-exp(-2.2*delta/seconds)
			if key=="wind_direction":
				current[key]=rad_to_deg(lerp_angle(deg_to_rad(before),deg_to_rad(value),weight))
			else:
				current[key]=lerpf(before,value,weight)
			if absf(current[key]-value)<.000001:current[key]=value
	var angle:=deg_to_rad(float(current.wind_direction))
	wind=Vector2(cos(angle),sin(angle))*float(current.wind_speed)
	if not config.freeze_weather:
		elapsed+=delta
		# Rebase only by whole emitter periods, keeping the scene steady through long sessions.
		drift=(drift+wind*delta*.23).posmod(43.)
		fall=fposmod(fall+delta*float(current.rain_speed),26.)
		phase=fposmod(phase+delta*float(current.wind_speed),1./.00046)
	_calculate_sun(hour,config,school,profile)

func _calculate_sun(hour: float, config: Dictionary, school: String, profile: Dictionary) -> void:
	var c=profile.get("sun_direction",[.12664,.90458,.40706])
	var source:=Vector3(c[0],c[1],c[2]).normalized()
	var anchor:float=ANCHORS.get(school,12.)
	var src_elev:=rad_to_deg(asin(clampf(source.y,-1.,1.)))
	var src_az:=rad_to_deg(atan2(source.x,source.z))
	var pos:=clampi(int(config.season),0,3)
	var pitch:float=[0.,10.,-6.,-20.][pos]
	var period:float=[12.2,14.,11.6,9.75][pos]
	var offset:=absf(hour-12.)
	var phase0:float=PI*offset/period
	if offset>period*.5:
		phase0=PI*(.5+(offset-period*.5)/(24.-period))
	var anchor_phase:float=PI*(anchor-12.)/12.2
	var elev:float=(64.+pitch)*cos(phase0)+(src_elev-64.*cos(anchor_phase))*exp(-pow((hour-anchor)/2.82,2.))
	var az:float=(12.-hour)*15.+src_az-(12.-anchor)*15.
	if config.sun_manual:
		elev=float(config.sun_elevation)
		az=float(config.sun_azimuth)
	var h:=deg_to_rad(clampf(elev,-89.8,89.8))
	var a:=deg_to_rad(az)
	light_direction=Vector3(sin(a)*cos(h),sin(h),cos(a)*cos(h)).normalized()
	# Indirect light and the high clouds brighten before the solar disc crosses the horizon.
	daylight=.18*smoothstep(-.402,-.08,light_direction.y)+.82*smoothstep(-.19,.194,light_direction.y)
	twilight=(1.-smoothstep(.044,.462,absf(light_direction.y-.066)))*smoothstep(-.29,-.058,light_direction.y)
	sun_factor=smoothstep(-.019,.157,light_direction.y) * clampf(pow(maxf(light_direction.y,.018)/source.y,.324),.28,1.24)
