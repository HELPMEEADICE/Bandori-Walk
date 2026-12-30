extends SceneTree
const Weather=preload("res://scripts/rendering/campus_weather.gd")
const Atmosphere=preload("res://scripts/rendering/atmosphere.gd")
var results:Dictionary={}
var failed:Array=[]

func check(key:String,condition:bool,observed:Variant):
	results[key]=observed
	if not condition:failed.append(key)

func _initialize():
	var w=Weather.new()
	var c=Atmosphere.defaults()
	w.rng.seed=2026
	w.advance(0.,c,"",{},true)
	for month in [6,12]:
		c.month=month
		c.date_day=21
		w.advance(0.,c,"",{},false)
		var a=w.sky
		var duration:float=a.sunset-a.sunrise
		check("daylight"+str(month),duration>14.3 if month==6 else duration<10.,[a.sunrise,a.sunset,a.elevation])
	c.year=2028
	c.month=2
	c.date_day=28
	c.hour=23.99
	c.auto_time=true
	c.time_scale=3600.
	w.advance(.02,c,"",{},false)
	check("leap_day",c.date_day==29 and c.month==2,[c.month,c.date_day,c.hour])
	w.advance(24.,c,"",{},false)
	check("march",c.date_day==1 and c.month==3,[c.month,c.date_day,c.hour])
	c.auto_time=false
	c.hour=12.
	c.transition=6.
	c.weather=10
	var series=[]
	for i in range(600):
		w.advance(1./60.,c,"",{},false)
		if i%60==59:series.append([w.current.cloud,w.current.rain,w.current.wetness,w.current.puddles])
	check("onset",series[0][0]>.25 and series[0][1]==0. and series[3][1]>series[3][2] and series[3][2]>series[3][3] and series[9][3]>.78,series)
	var start:float=w.elapsed
	c.freeze_weather=true
	c.weather=0
	w.advance(12.,c,"",{},false)
	check("freeze",w.elapsed==start and w.current.rain>.95,w.elapsed)
	c.freeze_weather=false
	for i in 600:w.advance(1./60.,c,"",{},false)
	check("drying",w.current.rain<.001 and w.shadow_film>w.current.wetness and w.glass>.01 and w.runoff>.01,[w.current.wetness,w.shadow_film,w.glass,w.runoff])
	var visits=[]
	c.auto_weather=true
	c.weather_period=10.
	for i in range(1200):
		w.advance(.1,c,"",{},false)
		if c.weather not in visits:visits.append(c.weather)
	check("forecast",visits.size()>=3,visits)
	c.auto_weather=false
	for i in range(13):
		c.weather=i
		w.advance(.01,c,"",{},true)
		check("preset"+str(i),w.uid==i and is_equal_approx(w.current.rain,Weather.PRESETS[i][0]),w.current.duplicate())
	var prefs=preload("res://scripts/core/preferences.gd").new()
	prefs.setup(Atmosphere.defaults(),true)
	var other=Weather.new()
	other.restore(w.snapshot(),prefs)
	check("restore",other.current==w.current and other.offset==w.offset and other.elapsed==w.elapsed,other.current)
	var f=FileAccess.open("res://reports/weather/logic.json",FileAccess.WRITE)
	f.store_string(JSON.stringify({"results":results,"failures":failed},"  "))
	print("WEATHER_LOGIC ",results.size()," failures ",failed)
	quit(failed.size())
