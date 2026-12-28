extends RefCounted
## 观察面对应出射方向相同的远场截面。相量的方向与慢放时钟分离。
const Optics=preload("res://physics/diffraction.gd")
const SPEED=0.6
const SCALE=10.0
# 晶格模型、光屏与说明板必须共用相同的第 1 层传播距离。
const ENTRY_LENGTH=3.5
const EXIT_LENGTH=3.9
const REFERENCE_DISTANCE=ENTRY_LENGTH+EXIT_LENGTH

static func period(wavelength:float)->float:
	return SCALE*wavelength/SPEED

static func cursor(time:float,distance:float,wavelength:float)->float:
	return fposmod((time-distance/SPEED)/period(wavelength),1.0)

static func seek(fraction:float,distance:float,wavelength:float)->float:
	return distance/SPEED+clampf(fraction,0.,1.)*period(wavelength)

static func pair_vector(relative:float,other_layer:int)->Array:
	var offset=(other_layer-1)*relative
	return [1.+cos(offset),sin(offset)]

static func displayed_vector(s)->Array:
	if s.lesson=="pair" and not s.propagation:
		return pair_vector(Optics.phase(s.theta,s.d,s.wavelength),s.other_layer)
	return Optics.chain(s.theta,s.d,s.k,s.wavelength)[-1]

static func measure(s,time:float,distance:float)->Dictionary:
	var u=cursor(time,distance,s.wavelength)
	var angle=-TAU*u
	var phi=Optics.phase(s.theta,s.d,s.wavelength)
	var delta=(s.other_layer-1)*phi
	var first=cos(angle)
	var other=cos(angle+delta)
	var chain=Optics.chain(s.theta,s.d,s.k,s.wavelength)
	var tip=chain[-1]
	var mag=sqrt(tip[0]*tip[0]+tip[1]*tip[1])
	return {"u":u,"phase":angle,"relative":phi,"delta":delta,"a":first,"b":other,"sum":first+other,
		"pair_amp":2.0*absf(cos(delta*.5)),"tip":tip,"chain":chain,"amp":mag,
		"phase_k":atan2(tip[1],tip[0]),"value_k":tip[0]*cos(angle)-tip[1]*sin(angle)}
