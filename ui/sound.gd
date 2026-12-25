extends Node
# All sounds are calculated when the game starts, there are no sound files.
const RATE := 22050
const Sim = preload("res://rules/sim.gd")

var bank: Dictionary = {}                   # name -> [medieval, future]
var players: Array[AudioStreamPlayer] = []
var last: Dictionary = {}
var volume := 0.7
var clock := 0.0
var rng := RandomNumberGenerator.new()
var turn := 0

func _ready() -> void:
	rng.seed = 3
	for i in 14:
		var p := AudioStreamPlayer.new()
		add_child(p)
		players.append(p)
	bank = {
		"click": [_tone([660], 0.05, 0.25, 30.0)],
		"yes": [_tone([330, 495], 0.12, 0.3, 16.0), _tone([520, 1040], 0.10, 0.22, 20.0)],
		"no": [_tone([150, 157], 0.22, 0.35, 10.0)],
		"blade": [_clash(2100.0, 0.16), _zap(1500.0, 500.0, 0.16, 0.25)],
		"arrow": [_wind(0.16, 0.24, 9000.0), _zap(1900.0, 900.0, 0.12, 0.16)],
		"shot": [_boom(0.28, 0.55, 2600.0, 120.0), _zap(900.0, 140.0, 0.22, 0.4)],
		"flame": [_wind(0.35, 0.3, 1500.0)],
		"cannon": [_boom(0.8, 0.9, 700.0, 58.0), _zap(420.0, 45.0, 0.6, 0.7)],
		"rocket": [_wind(0.7, 0.45, 3200.0)],
		"blast": [_boom(0.7, 0.75, 900.0, 70.0)],
		"ruin": [_boom(1.5, 0.95, 420.0, 45.0)],
		"built": [_tone([392, 523, 659], 0.5, 0.35, 6.0, 0.09)],
		"ready": [_drum(0.25, 150.0, 0.45), _tone([440, 660], 0.16, 0.2, 14.0)],
		"alarm": [_tone([587, 440, 587, 440], 0.8, 0.45, 5.0, 0.18)],
		"village": [_tone([330, 440, 550, 660], 0.8, 0.35, 5.0, 0.1)],
		"power": [_drum(1.2, 75.0, 0.9), _zap(120.0, 900.0, 0.9, 0.5)],
		"win": [_tone([392, 494, 587, 784, 988], 1.8, 0.45, 2.5, 0.16)],
		"lose": [_tone([392, 349, 311, 262, 196], 1.8, 0.4, 2.5, 0.2)],
		"start": [_drum(0.9, 90.0, 0.8)],
	}

