class_name WeatherManager
extends RefCounted
## All rates use elapsed seconds. Clock acceleration affects solar time independently.
const Astro=preload("res://scripts/rendering/ephemeris.gd")
const FIELDS:=["rain","rain_speed","wind_direction","wind_speed","cloud","fog_density","wetness","puddles"]
# The first eight indices remain compatible with saved 0.1.2 settings.
const PRESETS:=[
	[0.,12.,20.,1.8,.15,.001,0.,0.],
	[0.,12.,36.,3.2,.55,.0021,0.,0.],
	[0.,12.,42.,4.1,.89,.0036,0.,0.],
	[.25,10.,12.,3.,.76,.0042,.49,.19],
	[.61,14.,-28.,5.4,.91,.0068,.81,.53],
	[.83,17.,-48.,8.6,.97,.009,.94,.78],
	[0.,12.,11.,2.6,.35,.0026,.71,.62],
	[0.,12.,0.,1.25,.78,.048,.27,.11],
	[0.,12.,18.,2.5,.32,.0016,0.,0.],
	[.085,6.,27.,2.1,.71,.004,.34,.06],
	[1.,20.,-52.,12.,1.,.017,1.,.98],
	[.93,18.,-68.,14.,.99,.014,.99,.92],
	[0.,10.,8.,.8,.37,.018,.18,.02]
]
const NEXT:=[[8,1,8],[8,2,9],[1,9,3,4],[4,9,6],[5,3,11],[10,11,4],[8,0,1],[12,2],[0,1,1],[3,6,2],[5,11,6],[10,4,6],[8,7,0]]
var sky=Astro.new()
var current:Dictionary={}
var target:Dictionary={}
var uid:=-1
var elapsed:=0.
var wind:=Vector2.ZERO
var cloud_offset:=Vector2.ZERO
var offset:=Vector2.ZERO
var drift:=Vector2.ZERO
var fall:=0.
var phase:=0.
var glass:=0.
var runoff:=0.
var shadow_film:=0.
var shadow_pool:=0.
var light_direction:=Vector3.UP
var daylight:=1.
var twilight:=0.
var sun_factor:=1.
var flash:=0.
var strike:=Vector2.ZERO
var thunder_queue:Array[Vector2]=[]
var next_strike:=2.
var strike_age:=100.
var forecast:=0.
var age:=0.
var _host
var rng:=RandomNumberGenerator.new()

func bind(host)->void:
	_host=host

func put(c:Dictionary,key:String,value:Variant)->void:
	c[key]=value
	if _host!=null:_host.set_value(key,value)

func assign_preset(index:int,c:Dictionary)->void:
	uid=clampi(index,0,PRESETS.size()-1)
	age=0.
	forecast=0.
	for i in FIELDS.size():put(c,FIELDS[i],PRESETS[uid][i])

func _calendar(dt:float,c:Dictionary)->void:
	var days:=Astro.month_days(c.year,c.month)
	if c.date_day>days:put(c,"date_day",days)
	if c.auto_time and not c.freeze_time and dt>0.:
		var h:float=c.hour+dt*c.time_scale/3600.
		if h>=24.:
			var date:=Time.get_date_dict_from_unix_time(Astro.date_stamp(c)+floori(h/24.)*86400)
			put(c,"year",date.year if date.year<=2099 else 2000)
			put(c,"month",date.month)
			put(c,"date_day",date.day)
		c.hour=fposmod(h,24.)
		if _host!=null:_host.settings.hour=c.hour
	sky.update(c)
	light_direction=sky.sun
	daylight=.18*smoothstep(-.37,-.075,sky.sun.y)+.82*smoothstep(-.166,.188,sky.sun.y)
	twilight=(1.-smoothstep(.034,.41,absf(sky.sun.y-.054)))*smoothstep(-.255,-.05,sky.sun.y)
	sun_factor=smoothstep(-.014,.127,sky.sun.y)*pow(maxf(.01,sky.sun.y)/.86,.34)

func _water(dt:float,c:Dictionary)->void:
	# The water budget has separate fully lit and sheltered reservoirs. The roof
	# horizon test interpolates these per fragment. Rain ends before runoff does.
	var rain:float=current.rain
	var evap:float=c.evaporation*(.38+.024*(c.air_temp+10.)+.047*wind.length())
	var light:=sun_factor*(1.-.87*float(current.cloud))
	for i in 2:
		var film:float=current.wetness if i==0 else shadow_film
		var pool:float=current.puddles if i==0 else shadow_pool
		var dry:float=evap*(.4+light*(1.5 if i==0 else .12))
		var goal:float=target.wetness
		var basin:float=target.puddles
		if uid==6:
			goal*=exp(-age*dry/35.)
			basin*=exp(-age*dry/19.)
		# A manual rain edit adds rain even on clear presets.
		if absf(target.rain-PRESETS[uid][0])>.001:
			goal=maxf(goal,sqrt(rain))
			basin=maxf(basin,rain*.87)
		var manual:bool=target.rain<.002 and uid!=6
		var supply:float=1. if manual or uid==6 else smoothstep(.006,.31,rain)
		var fill_rate:float=(.21+.45*rain)*supply
		film=move_toward(film,goal,dt*(fill_rate if film<goal else dry*.022*(1.-.8*rain)))
		var collect:=fill_rate*.39*(1. if manual else smoothstep(.18,.83,film))
		pool=move_toward(pool,basin,dt*(collect if pool<basin else dry*.016*(1.-.81*rain)))
		if i==0:
			current.wetness=film
			current.puddles=pool
		else:
			shadow_film=film
			shadow_pool=pool
	glass=move_toward(glass,rain,dt*(.73 if glass<rain else .028*evap))
	runoff=move_toward(runoff,rain,dt*(.27 if runoff<rain else .045*evap))

