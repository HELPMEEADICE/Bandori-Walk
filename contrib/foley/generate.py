"""Procedural close-perspective Foley bank for Bandori Walk. No sample inputs."""
from pathlib import Path
import hashlib, json
import numpy as np
import soundfile as sf
from scipy import signal as sig

RATE = 48000
PI2 = 2*np.pi
ROOT = Path(__file__).resolve().parent
OUT = ROOT / "runtime"
SEED = 120712
rng = np.random.default_rng(SEED)
u = rng.uniform
spectrum = {}
OUT.mkdir(exist_ok=True)

def timeline(sec):
    return np.arange(round(sec*RATE))/RATE

def rms(a):
    return np.sqrt(np.mean(a*a))

def noise(t, lo, hi, order=2):
    coeffs = sig.butter(order, [lo, hi], btype="bandpass", fs=RATE, output="sos")
    y = sig.sosfilt(coeffs, rng.standard_normal(t.size+512))[512:]
    return y/rms(y)

def env(t, attack, decay):
    e = -np.expm1(-t/attack)*np.exp(-t/decay)
    return e/e.max()

def mix(out, wave, at, gain):
    i = round(at*RATE)
    if i >= len(out):
        return
    count = min(len(out)-i, len(wave))
    out[i:i+count] += gain*wave[:count]

def modes(t, hz, decay, attack=.0005, spread=.018):
    """Short, inharmonic resonances with micro-detuning and faster treble absorption."""
    y = np.zeros_like(t)
    for i, f in enumerate(hz):
        p = i / len(hz)
        r = decay*u(.85,1.25)/(1 + 1.3*p)
        tone = np.sin(PI2*t*f*u(1-spread,1+spread)+u(0,PI2))
        # Broad, neighbouring modes of nonuniform materials reduce bell-like ringing.
        lo = f*(.72 if decay<.05 else .84)
        vibration = noise(t,lo,f*1.28,1)
        y += (.45*tone+.86*vibration)*env(t, attack, r)/(1+p*.6)
    return y/np.sqrt(len(hz))

def hit(lo, hi, decay, attack=.0007):
    t = timeline(7*decay+attack*4)
    return noise(t,lo,hi)*env(t,attack,decay)

def drop(size):
    # Air cavity pinch-off: a short upward chirp mixed with its splash.
    f = u(900, 3800)/size
    d = u(.0025,.0075)*size
    t = timeline(6*d)
    return env(t,.0004,d)*(.84*np.sin(PI2*f*t*(1+.053*t/d))+.21*noise(t,1000,7800))

def grains(y, start, length, count, kind, gain):
    """Asynchronous micro-contacts of grains, stems or droplets."""
    for _ in range(count):
        p = rng.beta(1.3,2.6)
        if kind == "water":
            z = drop(u(.6,1.65))
        elif kind == "rock":
            f = u(760,4200)
            d = u(.0012,.006)
            z = hit(f*.6, f*1.9, d, .00018)
            z += .8*modes(np.arange(len(z))/RATE,[f,1.63*f],d,.0001)
        elif kind == "stem":
            z = hit(u(800,2500),u(4100,9400),u(.002,.013),u(.0003,.003))
        elif kind == "sand":
            z = hit(1700,u(3800,9100),u(.0004,.0025),.00022)
        elif kind == "earth":
            z = hit(u(140,440),u(610,1400),u(.002,.008),.0004)
        mix(y,z,start+length*p,gain*u(.23,1.0)*(1-p*.6))

def rub(dur, lo, hi, rough, rise=.42):
    t = timeline(dur)
    p = np.interp(t,[0,rise*dur,dur],[0,.5,1])
    texture = np.exp(np.clip(rough*noise(t,23,129),-1.4,1.2))
    return np.sin(np.pi*p)**1.6*noise(t,lo,hi)*texture

