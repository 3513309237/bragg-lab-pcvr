extends SceneTree
## 无需头显或图形窗口。直接加载项目的实验状态，独立用有限等比级数作对照。
const Lab = preload("res://experiment/Lab.gd")
const Optics = preload("res://physics/diffraction.gd")
var checks := 0
var failures := 0
var worst_error := 0.0
var widths := {}

func verify(ok:bool, label:String):
	checks += 1
	if not ok:
		failures += 1
		if failures <= 20:
			printerr("FAIL ", label)

func close_to(a:float,b:float,tol:float,label:String):
	verify(is_finite(a) and absf(a-b)<=tol, "%s (%.12f / %.12f)" % [label,a,b])

func reference(theta:float, d:float, wavelength:float, n:int) -> float:
	var u := PI*2.0*d*sin(deg_to_rad(theta))/wavelength
	var denominator := sin(u)
	if absf(denominator)<1e-12:
		return 100.0
	return 100.0*pow(sin(n*u)/(n*denominator),2)

func half_height(peak:float, edge:float, layers:int) -> float:
	for step in 52:
		var mid := (peak+edge)*0.5
		if Lab.intensity(mid,.2,.154,layers)>50.0:
			peak=mid
		else:
			edge=mid
	return (peak+edge)*0.5

func check_optics():
	for variable in [["d",.2],["d",.24],["wavelength",.135],["wavelength",.168],["n",8.0],["n",32.0]]:
		var c := Optics.preset(variable[0],variable[1])
		var peak := rad_to_deg(asin(c.wavelength/(2.0*c.d)))
		verify(peak>=15.0 and peak<=27.0,"peak in scan range")
		close_to(Lab.intensity(peak,c.d,c.wavelength,c.n),100.0,1e-10,"peak")
		for signum in [-1.0,1.0]:
			var valley := rad_to_deg(asin(c.wavelength*(1.0+signum/c.n)/(2.0*c.d)))
			verify(valley>=15.0 and valley<=27.0,"valley in scan range")
			close_to(Lab.intensity(valley,c.d,c.wavelength,c.n),0.0,1e-10,"first valley")
		for index in 1201:
			var theta := 15.0+index*0.01
			var result := Lab.intensity(theta,c.d,c.wavelength,c.n)
			var ref := reference(theta,c.d,c.wavelength,c.n)
			worst_error=maxf(worst_error,absf(result-ref))
			close_to(result,ref,1e-8,"independent geometric sum")
			var tip = Lab.chain(theta,c.d,c.n,c.wavelength)[-1]
			close_to(100.0*(tip[0]*tip[0]+tip[1]*tip[1])/(c.n*c.n),ref,1e-8,"phasors")
	verify(Optics.preset("n",0.0).is_empty() and Optics.preset("wavelength",0.0).is_empty(),"unsupported presets")
	var peak_angle:=rad_to_deg(asin(.154/.4))
	var dark_angle:=rad_to_deg(asin(.154*17.0/(.4*16.0)))
	var phase := Lab.phase(dark_angle,.2)
	close_to(dark_angle,Lab.DARK,1e-10,"main valley bound")
	close_to(rad_to_deg(phase),22.5,1e-9,"adjacent phase")
	close_to(2.0+2.0*cos(8*phase),0.0,1e-10,"pair 1 / 9")
	for entry in [[2,1.96157056080646],[8,5.12583089548301],[16,0.0]]:
		var tip = Lab.chain(dark_angle,.2,entry[0])[-1]
		close_to(sqrt(tip[0]*tip[0]+tip[1]*tip[1]),entry[1],1e-9,"partial sum")
	for item in [[8,5.33027590552],[16,2.65130825955],[32,1.32394197665]]:
		var width:=2.*(half_height(peak_angle,27.,item[0])-half_height(peak_angle,15.,item[0]))
		widths[str(item[0])]=width
		close_to(width,item[1],1e-8,"FWHM on 2 theta")
	verify(Lab.deg(2*peak_angle)=="45.29°" and Lab.deg(2*dark_angle)=="48.29°","independent rounding")
	verify(Lab.deg(2*24.15)=="48.30°" and Lab.pct(Lab.intensity(24.15))=="<0.01%","rounded manual input")
	close_to(Lab.intensity(peak_angle,.24),.390625,1e-9,"change d at fixed theta")