func _make(n: int, f: Callable) -> AudioStreamWAV:
	var b := PackedByteArray()
	b.resize(n * 2)
	for i in n:
		b.encode_s16(i * 2, int(clampf(f.call(i / float(RATE), i), -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.data = b
	return w

func _tone(notes: Array, sec: float, loud: float, fall: float, gap := 0.0) -> AudioStreamWAV:       # a plucked string for each note
	return _make(int(sec * RATE), func(t: float, _i: int) -> float:
		var v := 0.0
		for k in notes.size():
			var q := t - k * gap
			if q > 0.0:
				var a: float = q * notes[k] * TAU
				v += (sin(a) + 0.4 * sin(a * 2.0) + 0.2 * sin(a * 3.0)) * exp(-q * fall) * minf(1.0, q * 400.0)
		return v * loud / (1.0 if gap > 0.0 else notes.size()))

func _boom(sec: float, loud: float, cut: float, low: float) -> AudioStreamWAV:
	var s := [0.0, 0.0]
	var a := 1.0 - exp(-TAU * cut / RATE)
	return _make(int(sec * RATE), func(t: float, _i: int) -> float:
		s[0] += (rng.randf_range(-1.0, 1.0) - s[0]) * a
		s[1] += (s[0] - s[1]) * a
		var env := exp(-t * 5.0 / sec) * minf(1.0, t * 900.0)
		return (s[1] * 2.6 + 0.7 * sin(TAU * low * t * exp(-t * 1.5))) * env * loud)

func _wind(sec: float, loud: float, cut: float) -> AudioStreamWAV:
	var s := [0.0, 0.0]
	var a := 1.0 - exp(-TAU * cut / RATE)
	return _make(int(sec * RATE), func(t: float, _i: int) -> float:
		s[0] += (rng.randf_range(-1.0, 1.0) - s[0]) * a
		return s[0] * sin(PI * t / sec) * loud * 1.4)

func _clash(f: float, sec: float) -> AudioStreamWAV:
	return _make(int(sec * RATE), func(t: float, _i: int) -> float:
		return (sin(TAU * f * t) + sin(TAU * f * 1.51 * t) + sin(TAU * f * 2.23 * t) + rng.randf_range(-1.0, 1.0) * exp(-t * 90.0)) * exp(-t * 30.0) * 0.16)

func _zap(from: float, to: float, sec: float, loud: float) -> AudioStreamWAV:
	var s := [0.0]
	return _make(int(sec * RATE), func(t: float, _i: int) -> float:
		s[0] += lerpf(from, to, t / sec) / RATE
		var saw := fposmod(s[0], 1.0) * 2.0 - 1.0
		return (saw * 0.4 + sin(TAU * s[0])) * exp(-t * 4.0 / sec) * loud * 0.6)

func _drum(sec: float, f: float, loud: float) -> AudioStreamWAV:
	return _make(int(sec * RATE), func(t: float, _i: int) -> float:
		return (sin(TAU * f * t * (1.0 + 0.6 * exp(-t * 25.0))) + rng.randf_range(-1.0, 1.0) * 0.5 * exp(-t * 60.0)) * exp(-t * 6.0 / sec) * loud)

# look: which of the two versions. gain: 0 to 1, for things far away. wait: the same sound not sooner than this.
func play(what: String, look := 0, gain := 1.0, wait := 0.05) -> void:
	if volume <= 0.001 or not bank.has(what) or gain < 0.03:
		return
	if clock - last.get(what, -9.0) < wait:
		return
	last[what] = clock
	var v: Array = bank[what]
	var p := players[turn % players.size()]
	turn += 1
	p.stream = v[mini(look, v.size() - 1)]
	p.volume_db = linear_to_db(volume * gain * 0.8)
	p.pitch_scale = rng.randf_range(0.93, 1.07)
	p.play()

func _process(dt: float) -> void:
	clock += dt

# The sounds of a battle, softer the further away from the middle of the view.
func event(e: Array, me: int, looks: Array, cam: Vector2, zoom: float, seen: bool) -> void:
	match e[0]:
		Sim.EV_SHOT:
			if not seen:
				return
			var g := _gain(Vector2(e[3], e[4]), cam, zoom) * 0.5
			var look: int = looks[0 if e[1] < 0 else e[9]]
			match Sim.ty_def[e[7]].type:
				"pike", "blade", "lance": play("blade", look, g * (1.6 if e[8] else 0.9), 0.07)
				"arrow", "bolt": play("arrow", look, g, 0.08)
				"bullet", "shot", "keep": play("shot", look, g, 0.09)
				"flame": play("flame", look, g, 0.2)
				"shell": play("cannon", look, g * 1.8, 0.1)
				"rocket": play("rocket", look, g * 1.4, 0.2)
		Sim.EV_BLAST:
			if seen:
				play("blast", 0, _gain(Vector2(e[3], e[4]), cam, zoom) * 0.7, 0.12)
		Sim.EV_DIE:
			if e[1] >= Sim.UMAX:
				play("ruin", 0, maxf(0.35, _gain(Vector2(e[3], e[4]), cam, zoom)), 0.3)
		Sim.EV_READY:
			if e[2] == me:
				play("ready", looks[me], 0.35, 0.3)
		Sim.EV_DONE:
			if e[2] == me:
				play("built", 0, 0.6, 0.3)
		Sim.EV_ALARM:
			if e[2] == me:
				play("alarm", 0, 0.8, 2.0)
		Sim.EV_VILLAGE:
			play("village", 0, 0.7 if e[2] == me else 0.3, 0.5)
		Sim.EV_POWER:
			play("power", looks[e[2]], 1.0, 0.5)

func _gain(p: Vector2, cam: Vector2, zoom: float) -> float:
	var d := p.distance_to(cam) * zoom / 900.0
	return clampf(1.25 - d, 0.0, 1.0)