def sole(t, stiffness, mass):
    f = u(85,114)/mass
    d = u(.022,.036)*mass
    # Deforming shoe, short heel tap, then broadband body resonance.
    phase = (f*.77*t+f*.012*(1-np.exp(-t/.009)))
    return ((.7*np.sin(PI2*phase)+.39*noise(t,60,175))*env(t,.002,d)
        + .49*noise(t,145,380)*env(t,.001,.022*mass)
        + stiffness*(.41*noise(t,530,1740)*env(t,.001,.014)
        + .26*noise(t,1700,7100)*env(t,.00057,.009)))

def step(surface):
    # Impact strength, mass, resonant modes, modal decay, modal gain, sole scuff.
    stiff, mass, freqs, decay, resonance, scuff = {
        "asphalt": (.72,1.1,[180,286,537,717],.013,.27,.19),
        "concrete": (1.08,1.0,[230,471,620,893,1310],.022,.48,.092),
        "stone": (1.2,.96,[307,518,840,1230,1650,2240],.031,.62,.106),
        "tile": (1.4,.87,[439,899,1368,2108,2900,3880],.032,.55,.079),
        "wood": (.75,1.17,[112,184,237,377,492,730,1322],.057,.96,.068),
        "rubber": (.37,1.12,[182,304,459,653],.016,.44,.13),
        "metal": (1.13,1.0,[213,442,679,1070,1742,2433,3321],.081,.89,.093),
        "soil": (.25,1.16,[108,170,254],.015,.23,.16),
        "grass": (.18,1.27,[124,208,317],.014,.18,.18),
        "gravel": (.49,1.1,[159,351,480],.014,.33,.20),
        "wet": (.79,1.0,[189,429,631,818],.024,.42,.17),
        "puddle": (.43,1.12,[164,271,417],.02,.32,.2)
    }[surface]
    t = timeline(max(.36, .13+6*decay))
    y = np.zeros_like(t)
    toe = u(.047,.098)
    # Initial tread and heel-to-forefoot transfer. Preserve onset for gait sync.
    for pos, scale, weight in [(.002,1.,1.),(toe,u(.35,.71),u(.79,1.02))]:
        mix(y,sole(t,stiff*u(.68,1.14),mass*weight),pos,scale)
        mix(y,modes(t,freqs,decay),pos+.0006,scale*resonance*(.8+.2*weight))
        if surface=="tile":
            mix(y,np.sin(PI2*1112*t)*env(t,.0008,.026),pos+.001,.24*scale)
            mix(y,np.sin(PI2*2215*t)*env(t,.001,.019),pos+.001,.19*scale)
        if surface=="stone":
            mix(y,hit(423,1640,.009,.0004),pos+.015,.23*scale)
        mix(y,rub(u(.078,.159),715,u(1870,4320),.25,.24),max(0,pos-.01),scuff*scale)
    if surface == "asphalt":
        grains(y, 0, .088, 35, "sand", .32)
        grains(y, toe, .103, 32, "sand", .27)
        grains(y, .009, .186, 13, "earth", .22)
    elif surface == "concrete":
        grains(y, .011, .109, 13, "sand", .16)
    elif surface == "stone":
        mix(y,hit(900,2760,.014),toe,.16)
        grains(y, .005, .123, 15, "rock", .11)
    elif surface in ("tile","rubber","wood"):
        # A brief, textured sole catch, its pitch motion depends on shear.
        if surface != "wood" or u()<.4:
            v = timeline(u(.029,.068))
            f = u(690,1440) if surface != "wood" else u(280,510)
            q = np.linspace(0,1,len(v))
            phase = PI2*f*np.cumsum(1+u(-.31,.33)*q + .04*noise(v,30,240))/RATE
            rasp = (.56*np.sin(phase)+.21*np.sin(phase*2)+.53*noise(v,.88*f,1.49*f))
            level = {"rubber":.39,"tile":.18,"wood":.12}[surface]
            mix(y,rasp*np.sin(q*np.pi)**2,toe+u(.008,.037),level*u(.7,1.24))
        if surface == "wood":
            mix(y,hit(168,334,.038,.0021),.006,.33)
            for f in [163,217,303]:
                mix(y,np.sin(PI2*t*f*u(.975,1.025))*env(t,.003,.049),.009,.41)
            for p in sorted(u(.01,.139,5)):
                mix(y,hit(490,1310,.009),p,.11)
    elif surface == "metal":
        mix(y,modes(t,[480,953,1907,2871,4243],.096),.008,.30)
        for f in [563,1363,2489,3534]:
            mix(y,np.sin(PI2*t*f*u(.995,1.005))*env(t,.001,.086),.006,.24)
        mix(y,hit(430,2690,.026),toe+.009,.14)
    elif surface == "soil":
        grains(y,0,.14,52,"earth",.43)
        grains(y,toe,.195,37,"sand",.24)
        mix(y,rub(.159,271,1720,.4,.3),.002,.29)
    elif surface == "grass":
        grains(y,0,.155,57,"stem",.24)
        grains(y,toe,.249,42,"stem",.21)
        grains(y,.019,.209,23,"earth",.36)
        mix(y,rub(.259,1300,5350,.38,.35),.014,.158)
    elif surface == "gravel":
        for p in (0,toe):
            grains(y,p,.238,32,"rock",.59)
            grains(y,p,.129,23,"earth",.54)
            grains(y,p,.132,31,"sand",.29)
    elif surface in ("wet","puddle"):
        splash = 1. if surface=="puddle" else .42
        for p in (0,toe):
            grains(y,p,.20,round(55*splash),"water",.72*splash)
            mix(y,hit(710,6590,.025,.003),p,.35*splash)
            mix(y,rub(.107,360,1780,.27),p+.009,.33*splash)
        if splash == 1.:
            mix(y,drop(4.),.022,.73)
            for pos in u(.12,.294,12):
                mix(y,drop(u(1.9,4.2)),pos,u(.23,.48))
            mix(y,drop(6.),toe,.92)
            grains(y,.1,.265,34,"water",.35)
    return y
