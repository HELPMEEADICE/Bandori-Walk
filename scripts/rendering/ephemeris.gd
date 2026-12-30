extends RefCounted
## JST. +X east, -Z north. NOAA fractional-year approximation, lunar mean synodic orbit.
const LAT:=35.6762*PI/180.
const EAST:=139.6503
const SYNODIC:=29.530588853
var sun:=Vector3.UP
var moon:=Vector3.DOWN
var sunrise:=6.
var sunset:=18.
var phase:=0.
var elevation:=0.
var azimuth:=0.
var ordinal:=0
var midnight:=0

static func date_stamp(c:Dictionary)->int:
	return Time.get_unix_time_from_datetime_dict({"year":c.year,"month":c.month,"day":1})+86400*(int(c.date_day)-1)

static func month_days(y:int,m:int)->int:
	if m==2 and y%4==0 and (y%100!=0 or y%400==0):return 29
	return [31,28,31,30,31,30,31,31,30,31,30,31][m-1]

func horizon(ha:float,dec:float)->Vector3:
	var x:=cos(dec)*cos(ha)
	return Vector3(-cos(dec)*sin(ha),sin(LAT)*sin(dec)+cos(LAT)*x,sin(LAT)*x-cos(LAT)*sin(dec))

func update(c:Dictionary)->void:
	midnight=date_stamp(c)
	ordinal=roundi((midnight-Time.get_unix_time_from_datetime_dict({"year":c.year,"month":1,"day":1}))/86400.)
	var j:float=ordinal+(c.hour-12.)/24.
	var a:=TAU*j/(366. if month_days(c.year,2)==29 else 365.)
	var eq:=229.18*(.000075+.001868*cos(a)-.032077*sin(a)-.014615*cos(2.*a)-.040849*sin(2.*a))
	var dec:=.006918-.399912*cos(a)+.070257*sin(a)-.006758*cos(2.*a)+.000907*sin(2.*a)-.002697*cos(3.*a)+.00148*sin(3.*a)
	var noon:=12.-(eq+4.*(EAST-135.))/60.
	var arc:=acos((cos(deg_to_rad(90.833))-sin(LAT)*sin(dec))/(cos(LAT)*cos(dec)))*12./PI
	sunrise=noon-arc
	sunset=noon+arc
	var ha:=PI*(float(c.hour)-noon)/12.
	sun=horizon(ha,dec)
	# Reference new moon 2000-01-06 18:14 UTC. Approximate declination with inclined ecliptic.
	var days:=(midnight-947182440)/86400.+(float(c.hour)-9.)/24.
	phase=fposmod(days/SYNODIC+float(c.moon_offset),1.)
	var lon:=a-1.39+phase*TAU
	moon=horizon(ha-TAU*phase,asin(.3978*sin(lon))+.089*sin(lon+days*.000924))
	if c.sun_manual:
		var alt:=deg_to_rad(clampf(c.sun_elevation,-89.9,89.9))
		var az:=deg_to_rad(c.sun_azimuth)
		sun=Vector3(sin(az)*cos(alt),sin(alt),-cos(az)*cos(alt))
	elevation=rad_to_deg(asin(sun.y))
	azimuth=fposmod(rad_to_deg(atan2(sun.x,-sun.z)),360.)