func _storm(dt:float,c:Dictionary)->void:
	strike_age+=dt
	if uid==11 and c.lightning and current.rain>.42:
		next_strike-=dt
		if next_strike<=0.:
			strike_age=0.
			next_strike=rng.randf_range(6.,18.)/float(c.bolt_rate)
			strike=Vector2(rng.randf_range(-PI,PI),rng.randf_range(390.,2900.))
			thunder_queue.append(Vector2(elapsed+strike.y/(331.3+.606*float(c.air_temp)),strike.y))
	else:next_strike=1.3
	flash=(exp(-strike_age*21.)+.52*exp(-absf(strike_age-.145)*38.))*minf(1.,1350./maxf(1.,strike.y)) if c.lightning else 0.
	while not thunder_queue.is_empty() and elapsed>=thunder_queue.front().x:
		var distance:float=thunder_queue.pop_front().y
		if _host!=null:_host.audio_mix.thunder(distance)

func advance(dt:float,c:Dictionary,_school:String,_profile:Dictionary,force:bool)->void:
	_calendar(dt,c)
	if uid<0:
		uid=c.weather
		if uid!=0 and c.cloud==PRESETS[0][4]:assign_preset(uid,c)
	if c.weather!=uid:assign_preset(c.weather,c)
	if c.freeze_weather and not current.is_empty() and not force:return
	if c.auto_weather and dt>0.:
		forecast+=dt
		if forecast>=c.weather_period:
			var options:Array=NEXT[uid]
			var pick:int=options[rng.randi_range(0,options.size()-1)]
			if uid==0 and absf(c.hour-sky.sunrise)<1.6:pick=12
			put(c,"weather",pick)
			assign_preset(pick,c)
	var seconds:=maxf(.32,c.transition)
	age+=dt
	elapsed+=dt
	for key in FIELDS:
		var val:=float(c[key])
		target[key]=val
		if force or not current.has(key):
			current[key]=val
			continue
		if key in ["wetness","puddles"]:continue
		var before:float=current[key]
		var delay:=0.
		if key=="rain" and val>before:delay=.39
		if key=="wind_speed" and val>before:delay=.14
		if key=="cloud" and val<before:delay=.46
		var w:=1.-exp(-5.*dt/seconds*smoothstep(delay,delay+.16,age/seconds))
		current[key]=rad_to_deg(lerp_angle(deg_to_rad(before),deg_to_rad(val),w)) if key=="wind_direction" else lerpf(before,val,w)
		if absf(current[key]-val)<.00001:current[key]=val
	var gust:float=c.gusts*(.17*sin(elapsed*1.07)+.12*sin(elapsed*.423)+.08*sin(elapsed*2.13))
	wind=Vector2.from_angle(deg_to_rad(current.wind_direction)+gust*.28)*float(current.wind_speed)*(1.+gust)
	offset+=wind*dt
	cloud_offset+=wind*dt*float(c.cloud_speed)
	phase+=dt*float(current.rain_speed)
	drift=(offset*.23).posmod(43.)
	fall=fposmod(phase,26.)
	if force:
		shadow_film=current.wetness
		shadow_pool=current.puddles
		glass=current.rain
		runoff=current.rain
	else:_water(dt,c)
	_storm(dt,c)

func cell(p:Vector2)->float:
	var i:=p.posmod(251.)
	var v:=fposmod(i.x*47.+i.y*113.+i.x*i.y*3.,251.)
	return fposmod(v*v+v*13.,251.)/251.

func noise(p:Vector2)->float:
	var i:=p.floor()
	var f:=p-i
	f=f*f*(Vector2.ONE*3.-2.*f)
	return lerpf(lerpf(cell(i),cell(i+Vector2.RIGHT),f.x),lerpf(cell(i+Vector2.DOWN),cell(i+Vector2.ONE),f.x),f.y)

func obscuration(eye:Vector3)->float:
	var pos:=eye+light_direction*(190.-eye.y)/maxf(.085,light_direction.y)
	var p:=(Vector2(pos.x,pos.z)-cloud_offset)*.0083+Vector2(13.36,41.58)
	var edge:float=.89-.72*current.cloud
	return smoothstep(edge-.11,edge+.115,.69*noise(p)+.31*noise(p*2.63+Vector2(elapsed*.009,17.)))*smoothstep(.015,.14,light_direction.y)

func snapshot()->Dictionary:
	return {"current":current.duplicate(),"cloud":cloud_offset,"wind":offset,"phase":phase,"elapsed":elapsed,
		"glass":glass,"runoff":runoff,"age":age,"forecast":forecast,"shade":Vector2(shadow_film,shadow_pool)}

func restore(saved:Dictionary,prefs)->void:
	if not saved.get("current") is Dictionary:return
	for k in FIELDS:
		if not saved.current.has(k):return
	for k in ["cloud","wind","shade"]:
		if not saved.get(k) is Vector2 or not saved[k].is_finite():return
	for k in ["elapsed","age","phase","forecast","runoff","glass"]:
		if not saved.get(k) is float or not is_finite(saved[k]):return
	for k in FIELDS:current[k]=prefs.validated(k,saved.current[k])
	cloud_offset=saved.cloud
	offset=saved.wind
	elapsed=saved.elapsed
	phase=saved.phase
	age=saved.age
	forecast=saved.forecast
	shadow_film=clampf(saved.shade.x,0.,1.)
	shadow_pool=clampf(saved.shade.y,0.,1.)
	glass=clampf(saved.glass,0.,1.)
	runoff=clampf(saved.runoff,0.,1.)