def click(freqs, decay=.017, dull=1., edge=.45):
    t = timeline(7*decay)
    y = modes(t, freqs, decay, .00026)
    mix(y,hit(1200,8800,.002,.00013),0,edge)
    mix(y,hit(160,610,.008,.00052),.00049,dull)
    return y

def ring(y, at, freqs, decay, level):
    t = timeline(6*decay)
    for f in freqs:
        mix(y,np.sin(PI2*t*f)*env(t,.00048,decay),at,level)

def controls(name):
    y = np.zeros_like(timeline(.38))
    if name == "button":
        pl = [570,1230,2650,3370]
        mix(y,click(pl,.008,.46),.001,.87)
        mix(y,click(pl,.012,.56),.009,.6)
        mix(y,click(pl,.007,.35),.089,.32)
    elif name == "switch":
        pl = [810,1160,2700,4220]
        mix(y,click(pl,.006,.32,.9),.001,.6)
        mix(y,click(pl,.011,.61,.86),.021,1.)
        mix(y,click(pl,.008,.27),.026,.38)
        mix(y,hit(344,730,.018),.022,.24)
    else:
        # Handle spring, latch and strike plate do not share the same material.
        spindle = [471,702,1659,2668,3703]
        plate = [616,929,1461,2402,3477]
        if name == "handle":
            mix(y,click(spindle,.024),.001,.66)
            mix(y,rub(.098,583,3407,.32),.023,.24)
            mix(y,click(plate,.016),.053,.81)
            mix(y,click(spindle,.032),.109,.69)
            mix(y,click(plate,.012),.124,.44)
            ring(y,.056,[821,2216,3814],.028,.23)
        else:
            mix(y,click(plate,.018),.001,.69)
            mix(y,hit(1109,6290,.021),.009,.19)
            mix(y,click(spindle,.022),.029,1.)
            mix(y,click(plate,.026),.041,.6)
            ring(y,.042,[1512,2839,3528],.032,.18)
            mix(y,click([199,261,470,603],.029),.03,1.17)
    # Avoid unnecessarily long silent tails on short plastic switches.
    return y[:round(.20*RATE)] if name in ("switch","button") else y