func check_flow():
	var s=Lab.new()
	close_to(s.signal_value,.2616040808498198,1e-10,"initial")
	verify(s.best==s.reading() and s.spans.A==[[18.,18.]],"initial sample")
	verify(not s.mark("dark"),"valley requires peak")
	s.adjust(22.0)
	s.adjust(23.50)
	verify(s.best.theta==22.0 and s.best.intensity<52.0,"interpolation cannot create a maximum")
	s.adjust(22.64)
	verify(s.mark("peak") and s.best.theta==22.64 and Lab.pct(s.best.intensity)=="99.998%","first peak")
	s.adjust(21.16)
	verify(not s.mark("dark"),"left valley")
	s.adjust(25.66)
	verify(not s.mark("dark"),"second valley")
	s.adjust(Lab.DARK+.041)
	verify(not s.mark("dark"),"dark tolerance")
	s.adjust(24.15)
	verify(s.mark("dark"),"first valley")
	s.adjust(22.65)
	verify(s.mark("peak") and not s.dark and not s.enter(),"re-mark clears pairing")
	s.adjust(24.15)
	verify(s.mark("dark") and s.attempts.size()==8 and s.best.theta==22.64,"history and maximum")
	close_to(s.delta,1.5,1e-10,"personal delta")
	var spans=s.spans.duplicate(true)
	var best=s.best
	s.recall(1)
	verify(s.theta==22.64 and s.spans==spans and s.best==best,"recall")
	s.enter()
	s.arrive()
	verify(s.snapshot==s.dark and s.theta==24.15 and s.k==2,"entry")
	s.adjust(22.65)
	s.reveal(14)
	s.step(-1)
	s.result()
	verify(s.stage=="micro" and not s.observed_dark and not s.restored,"early movement cannot skip observation")
	s.reveal(-8)
	verify(s.return_dark() and s.k==8 and not s.observed_dark,"return while at eight")
	verify(s.signal_value==s.dark.intensity and s.spans==spans,"reveal does not alter detector")
	s.point_at(7)
	verify(s.hover==7,"visible point")
	s.point_at(9)
	verify(s.hover==0,"hidden point")
	s.reveal(8)
	verify(s.observed_dark and not s.restored and s.signal_value==s.dark.intensity,"observed personal dark")
	s.adjust(22.64,"replay")
	s.step(-1)
	s.result()
	verify(s.stage=="micro" and not s.restored,"replay cannot restore")
	verify(s.return_dark() and s.k==16 and s.observed_dark and s.theta==s.snapshot.theta,"return to full stack")
	s.adjust(22.64,"fine")
	verify(s.restored and s.restored.theta==22.64 and s.best==best,"manual restoration")
	s.adjust(22.1,"wheel")
	s.result()
	verify(s.stage=="micro" and not s.restored,"leaving peak")
	s.adjust(22.64,"fine")
	s.reveal(-1)
	s.reveal(1)
	s.step(-1)
	verify(not s.observed_dark and not s.restored,"revealing away from valley")
	s.return_dark()
	s.adjust(22.64374,"wheel")
	s.result()
	verify(s.stage=="result" and s.best==best and s.delta>1.49 and s.spans==spans,"personal measurement unchanged")
	s.preview(.24)
	verify(s.spans==spans and s.best==best,"spacing preview")
	s.confirm()
	s.predict("右")
	verify(s.best.sample=="B" and s.best.theta==s.theta,"B independent maximum")
	s.adjust(18.71)
	verify(s.mark("peak") and s.stage=="bresult" and s.shift<0.0 and s.spans.A==spans.A and s.best.theta==18.71,"B peak")
	s.reset()
	verify(s.best==s.reading() and not s.attempts and not s.restored and not s.observed_dark and not s.snapshot,"reset")

func _init():
	check_optics()
	check_flow()
	print(JSON.stringify({"checks":checks,"failures":failures,"maxErrorPercentPoints":worst_error,"fwhmTwoThetaDegrees":widths,"type":"Godot independent numerical and lab state checks"},"",true,true))
	quit(0 if failures==0 else 1)