def hinge(dur, pitch):
    t = timeline(dur)
    drive = np.sin(np.pi*t/dur)
    p = pitch*(.94 + .082*drive + .032*np.sin(PI2*t*3.6) + .029*noise(t,4,110))
    ph = PI2*np.cumsum(p)/RATE
    rough = .7*np.sin(ph)+.45*np.sin(ph*2)+.15*np.sin(ph*4)+.23*noise(t,pitch*.6,pitch*2.1)
    pulse = (.1+.9*((np.sin(ph*.22)+1)*.5)**1.5)
    return rough * drive**1.4 * pulse * np.maximum(.08,.68+.38*noise(t,8,30))

def track(dur, size, drive=0):
    t = timeline(dur)
    velocity = np.sin(np.pi*t/dur)
    distance = (1-np.cos(np.pi*t/dur))*.5
    # Bearings, metal guides and an intermittent roller at uneven spacings.
    motion = noise(t,95/size,360/size)+.62*noise(t,530/size,1200/size)
    motion += .28*noise(t,1900/size,4700/size)
    y = motion*(.58+.066*np.sin(PI2*5*distance)+.061*noise(t,11,49))
    for d in np.arange(.02,.99,.062):
        p = np.arccos(1-2*(d+u(-.01,.01)))/np.pi
        mix(y,hit(420/size,1900/size,.012),dur*p,u(.05,.23))
        mix(y,click([303,660,1454],.014,.27,.23),dur*p,u(.05,.17))
    if drive:
        phase = PI2*np.cumsum(95+velocity**.55*230)/RATE
        y += drive*(.44*np.sin(phase)+.084*np.sin(phase*2)+.13*np.sin(phase*3.21))
    return y*velocity**.76

def door(name):
    dur = {"window_open":.47,"window_close":.47,"gate":1.6,"curtain":.96,
        "lift_open":1.45,"lift_close":1.45}.get(name,.64)
    y = np.zeros_like(timeline(dur+.32))
    if name == "curtain":
        mix(y,rub(dur,270,2970,.21),0,.8)
        mix(y,rub(.59,1100,8200,.29),.09,.27)
        for p in u(.01,dur,19):
            mix(y,click([1030,1447,2623],.012,.24,.08),p,u(.15,.47))
        return y
    if name.startswith("window"):
        glass = [286,517,862,1560,2200,4070]
        close = name.endswith("close")
        mix(y,track(dur,.81),0,.47)
        mix(y,click([640,983,1970],.02),.002,1.7 if not close else .63)
        mix(y,click(glass,.035),.025,.52)
        mix(y,click(glass,.046),dur,1.65 if close else .95)
        mix(y,hit(92,428,.022),dur+.002,1.85 if close else .87)
        ring(y,dur,[647,1125,2724],.047,.23 if close else .145)
        if close:
            mix(y,click([595,1419,2043],.016),dur+.031,1.2)
        return y
    if name.startswith("lift"):
        close = name.endswith("close")
        metal = [129,263,421,718,1170,2030]
        mix(y,track(dur,1.55,1.18),0,.86)
        mix(y,click(metal,.032),.002,1. if close else 1.63)
        mix(y,click([240,497,1528],.026),.049,.83)
        mix(y,hit(65,248,.064),.008,.77)
        mix(y,click(metal,.047),dur-.003,1.83 if close else .95)
        mix(y,hit(62,178,.053),dur,1.96 if close else .96)
        mix(y,click([311,1284,2540],.025),dur+.042,1.08 if close else .47)
        return y
    if name in ("slide","gate"):
        gate = name=="gate"
        panel = [144,267,407,810,1356,1990] if gate else [173,320,587,783,1041]
        mix(y,track(dur,1.28 if gate else 1.01),.001,.68)
        if gate:
            mix(y,hinge(dur,461),0,.35)
            for p in u(.05,dur,21):
                mix(y,click([567,1143,1750,2880],.029,.3),p,u(.12,.48))
        mix(y,click(panel,.031),.005,1.2)
        mix(y,click(panel,.047),dur,1.77)
        mix(y,click(panel,.032),dur+.023,.67)
        return y
    # Distinct panel resonances. Short travel squeaks at the hinge and seal.
    hz, decay, squeak, level = {
        "wood_door": ([92,167,206,351,539,742],.052,249,.44),
        "metal_door": ([139,260,496,752,1704,2640],.073,525,.56),
        "glass_door": ([270,433,872,1636,2587,4083],.066,396,.18)
    }[name]
    mix(y,click(hz,decay,.76,.09),.003,.34)
    mix(y,hinge(.392,squeak),.052,level*1.31)
    mix(y,rub(.59,80,390,.13),.016,.16)
    mix(y,rub(.23,670,2431,.32),.058,.12)
    if name=="wood_door":
        for p in u(.052,.394,18):
            mix(y,click([301,563,802],.014,.43,.18),p,u(.04,.23))
    elif name=="metal_door":
        mix(y,click([355,598,1031],.05),.039,.46)
        mix(y,click([719,1478,2402],.029),dur+.027,.46)
        ring(y,dur,[375,781,1544,2203],.069,.17)
    else:
        mix(y,rub(.184,370,1480,.37),.411,.24)
        mix(y,click([462,984,1639],.031),.072,.29)
        ring(y,dur,[555,1193,2206,4211],.061,.18)
    mix(y,click(hz,decay,.89,.14),dur,1.06)
    mix(y,hit(58,198,.046,.002),dur,.73)
    mix(y,click(hz,.027,.36,.04),dur+.02,.32)
    return y

def motor():
    t = timeline(6)
    # Exact periodicity using integer cycles and circular noise filtering.
    def periodic(lo,hi):
        f = np.fft.rfftfreq(len(t),1/RATE)
        gain = np.exp(-.5*((f-(lo+hi)/2)/((hi-lo)*.32))**2)
        gain[0] = 0
        s = np.fft.irfft(np.fft.rfft(rng.standard_normal(len(t)))*gain)
        return s/rms(s)
    vibration = .95+.09*np.sin(PI2*t*5.5)+.08*periodic(1,7)
    core = sum(amplitude*np.sin(PI2*t*f+u(0,PI2)+.08*periodic(.3,2)) for f, amplitude in
        ((53,.73),(106,.53),(213,.24),(318,.07),(745,.042)))
    return vibration*(core+.48*periodic(55,205)) + .13*periodic(318,860)+.052*periodic(970,2200)

def ding():
    # A single struck metal chime with paired, slightly split modes.
    t = timeline(1.76)
    y = np.zeros_like(t)
    for f,amp,d in [(886,1,.34),(888,.36,.22),(1776,.36,.159),(2353,.16,.172),(3528,.092,.069)]:
        y += amp*np.sin(PI2*t*f)*env(t,.0022,d)
    mix(y,hit(1800,3800,.006),0,.1)
    return y

def body(name):
    y = np.zeros_like(timeline(.46))
    if name=="cloth":
        mix(y,rub(.215,400,1680,.31),0,.87)
        mix(y,rub(.183,1680,7300,.32),.027,.42)
        mix(y,rub(.227,519,3970,.28),.158,.46)
    elif name=="jump":
        mix(y,hit(88,291,.024,.003),0,.87)
        mix(y,rub(.118,491,2230,.29),0,.42)
        mix(y,rub(.216,190,789,.16),.026,.54)
        mix(y,rub(.18,930,4860,.28),.025,.18)
    else:
        mix(y,hit(51,148,.049,.004),0,1.27)
        mix(y,hit(132,413,.024,.002),.008,.72)
        mix(y,hit(64,234,.035,.007),.053,.81)
        mix(y,rub(.186,380,1780,.26),.018,.29)
        mix(y,rub(.134,1930,6210,.25),.043,.11)
    return y
def db(x):
    return 20*np.log10(np.maximum(1.e-12,x))

def active_level(y):
    # ITU BS.1770 K filter coefficients at 48 kHz. Short-event windowing is
    # explicitly different from broadcast integrated LUFS gating.
    weighted = sig.sosfilt([[1.53512485958697,-2.69169618940638,1.19839281085285,1.,-1.69065929318241,.73248077421585],
                            [1.,-2.,1.,1.,-1.99004745483398,.99007225036621]],y)
    windows = np.lib.stride_tricks.sliding_window_view(weighted,RATE//20)[::RATE//100]
    energy = (windows**2).mean(axis=1)
    return -.691 + 10*np.log10(energy[energy>energy.max()*.01].mean())

def true_peak(y):
    return db(abs(sig.resample_poly(y,4,1)).max())

def store(name, y):
    is_loop = name=="motor"
    if not is_loop:
        y = sig.sosfilt(sig.butter(2,36,fs=RATE,btype="highpass",output="sos"),y)
        y[:24] *= np.linspace(0,1,24)
        y[-1440:] *= np.linspace(1,0,1440)**2
    target = -24 if is_loop else -21
    # Wide-knee, short lookahead peak rider calculated offline. Spare low-level
    # details while protecting the initial impact and secondary contact.
    if not is_loop:
        from scipy.ndimage import maximum_filter1d, gaussian_filter1d
        for _ in range(3):
            y *= 10**((target-active_level(y))/20)
            top = maximum_filter1d(abs(y),size=420)
            correction = np.minimum(0,-3.15-db(top))
            y *= 10**(gaussian_filter1d(correction,58)/20)
    gain = min(target-active_level(y),-2.-true_peak(y))
    y *= 10**(gain/20)
    path = OUT/(name+".wav")
    sf.write(path,np.rint(y*32768).astype(np.int16),RATE,subtype="PCM_16")
    s, sr = sf.read(path)
    assert sr==RATE and s.ndim==1 and sf.info(path).subtype=="PCM_16"
    assert is_loop or (s[0]==0 and s[-1]==0)
    power = abs(np.fft.rfft(s))**2
    f = np.fft.rfftfreq(len(s),1/RATE)
    spectrum[name] = {
        "seconds":round(len(s)/RATE,4),
        "active_k":round(active_level(s),2),
        "true_peak_4x":round(true_peak(s),2),
        "centroid_hz":round(np.average(f,weights=power)),
        "sha256":hashlib.sha256(path.read_bytes()).hexdigest()
    }
    if is_loop:
        spectrum[name]["join_step_dbfs"] = round(db(abs(s[-1]-s[0])),3)
        spectrum[name]["p99_step_dbfs"] = round(db(np.percentile(abs(np.diff(s)),99)),3)

def build():
    for surface in "asphalt concrete stone tile wood rubber metal soil grass gravel wet puddle".split():
        for n in range(5):
            store(surface+str(n),step(surface))
    for key in "button switch handle lock".split():
        store(key, controls(key))
    for key in "wood_door metal_door glass_door slide window_open window_close lift_open lift_close gate curtain".split():
        store(key, door(key))
    for key in "jump land cloth".split():
        store(key,body(key))
    store("motor",motor())
    store("ding",ding())
    assert len(set(m["sha256"] for m in spectrum.values())) == len(spectrum) == 79
    (ROOT/"measurements.json").write_text(json.dumps(spectrum,indent=2)+"\n",encoding="utf-8")
    for name, m in spectrum.items():
        print(f"{name:16} {m['seconds']:.3f} {m['active_k']:6.2f} {m['true_peak_4x']:6.2f} {m['centroid_hz']:4}")
    print(spectrum["motor"])

if __name__ == "__main__":
    build()
