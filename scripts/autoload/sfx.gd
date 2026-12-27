extends Node
## Процедурный звук: все эффекты синтезируются кодом (WAV-буферы в памяти).
##
## Разовые звуки — `play()` (без позиции) и `play_at()` (с позицией, тише с
## расстоянием до камеры). Зацикленные звуки-эмиттеры (гул вентиляции) —
## `loop_start()` / `loop_move()` / `loop_stop()`: эмиттеров может быть много,
## а звучат только LOOP_VOICES ближайших к камере, плееры не создаются и не
## удаляются после _ready (ADR-001, PR-M, issue #36).
##
## Новые звуки (vent_hum, turret_zap, swarm, doppel_whisper) не
## синтезируются в _ready: их «прогревает» _process по одному за кадр, а если
## звук попросили раньше — он синтезируется по требованию. Так _ready не
## дорожает (приёмка #36: рост не больше 20 %).

const RATE: int = 22050
## Частота для низких звуков: гулу и просадке хватает полосы до 5.5 кГц.
const RATE_LOW: int = 11025

## Разовые позиционные голоса (турель, рой) — отдельный пул, чтобы залп
## турелей не перебивал шаги и копку из основного пула.
const POS_VOICES: int = 6
## Сколько зацикленных эмиттеров звучат одновременно (ближайшие к камере).
const LOOP_VOICES: int = 4
## Больше эмиттеров не заводим: забытый loop_stop не должен копить записи.
const MAX_LOOPS: int = 64
## Дальше этого расстояния (пиксели мира, ~45 тайлов) позиционный звук не слышен.
const HEAR_DIST: float = 720.0
## Как часто пересчитываем, какие эмиттеры ближе всего к камере, с.
const LOOP_REFRESH: float = 0.25
## Минимальный промежуток между повторами одного звука, мс. Защищает пул
## от спама: стая фантомов, шёпот каждый кадр взгляда, дребезг просадки.
## У «мяу» он короче такта логики (100 мс, Balance.LOGIC_HZ): пианино с задержкой 0,1 с
## между ними поют все. Раньше было 400 мс, и «Джингл белс» терял половину нот.
const GAP_MS: Dictionary = {
	"swarm": 120,
	"doppel_whisper": 1500,
	"cat_meow": 90,
	"firework_pop": 90,
	"ski_swish": 110,
	"gondola_bell": 400,
	"knock_ding": 90,
	"boing": 70,
	"lava_hiss": 90,
	"fuse": 200,
	"blast": 60,
	"atom_rumble": 140,
	"trex_roar": 250,
	"mix_sneeze": 250,
}
## Звук — нота (мяу-пианино, лапа озера, перекличка): промежуток у каждой высоты свой, и
## аккорд звучит весь.
const TUNED: Dictionary = {"cat_meow": true}
## Новые звуки: имя → частота дискретизации. Синтез отложенный (см. выше).
const LAZY: Dictionary = {
	"vent_hum": RATE_LOW,
	"turret_zap": RATE,
	"swarm": RATE,
	"doppel_whisper": RATE,
	"siren": RATE,
	"cat_meow": RATE,
	"firework_whoosh": RATE,
	"firework_pop": RATE,
	# Курорт (docs/ski.md): снег под лыжами, трамплин, посадка, гондола, касса, рекорд.
	"ski_swish": RATE,
	"ski_jump": RATE,
	"ski_land": RATE,
	"gondola_go": RATE,
	"gondola_bell": RATE,
	"coin": RATE,
	"fanfare": RATE,
	# Резина (docs/rubber.md): отскок от батута, стены и потолка.
	"boing": RATE,
	# Лава остыла (docs/adr/0001-core-loop.md, § 4.11): пар шипит.
	"lava_hiss": RATE,
	# Склянка воды разбилась (#1058): звон стекла и плеск.
	"glass": RATE,
	# Взрывы (ADR-035): шипение фитиля и «ба-бах» — мягкий хлопок с гулом, не выстрел.
	"fuse": RATE,
	"blast": RATE,
	"atom_rumble": RATE_LOW,
	# Рык тирекса (ADR-029 § 26): громкий, но смешной — рычит же котик.
	"trex_roar": RATE,
	"mix_sneeze": RATE,
	# «Кто стучит?» (KnockFx): короткий и длинный удар колокольчика двора и такие же — снизу.
	"knock_ding": RATE,
	"knock_dong": RATE,
	"knock_deep": RATE_LOW,
	"knock_purr": RATE_LOW,
}
## Зацикленные звуки (петля по всей длине буфера).
const LOOPED: Dictionary = {"vent_hum": true}

var sounds: Dictionary = {}
var _pool: Array[AudioStreamPlayer] = []
var _next: int = 0
var enabled: bool = true

var _pos_pool: Array[AudioStreamPlayer2D] = []
var _pos_next: int = 0
## Ещё не синтезированные новые звуки (прогрев по одному за кадр).
var _pending: Array = []
## Имя (у ноты — имя и высота) → время последнего запуска (мс), для GAP_MS.
var _last_ms: Dictionary = {}

## Эмиттеры: ручка → {"name", "pos", "db", "pitch"}.
var _loops: Dictionary = {}
var _loop_seq: int = 0
var _loop_players: Array[AudioStreamPlayer2D] = []
## Какой ручке отдан голос (0 — свободен), по индексу голоса.
var _voice_owner: PackedInt32Array = PackedInt32Array()
var _refresh_t: float = 0.0


func _ready() -> void:
	sounds["mine"] = _wav(_noise_hit(0.05, 320.0, 0.35, 0.6))
	sounds["break"] = _wav(_noise_hit(0.22, 180.0, 0.7, 0.9))
	sounds["place"] = _wav(_noise_hit(0.07, 420.0, 0.3, 0.5))
	sounds["bird_splash"] = _wav(_blip(310.0, 96.0, 0.11, 0.35))
	sounds["pickup"] = _wav(_blip(520.0, 880.0, 0.10, 0.35))
	sounds["craft"] = _wav(_blip(440.0, 660.0, 0.16, 0.40))
	sounds["place_machine"] = _wav(_blip(180.0, 140.0, 0.18, 0.45))
	sounds["hit"] = _wav(_noise_hit(0.25, 120.0, 0.9, 1.0))
	sounds["alarm"] = _wav(_alarm())
	sounds["power"] = _wav(_blip(300.0, 1200.0, 0.22, 0.30))
	sounds["step"] = _wav(_noise_hit(0.04, 140.0, 0.25, 0.25))
	for i in 12:
		var p: AudioStreamPlayer = AudioStreamPlayer.new()
		p.bus = "Master"
		add_child(p)
		_pool.append(p)
	for i in POS_VOICES:
		_pos_pool.append(_new_player_2d())
	_voice_owner.resize(LOOP_VOICES)
	for i in LOOP_VOICES:
		_loop_players.append(_new_player_2d())
		_voice_owner[i] = 0
	_pending = LAZY.keys()
	apply_volume(Profile.read_sound())
	set_process(true)


## Громкость игры по настройке «Звук» (Profile.read_sound): дБ шины Master для уровней
## 1…3. Уровень 0 — шина заглушена, а не «минус бесконечность дБ».
const VOLUME_DB: Array[float] = [0.0, -18.0, -8.0, 0.0]
const VOLUME_NAMES: Array[String] = ["выключен", "тихо", "средне", "громко"]   # i18n: таблица


## Название уровня громкости на языке игрока.
static func volume_name(level: int) -> String:
	return Tr.s(VOLUME_NAMES[clampi(level, 0, VOLUME_NAMES.size() - 1)])


## Применить уровень громкости 0…3 ко всей игре.
func apply_volume(level: int) -> void:
	level = clampi(level, 0, VOLUME_DB.size() - 1)
	var bus: int = AudioServer.get_bus_index("Master")
	AudioServer.set_bus_mute(bus, level == 0)
	AudioServer.set_bus_volume_db(bus, VOLUME_DB[level])


func _process(delta: float) -> void:
	if not _pending.is_empty():
		ensure(String(_pending.pop_front()))
	if not _loops.is_empty() or _voices_busy() > 0:
		_refresh_t -= delta
		if _refresh_t <= 0.0:
			_refresh_loops()
	elif _pending.is_empty():
		set_process(false)


# ------------------------------------------------------------------ публичный API

## Разовый звук без позиции. Возвращает false, если звук не запущен
## (звук выключен, имени нет, не прошёл промежуток GAP_MS).
func play(name: String, volume_db: float = 0.0, pitch: float = 1.0) -> bool:
	if not enabled or _pool.is_empty() or not ensure(name) or not _gap_ok(name, pitch):
		return false
	var p: AudioStreamPlayer = _pool[_next]
	_next = (_next + 1) % _pool.size()
	p.stream = sounds[name]
	p.volume_db = volume_db
	p.pitch_scale = pitch
	p.play()
	return true


## Разовый звук в точке мира: тише с расстоянием до камеры, дальше HEAR_DIST
## не запускается вовсе (голос не тратится).
func play_at(id: String, pos: Vector2, volume_db: float = 0.0, pitch: float = 1.0) -> bool:
	if not enabled or _pos_pool.is_empty() or not ensure(id):
		return false
	if not in_earshot(pos) or not _gap_ok(id, pitch):
		return false
	var p: AudioStreamPlayer2D = _pos_pool[_pos_next]
	_pos_next = (_pos_next + 1) % _pos_pool.size()
	p.stream = sounds[id]
	p.volume_db = volume_db
	p.pitch_scale = pitch
	p.global_position = pos
	p.play()
	return true


## Слышна ли точка мира: не дальше HEAR_DIST от центра экрана. От настройки «Звук» не
## зависит — по этому же кругу решают, рисовать ли эффект, у которого есть звук.
func in_earshot(pos: Vector2) -> bool:
	return _listener_pos().distance_to(pos) <= HEAR_DIST


## Заводит зацикленный эмиттер в точке мира. Возвращает ручку (> 0) для
## loop_move/loop_stop или 0, если имя неизвестно, звук не зациклен или
## эмиттеров уже MAX_LOOPS. Звучат только LOOP_VOICES ближайших к камере.
func loop_start(id: String, pos: Vector2, volume_db: float = 0.0, pitch: float = 1.0) -> int:
	if not LOOPED.has(id) or _loops.size() >= MAX_LOOPS or not ensure(id):
		return 0
	_loop_seq += 1
	_loops[_loop_seq] = {"name": id, "pos": pos, "db": volume_db, "pitch": pitch}
	set_process(true)
	_refresh_loops()
	return _loop_seq


## Переносит эмиттер (движущийся источник). Голоса пересчитываются по таймеру.
func loop_move(handle: int, pos: Vector2) -> void:
	if not _loops.has(handle):
		return
	_loops[handle]["pos"] = pos
	var v: int = _voice_owner.find(handle)
	if v >= 0:
		_loop_players[v].global_position = pos


## Глушит эмиттер. Неизвестная или уже заглушённая ручка — без ошибки.
func loop_stop(handle: int) -> void:
	if not _loops.has(handle):
		return
	_loops.erase(handle)
	_refresh_loops()


## Сколько эмиттеров заведено.
func loop_count() -> int:
	return _loops.size()


## Ручки эмиттеров, которым сейчас отдан голос.
func loop_voiced() -> Array:
	var out: Array = []
	for h in _voice_owner:
		if h != 0:
			out.append(h)
	return out


## Синтезирует звук, если его ещё нет. false — имя неизвестно.
func ensure(id: String) -> bool:
	if sounds.has(id):
		return true
	if not LAZY.has(id):
		return false
	var s: AudioStreamWAV = _wav(synth(id), int(LAZY[id]))
	if LOOPED.has(id):
		s.loop_mode = AudioStreamWAV.LOOP_FORWARD
		s.loop_begin = 0
		s.loop_end = s.data.size() / 2   # 16 бит, моно: 2 байта на отсчёт
	sounds[id] = s
	_pending.erase(id)
	return true


## Синтезирует все отложенные звуки сразу (тесты, замер).
func warm_all() -> void:
	for id in LAZY:
		ensure(String(id))


## Сколько новых звуков ещё ждут прогрева.
func pending_count() -> int:
	return _pending.size()


## Сырой сигнал нового звука (float, без клиппинга) — для тестов и замера.
## Детерминирован: шум берётся из генераторов с постоянным сидом.
func synth(id: String) -> PackedFloat32Array:
	match id:
		"vent_hum":
			return _syn_vent_hum()
		"turret_zap":
			return _syn_turret_zap()
		"swarm":
			return _syn_swarm()
		"doppel_whisper":
			return _syn_doppel_whisper()
		"siren":
			return _syn_siren()
		"cat_meow":
			return _syn_cat_meow()
		"firework_whoosh":
			return _syn_firework_whoosh()
		"firework_pop":
			return _syn_firework_pop()
		"ski_swish":
			return _syn_ski_swish()
		"ski_jump":
			return _syn_ski_jump()
		"ski_land":
			return _syn_ski_land()
		"gondola_go":
			return _syn_gondola_go()
		"gondola_bell":
			return _syn_gondola_bell()
		"coin":
			return _syn_coin()
		"fanfare":
			return _syn_fanfare()
		"boing":
			return _syn_boing()
		"lava_hiss":
			return _syn_lava_hiss()
		"glass":
			return _syn_glass()
		"fuse":
			return _syn_fuse()
		"blast":
			return _syn_blast()
		"atom_rumble":
			return _syn_atom_rumble()
		"trex_roar":
			return _syn_trex_roar()
		"mix_sneeze":
			return _syn_mix_sneeze()
		"knock_ding":
			return _syn_knock_bell(false)
		"knock_dong":
			return _syn_knock_bell(true)
		"knock_deep":
			return _syn_knock_deep(false)
		"knock_purr":
			return _syn_knock_deep(true)
	return PackedFloat32Array()


# ------------------------------------------------------------------ голоса

func _new_player_2d() -> AudioStreamPlayer2D:
	var p: AudioStreamPlayer2D = AudioStreamPlayer2D.new()
	p.bus = "Master"
	p.max_distance = HEAR_DIST
	add_child(p)
	return p


## Центр экрана в координатах мира — там «уши» 2D-звука.
func _listener_pos() -> Vector2:
	var vp: Viewport = get_viewport()
	if vp == null:
		return Vector2.ZERO
	var cam: Camera2D = vp.get_camera_2d()
	if cam != null:
		return cam.get_screen_center_position()
	return vp.get_canvas_transform().affine_inverse() * (vp.get_visible_rect().size * 0.5)


## Прошёл ли промежуток GAP_MS с прошлого раза. У нот (TUNED) — с прошлой такой же ноты.
func _gap_ok(id: String, pitch: float) -> bool:
	if not GAP_MS.has(id):
		return true
	var key: String = "%s %d" % [id, roundi(pitch * 100.0)] if TUNED.has(id) else id
	var now: int = Time.get_ticks_msec()
	if _last_ms.has(key) and now - int(_last_ms[key]) < int(GAP_MS[id]):
		return false
	_last_ms[key] = now
	return true


func _voices_busy() -> int:
	var n: int = 0
	for h in _voice_owner:
		if h != 0:
			n += 1
	return n


## Отдаёт голоса LOOP_VOICES ближайшим слышимым эмиттерам. Уже звучащие
## эмиттеры не перезапускаются — петля не щёлкает при пересчёте.
func _refresh_loops() -> void:
	_refresh_t = LOOP_REFRESH
	var want: Dictionary = {}
	if enabled and not _loops.is_empty():
		var lp: Vector2 = _listener_pos()
		var cand: Array = []
		for h in _loops:
			var d: float = lp.distance_to(_loops[h]["pos"])
			if d <= HEAR_DIST:
				cand.append([d, int(h)])
		cand.sort_custom(func(a: Array, b: Array) -> bool:
			return a[0] < b[0] or (a[0] == b[0] and a[1] < b[1]))
		for i in mini(LOOP_VOICES, cand.size()):
			want[int(cand[i][1])] = true
	for v in LOOP_VOICES:
		var h: int = _voice_owner[v]
		if h != 0 and not want.has(h):
			_loop_players[v].stop()
			_loop_players[v].stream = null
			_voice_owner[v] = 0
		elif h != 0:
			_loop_players[v].global_position = _loops[h]["pos"]
			want.erase(h)
	for h in want:
		var v: int = _voice_owner.find(0)
		if v < 0:
			break
		var e: Dictionary = _loops[h]
		var p: AudioStreamPlayer2D = _loop_players[v]
		var s: AudioStreamWAV = sounds[e["name"]]
		p.stream = s
		p.volume_db = float(e["db"])
		# Лёгкая расстройка и сдвиг фазы по ручке: две вентиляции рядом
		# не сливаются в один громкий гул.
		p.pitch_scale = float(e["pitch"]) * (1.0 + float(int(h) % 5 - 2) * 0.012)
		p.global_position = e["pos"]
		_voice_owner[v] = int(h)
		p.play(fmod(float(h) * 0.37, maxf(0.01, s.get_length())))


# ------------------------------------------------------------------ синтез: старые

func _noise_hit(dur: float, freq: float, decay: float, vol: float) -> PackedFloat32Array:
	var n: int = int(dur * RATE)
	var data: PackedFloat32Array = PackedFloat32Array()
	data.resize(n)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = int(freq) * 31 + n
	var last: float = 0.0
	for i in n:
		var t: float = float(i) / float(n)
		var env: float = pow(1.0 - t, 1.0 + decay * 4.0)
		var raw: float = rng.randf_range(-1.0, 1.0)
		# Простой однополюсный фильтр — звук получается «каменным».
		last = last * 0.72 + raw * 0.28
		data[i] = last * env * vol
	return data


func _blip(f0: float, f1: float, dur: float, vol: float) -> PackedFloat32Array:
	var n: int = int(dur * RATE)
	var data: PackedFloat32Array = PackedFloat32Array()
	data.resize(n)
	var phase: float = 0.0
	for i in n:
		var t: float = float(i) / float(n)
		var f: float = lerpf(f0, f1, t)
		phase += TAU * f / float(RATE)
		var env: float = sin(PI * t) * vol
		data[i] = sin(phase) * env
	return data


func _alarm() -> PackedFloat32Array:
	var dur: float = 0.9
	var n: int = int(dur * RATE)
	var data: PackedFloat32Array = PackedFloat32Array()
	data.resize(n)
	for i in n:
		var t: float = float(i) / float(n)
		var f: float = 420.0 + sin(t * TAU * 5.0) * 180.0
		var phase: float = f * float(i) / float(RATE) * TAU
		var env: float = minf(1.0, t * 8.0) * (1.0 - t * 0.4)
		data[i] = signf(sin(phase)) * 0.28 * env
	return data


# ------------------------------------------------------------------ синтез: новые
#
# Медленные модуляторы (лопасти, слоги, огибающие) считаем раз в CTRL отсчётов,
# а не на каждом: синтез в разы дешевле, на слух разницы нет.

## Шаг управляющих сигналов, отсчётов. 49 делит 11025 нацело — у петли гула
## последний блок кончается ровно на стыке.
const CTRL: int = 49


## Гул вентиляции: ровно 1 с, все частоты целые — петля без щелчка на стыке.
## Низкий гудящий тон, «воп-воп» лопастей и шум воздуха в шахте.
func _syn_vent_hum() -> PackedFloat32Array:
	var rate: int = RATE_LOW
	var n: int = rate
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 9101
	var noise: PackedFloat32Array = PackedFloat32Array()
	noise.resize(n)
	for i in n:
		noise[i] = rng.randf_range(-1.0, 1.0)
	# Фильтр шума прогреваем хвостом петли: к началу он в том же состоянии,
	# что и в конце, — стык петли непрерывен.
	var lp: float = 0.0
	for i in range(n - 256, n):
		lp = lp * 0.9 + noise[i] * 0.1
	var data: PackedFloat32Array = PackedFloat32Array()
	data.resize(n)
	var w: float = TAU * 50.0 / float(rate)
	var k_hum: float = 0.0
	var k_air: float = 0.0
	for i in n:
		if i % CTRL == 0:
			var t: float = float(i) / float(rate)
			var throb: float = (0.85 + 0.15 * sin(TAU * t)) * 0.4
			k_hum = throb * 0.55
			k_air = throb * 1.6 * (0.65 + 0.35 * sin(TAU * 6.0 * t))
		lp = lp * 0.9 + noise[i] * 0.1
		# 50 Гц и гармоники 100 и 150 Гц из одного синуса:
		# 1 − 2s² = cos 2x, 3s − 4s³ = sin 3x.
		var s: float = sin(w * float(i))
		var s2: float = s * s
		var hum: float = s * 0.5 + (1.0 - 2.0 * s2) * 0.25 + s * (3.0 - 4.0 * s2) * 0.12
		data[i] = hum * k_hum + lp * k_air
	return data


## Сирена (#172): два тона, вверх-вниз, как тревога у базы. Короткий, не петля.
func _syn_siren() -> PackedFloat32Array:
	var n: int = int(0.7 * RATE)
	var data: PackedFloat32Array = PackedFloat32Array()
	data.resize(n)
	var phase: float = 0.0
	for i in n:
		var t: float = float(i) / float(n)
		var wob: float = 0.5 + 0.5 * sin(t * TAU * 3.0)
		var f: float = lerpf(520.0, 880.0, wob)
		phase += TAU * f / float(RATE)
		var env: float = minf(1.0, t * 12.0) * (1.0 - t * 0.35)
		data[i] = sin(phase) * 0.42 * env
	return data


## Мяу кота: два коротких глиссандо вверх, без шума. Сид фиксирован.
func _syn_cat_meow() -> PackedFloat32Array:
	var n: int = int(0.28 * RATE)
	var data: PackedFloat32Array = PackedFloat32Array()
	data.resize(n)
	var phase: float = 0.0
	for i in n:
		var t: float = float(i) / float(n)
		var syllable: float = fmod(t * 2.0, 1.0)
		var f: float = lerpf(520.0, 880.0, syllable)
		phase += TAU * f / float(RATE)
		var env: float = sin(PI * syllable) * (1.0 - t * 0.35)
		data[i] = sin(phase) * env * 0.55
	return data


## Фейерверк взлетает: шипение шума, которое поднимается вверх и стихает.
func _syn_firework_whoosh() -> PackedFloat32Array:
	var n: int = int(0.55 * RATE)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 5150
	var data: PackedFloat32Array = PackedFloat32Array()
	data.resize(n)
	var lp: float = 0.0
	var phase: float = 0.0
	for i in n:
		var t: float = float(i) / float(n)
		# Фильтр открывается: шум всё выше (свист ракеты).
		var k: float = lerpf(0.08, 0.6, t)
		lp += (rng.randf_range(-1.0, 1.0) - lp) * k
		phase += TAU * lerpf(700.0, 1900.0, t) / float(RATE)
		var env: float = minf(1.0, t * 20.0) * (1.0 - t) * (1.0 - t)
		data[i] = (lp * 0.7 + sin(phase) * 0.12) * env
	return data


## Хлопок салюта: удар, гулкий спад и треск искр после.
func _syn_firework_pop() -> PackedFloat32Array:
	var n: int = int(0.9 * RATE)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 4242
	var data: PackedFloat32Array = PackedFloat32Array()
	data.resize(n)
	var lp: float = 0.0
	var crack: float = 0.0
	for i in n:
		var t: float = float(i) / float(n)
		lp += (rng.randf_range(-1.0, 1.0) - lp) * 0.12
		var boom: float = lp * exp(-t * 14.0) * 1.6
		# Треск: редкие щелчки, гуще в середине.
		if t > 0.12 and rng.randf() < 0.004 * (1.0 - t):
			crack = rng.randf_range(0.5, 1.0) * (1.0 if rng.randf() < 0.5 else -1.0)
		crack *= 0.82
		data[i] = boom + crack * 0.5 * (1.0 - t)
	return data


# --- Взрывы (docs/adr/0035-blast.md) ---

## Фитиль шипит: высокий шум с редким треском искр, плавно стихает.
func _syn_fuse() -> PackedFloat32Array:
	var n: int = int(0.42 * RATE)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 3301
	var data: PackedFloat32Array = PackedFloat32Array()
	data.resize(n)
	var lp: float = 0.0
	var prev: float = 0.0
	var crack: float = 0.0
	for i in n:
		var t: float = float(i) / float(n)
		lp += (rng.randf_range(-1.0, 1.0) - lp) * 0.55
		var hi: float = lp - prev * 0.75   # срезаем низ: фитиль шипит, а не гудит
		prev = lp
		if rng.randf() < 0.006:
			crack = rng.randf_range(0.4, 0.9) * (1.0 if rng.randf() < 0.5 else -1.0)
		crack *= 0.7
		var env: float = minf(1.0, t * 25.0) * (1.0 - t * 0.6)
		data[i] = (hi * 0.32 + crack * 0.4) * env
	return data


## Взрыв: мягкий удар с гулом, который быстро опускается и гаснет, и шорох осыпающейся породы.
## Без резкого щелчка в начале — «бум», а не выстрел.
func _syn_blast() -> PackedFloat32Array:
	var n: int = int(1.0 * RATE)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 7007
	var data: PackedFloat32Array = PackedFloat32Array()
	data.resize(n)
	var lp: float = 0.0
	var rubble: float = 0.0
	var phase: float = 0.0
	for i in n:
		var t: float = float(i) / float(n)
		phase += TAU * lerpf(120.0, 42.0, minf(1.0, t * 3.0)) / float(RATE)
		var thump: float = sin(phase) * exp(-t * 7.0)
		lp += (rng.randf_range(-1.0, 1.0) - lp) * 0.09
		var boom: float = lp * exp(-t * 9.0) * 1.8
		# Осыпь: мелкий шум после удара.
		rubble += (rng.randf_range(-1.0, 1.0) - rubble) * 0.4
		var tail: float = rubble * 0.16 * clampf((t - 0.12) * 6.0, 0.0, 1.0) * (1.0 - t)
		var attack: float = minf(1.0, t * 90.0)
		data[i] = (thump * 0.75 + boom + tail) * attack
	return data


## Шорох и три затухающих толчка за фронтом. Середина спектра слышна и на телефоне,
## не полагаемся только на низкий гул исходного «бум».
func _syn_atom_rumble() -> PackedFloat32Array:
	var n: int = int(0.78 * RATE_LOW)
	var data := PackedFloat32Array()
	data.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 21757
	var grain: float = 0.0
	for i in n:
		var t: float = float(i) / float(RATE_LOW)
		var envelope: float = minf(1.0, t * 24.0) * pow(1.0 - float(i) / float(n), 2.0)
		var pulse: float = 0.25 + 0.75 * pow(0.5 + 0.5 * sin(TAU * 5.3 * t - PI / 2.0), 2.0)
		grain += (rng.randf_range(-1.0, 1.0) - grain) * 0.18
		var tone: float = sin(TAU * 94.0 * t) * 0.14 + sin(TAU * 212.0 * t) * 0.09
		data[i] = envelope * (grain * 0.44 + pulse * tone)
	return data


## «Ап-ЧХИ!» (ADR-029 § 27): тонкий голос набирает воздух всё выше, короткая тишина — и шумный выдох,
## который быстро падает.
func _syn_mix_sneeze() -> PackedFloat32Array:
	var n: int = int(0.62 * RATE)
	var data := PackedFloat32Array()
	data.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 27029
	var phase: float = 0.0
	var air: float = 0.0
	for i in n:
		var t: float = float(i) / float(RATE)
		var noise: float = rng.randf_range(-1.0, 1.0)
		air += (noise - air) * 0.45
		if t < 0.24:   # «ап…»
			var up: float = t / 0.24
			phase += TAU * lerpf(430.0, 820.0, up * up) / float(RATE)
			data[i] = (sin(phase) * 0.7 + sin(phase * 2.0) * 0.3) * sin(PI * minf(up * 1.05, 1.0)) * 0.42
		elif t >= 0.28:   # «…ЧХИ!»
			var out: float = (t - 0.28) / 0.34
			phase += TAU * lerpf(900.0, 360.0, minf(out * 1.6, 1.0)) / float(RATE)
			var envelope: float = minf(1.0, out * 40.0) * pow(maxf(0.0, 1.0 - out), 2.2)
			data[i] = clampf((noise - air) * 0.75 + air * 0.5 + sin(phase) * 0.45, -1.0, 1.0) * envelope * 0.7
	return data


## «РРРЫ!»: низкий голос поднимается и падает, а частая дрожь даёт раскатистое «р-р-р». Обертоны до
## 600 Гц — чтобы рык был слышен и на телефоне.
func _syn_trex_roar() -> PackedFloat32Array:
	var n: int = int(0.85 * RATE)
	var data := PackedFloat32Array()
	data.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 26029
	var phase: float = 0.0
	var breath: float = 0.0
	for i in n:
		var t: float = float(i) / float(n)
		phase += TAU * (74.0 + 58.0 * sin(PI * pow(t, 0.7))) / float(RATE)
		breath += (rng.randf_range(-1.0, 1.0) - breath) * 0.22
		var tone: float = sin(phase) * 0.6 + sin(phase * 2.0) * 0.4 + sin(phase * 3.0) * 0.32 + sin(phase * 5.0) * 0.2
		var roll: float = 0.55 + 0.45 * sin(TAU * 27.0 * float(i) / float(RATE))
		var envelope: float = minf(1.0, t * 14.0) * pow(1.0 - t, 0.8)
		data[i] = clampf((tone + breath * 0.7) * 1.3, -1.0, 1.0) * roll * envelope * 0.62
	return data


# --- Курорт (docs/ski.md) ---

## Снег под лыжами: мягкое «ш-ш» — шум сквозь фильтр, быстрая атака и хвост.
func _syn_ski_swish() -> PackedFloat32Array:
	var n: int = int(0.26 * RATE)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 7711
	var data: PackedFloat32Array = PackedFloat32Array()
	data.resize(n)
	var lp: float = 0.0
	var hp_prev: float = 0.0
	for i in n:
		var t: float = float(i) / float(n)
		var x: float = rng.randf_range(-1.0, 1.0)
		lp += (x - lp) * 0.35
		var hi: float = lp - hp_prev * 0.6   # срезаем низ: снег шипит, а не гудит
		hp_prev = lp
		var env: float = minf(1.0, t * 12.0) * pow(1.0 - t, 1.6)
		data[i] = hi * env * 0.55
	return data


## Трамплин: «у-у-ух!» — свист вверх и шорох снега, срывающегося с края.
func _syn_ski_jump() -> PackedFloat32Array:
	var n: int = int(0.6 * RATE)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 9090
	var data: PackedFloat32Array = PackedFloat32Array()
	data.resize(n)
	var phase: float = 0.0
	var lp: float = 0.0
	for i in n:
		var t: float = float(i) / float(n)
		phase += TAU * lerpf(320.0, 980.0, t * t) / float(RATE)
		lp += (rng.randf_range(-1.0, 1.0) - lp) * lerpf(0.5, 0.15, t)
		var env: float = minf(1.0, t * 10.0) * (1.0 - t)
		data[i] = (sin(phase) * 0.35 + lp * 0.3 * (1.0 - t)) * env
	return data


## Посадка в снег: мягкое «пф» — низкий шлепок и рассыпающийся снег.
func _syn_ski_land() -> PackedFloat32Array:
	var n: int = int(0.32 * RATE)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 3131
	var data: PackedFloat32Array = PackedFloat32Array()
	data.resize(n)
	var lp: float = 0.0
	var phase: float = 0.0
	for i in n:
		var t: float = float(i) / float(n)
		lp += (rng.randf_range(-1.0, 1.0) - lp) * 0.2
		phase += TAU * lerpf(140.0, 60.0, t) / float(RATE)
		data[i] = (sin(phase) * exp(-t * 9.0) * 0.6 + lp * exp(-t * 5.0) * 0.5)
	return data


## Отскок от резины: «бойнг» — тон взлетает и дрожит, как пружина, и быстро гаснет.
func _syn_boing() -> PackedFloat32Array:
	var n: int = int(0.3 * RATE)
	var data: PackedFloat32Array = PackedFloat32Array()
	data.resize(n)
	var phase: float = 0.0
	for i in n:
		var t: float = float(i) / float(n)
		var s: float = float(i) / float(RATE)
		var f: float = 170.0 + 250.0 * (1.0 - exp(-t * 7.0)) + sin(TAU * 26.0 * s) * 46.0 * (1.0 - t)
		phase += TAU * f / float(RATE)
		var env: float = minf(1.0, t * 40.0) * exp(-t * 4.2)
		data[i] = (sin(phase) * 0.55 + sin(phase * 2.0) * 0.16) * env
	return data


## Лава остыла: «пш-ш-ш» — хлопок пара и шипение, которое глохнет и темнеет (World.lava_hiss).
func _syn_lava_hiss() -> PackedFloat32Array:
	var n: int = int(0.6 * RATE)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 5150
	var data: PackedFloat32Array = PackedFloat32Array()
	data.resize(n)
	var lp: float = 0.0
	var prev: float = 0.0
	for i in n:
		var t: float = float(i) / float(n)
		# Шипение темнеет: фильтр сначала открыт, к концу пропускает меньше верха.
		lp += (rng.randf_range(-1.0, 1.0) - lp) * lerpf(0.5, 0.2, t)
		var hi: float = lp - prev * 0.6   # низ срезан: пар шипит, а не гудит
		prev = lp
		# «П» — короткий хлопок в самом начале; дальше хвост шипения с дрожью пузырьков.
		var pop: float = exp(-t * 60.0) * 0.5
		var tail: float = minf(1.0, t * 40.0) * pow(1.0 - t, 2.2) * (0.85 + 0.15 * sin(t * 95.0))
		data[i] = hi * (pop + tail) * 0.8
	return data


## Склянка разбилась: «дзынь» — три коротких высоких звона осколков и мягкий плеск воды.
func _syn_glass() -> PackedFloat32Array:
	var n: int = int(0.4 * RATE)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 2718
	var data: PackedFloat32Array = PackedFloat32Array()
	data.resize(n)
	var lp: float = 0.0
	for i in n:
		var s: float = float(i) / float(RATE)
		var v: float = 0.0
		for note in [[0.0, 3520.0], [0.025, 4186.0], [0.06, 2960.0]]:
			var dt: float = s - float(note[0])
			if dt >= 0.0:
				v += sin(TAU * float(note[1]) * dt) * exp(-dt * 38.0) * 0.22
		# Плеск — тёмный шум, который приходит чуть позже звона и глохнет.
		lp += (rng.randf_range(-1.0, 1.0) - lp) * 0.18
		var t: float = float(i) / float(n)
		v += lp * minf(1.0, t * 12.0) * pow(1.0 - t, 2.0) * 0.45
		data[i] = v
	return data


## Гондола трогается: щелчок зажима и гул мотора, набирающего ход.
func _syn_gondola_go() -> PackedFloat32Array:
	var n: int = int(0.9 * RATE)
	var data: PackedFloat32Array = PackedFloat32Array()
	data.resize(n)
	var phase: float = 0.0
	for i in n:
		var t: float = float(i) / float(n)
		var f: float = lerpf(55.0, 110.0, minf(1.0, t * 1.6))
		phase += TAU * f / float(RATE)
		var saw: float = 2.0 * (phase / TAU - floor(phase / TAU + 0.5))
		var hum: float = saw * 0.3 * minf(1.0, t * 4.0) * (1.0 - t)
		var clank: float = 0.0
		if t < 0.06:
			clank = sin(TAU * 1600.0 * float(i) / float(RATE)) * (1.0 - t / 0.06) * 0.5
		data[i] = hum + clank
	return data


## Станция: «динь-дон» — два колокольчика с мягким звоном.
func _syn_gondola_bell() -> PackedFloat32Array:
	var n: int = int(1.1 * RATE)
	var data: PackedFloat32Array = PackedFloat32Array()
	data.resize(n)
	for i in n:
		var s: float = float(i) / float(RATE)
		var v: float = 0.0
		for note in [[0.0, 988.0], [0.42, 784.0]]:
			var dt: float = s - float(note[0])
			if dt < 0.0:
				continue
			var f: float = float(note[1])
			v += (sin(TAU * f * dt) + 0.35 * sin(TAU * f * 2.01 * dt)) * exp(-dt * 4.5) * 0.32
		data[i] = v
	return data


## Колокольчик двора, «Кто стучит?» (KnockFx): одна чистая нота, а не «динь-дон» станции — по ней
## слышно ритм. Короткий удар — «соль», гаснет быстро; длинный (long) — «до» выше и долго звенит.
func _syn_knock_bell(long: bool) -> PackedFloat32Array:
	var n: int = int((1.3 if long else 0.6) * RATE)
	var f: float = 1046.5 if long else 784.0
	var fade: float = 2.8 if long else 7.0
	var data: PackedFloat32Array = PackedFloat32Array()
	data.resize(n)
	for i in n:
		var s: float = float(i) / float(RATE)
		var v: float = sin(TAU * f * s) * 0.42 + sin(TAU * f * 2.0 * s) * exp(-s * 5.0) * 0.16 \
				+ sin(TAU * f * 3.01 * s) * exp(-s * 11.0) * 0.12
		data[i] = v * exp(-s * fade) * minf(1.0, s * 500.0) * minf(1.0, 12.0 * float(n - i) / float(n))
	return data


## Удар снизу, сквозь землю: мягкий «тук» на две октавы ниже колокольчика. Призвуки 2,4 и 4,1 тона —
## стук костяшкой: басов ниже 300 Гц динамик телефона не играет. У длинного (long) в хвосте тихое
## мурлыканье — 24 толчка в секунду: то ли трубы, то ли нет.
func _syn_knock_deep(long: bool) -> PackedFloat32Array:
	var n: int = int((1.6 if long else 0.4) * RATE_LOW)
	var f: float = 261.6 if long else 196.0
	var fade: float = 4.2 if long else 10.0
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 1207
	var data: PackedFloat32Array = PackedFloat32Array()
	data.resize(n)
	var lp: float = 0.0
	var phase: float = 0.0
	for i in n:
		var s: float = float(i) / float(RATE_LOW)
		phase += TAU * f * (1.0 + 0.3 * exp(-s * 45.0)) / float(RATE_LOW)
		lp += (rng.randf_range(-1.0, 1.0) - lp) * 0.14
		var v: float = (sin(phase) * 0.40 + sin(phase * 0.5) * 0.22) * exp(-s * fade) + lp * exp(-s * 38.0) * 0.5 \
				+ sin(phase * 2.4) * exp(-s * 24.0) * 0.30 + sin(phase * 4.1) * exp(-s * 40.0) * 0.16
		if long:
			var push: float = maxf(0.0, sin(TAU * 24.0 * s))
			var swell: float = sin(PI * clampf((s - 0.25) / 1.25, 0.0, 1.0))
			var hum: float = 0.7 * sin(TAU * 98.0 * s) + 0.8 * sin(TAU * 196.0 * s) + 0.7 * sin(TAU * 392.0 * s) \
					+ 0.4 * sin(TAU * 588.0 * s)
			v += (hum * 0.12 + lp * 0.45) * push * push * swell
		data[i] = v * minf(1.0, s * 160.0) * minf(1.0, 12.0 * float(n - i) / float(n))
	return data


## Касса проката: «дзынь!» — две монетки и звонок.
func _syn_coin() -> PackedFloat32Array:
	var n: int = int(0.45 * RATE)
	var data: PackedFloat32Array = PackedFloat32Array()
	data.resize(n)
	for i in n:
		var s: float = float(i) / float(RATE)
		var v: float = 0.0
		for note in [[0.0, 1319.0], [0.09, 1976.0]]:
			var dt: float = s - float(note[0])
			if dt >= 0.0:
				v += sin(TAU * float(note[1]) * dt) * exp(-dt * 9.0) * 0.35
		data[i] = v
	return data


## Новый рекорд на табло: «та-да-да-а!» — три ноты вверх, последняя длинная.
func _syn_fanfare() -> PackedFloat32Array:
	var n: int = int(1.15 * RATE)
	var data: PackedFloat32Array = PackedFloat32Array()
	data.resize(n)
	var notes: Array = [[0.0, 0.14, 523.0], [0.15, 0.14, 659.0], [0.30, 0.8, 784.0]]
	for i in n:
		var s: float = float(i) / float(RATE)
		var v: float = 0.0
		for nt in notes:
			var dt: float = s - float(nt[0])
			if dt < 0.0 or dt > float(nt[1]):
				continue
			var f: float = float(nt[2])
			var sq: float = 1.0 if sin(TAU * f * dt) >= 0.0 else -1.0
			var env: float = minf(1.0, dt * 60.0) * (1.0 - dt / float(nt[1])) ** 0.6
			v += (sq * 0.18 + sin(TAU * f * 2.0 * dt) * 0.1) * env
		data[i] = v
	return data


## Разряд турели: писк, быстро падающий вниз, и треск искр.
func _syn_turret_zap() -> PackedFloat32Array:
	var n: int = int(0.16 * RATE)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 7303
	var data: PackedFloat32Array = PackedFloat32Array()
	data.resize(n)
	var phase: float = 0.0
	var crack: float = 0.0
	for i in n:
		var t: float = float(i) / float(n)
		phase += TAU * lerpf(2400.0, 260.0, sqrt(t)) / float(RATE)
		if rng.randf() < 0.08:
			crack = rng.randf_range(-1.0, 1.0)
		crack *= 0.6
		var u: float = 1.0 - t
		var env: float = u * u * u * minf(1.0, t * 80.0)
		data[i] = (signf(sin(phase)) * 0.45 + crack * 0.5) * env * 0.9
	return data


## Стрёкот стаи: три «насекомых» с разной частотой и ритмом щелчков.
## Щелчок — верхушка синуса ритма в 6-й степени; несущую считаем только
## внутри щелчка.
func _syn_swarm() -> PackedFloat32Array:
	var n: int = int(0.4 * RATE)
	var data: PackedFloat32Array = PackedFloat32Array()
	data.resize(n)
	var c1: float = TAU * 3100.0 / float(RATE)
	var c2: float = TAU * 3900.0 / float(RATE)
	var c3: float = TAU * 4700.0 / float(RATE)
	var g1: float = 0.0
	var g2: float = 1.7
	var g3: float = 3.9
	var d1: float = 0.0
	var d2: float = 0.0
	var d3: float = 0.0
	var env: float = 0.0
	for i in n:
		if i % CTRL == 0:
			var sec: float = float(i) / float(RATE)
			# Ритм каждого «плывёт» — стая не звучит метрономом.
			d1 = TAU * 34.0 * (1.0 + 0.08 * sin(TAU * 1.3 * sec)) / float(RATE)
			d2 = TAU * 41.0 * (1.0 + 0.08 * sin(TAU * 2.0 * sec)) / float(RATE)
			d3 = TAU * 29.0 * (1.0 + 0.08 * sin(TAU * 2.7 * sec)) / float(RATE)
			env = sin(PI * float(i) / float(n)) * 0.3
		g1 += d1
		g2 += d2
		g3 += d3
		var s: float = 0.0
		var fi: float = float(i)
		var a: float = sin(g1)
		if a > 0.0:
			a = a * a * a
			s += sin(c1 * fi) * a * a
		a = sin(g2)
		if a > 0.0:
			a = a * a * a
			s += sin(c2 * fi) * a * a
		a = sin(g3)
		if a > 0.0:
			a = a * a * a
			s += sin(c3 * fi) * a * a
		data[i] = s * env
	return data


## Шёпот двойника: полосовой шум «слогами» и еле слышный сползающий тон.
func _syn_doppel_whisper() -> PackedFloat32Array:
	var n: int = int(0.9 * RATE)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 6661
	var data: PackedFloat32Array = PackedFloat32Array()
	data.resize(n)
	var lp1: float = 0.0
	var lp2: float = 0.0
	var phase: float = 0.0
	var k_band: float = 0.0
	var k_hiss: float = 0.0
	var k_tone: float = 0.0
	var dp: float = 0.0
	for i in n:
		if i % CTRL == 0:
			var t: float = float(i) / float(n)
			# Слоги: неровный ритм ~3.6 в секунду; «с» — только на пике слога.
			var syl: float = 0.5 + 0.5 * sin(TAU * (3.6 * t + 0.15 * sin(TAU * 1.4 * t)))
			var s2: float = syl * syl
			var env: float = minf(1.0, t / 0.15) * minf(1.0, (1.0 - t) / 0.3)
			k_band = 0.55 * syl * env
			k_hiss = 0.18 * s2 * s2 * env
			k_tone = 0.05 * env
			dp = TAU * lerpf(170.0, 140.0, t) / float(RATE)
		var raw: float = rng.randf_range(-1.0, 1.0)
		lp1 = lp1 * 0.55 + raw * 0.45
		lp2 = lp2 * 0.93 + raw * 0.07
		phase += dp
		data[i] = (lp1 - lp2) * k_band + (raw - lp1) * k_hiss + sin(phase) * k_tone
	return data





# ------------------------------------------------------------------ кодирование

## Float-сигнал → 16-битный WAV. Перевод в 16 бит делает движок (WAV-файл с
## float-данными через load_from_buffer) — в разы быстрее цикла в GDScript.
func _wav(data: PackedFloat32Array, rate: int = RATE) -> AudioStreamWAV:
	var raw: PackedByteArray = data.to_byte_array()
	var buf: PackedByteArray = PackedByteArray()
	buf.resize(44)
	buf.encode_u32(0, 0x46464952)   # "RIFF"
	buf.encode_u32(4, 36 + raw.size())
	buf.encode_u32(8, 0x45564157)   # "WAVE"
	buf.encode_u32(12, 0x20746d66)  # "fmt "
	buf.encode_u32(16, 16)
	buf.encode_u16(20, 3)           # IEEE float
	buf.encode_u16(22, 1)           # моно
	buf.encode_u32(24, rate)
	buf.encode_u32(28, rate * 4)
	buf.encode_u16(32, 4)
	buf.encode_u16(34, 32)
	buf.encode_u32(36, 0x61746164)  # "data"
	buf.encode_u32(40, raw.size())
	buf.append_array(raw)
	var s: AudioStreamWAV = AudioStreamWAV.load_from_buffer(buf, {"compress/mode": 0})
	if s == null or s.format != AudioStreamWAV.FORMAT_16_BITS:
		return _to_wav(data, rate)
	return s


## Запасной путь: кодирование циклом (если движок не принял буфер).
func _to_wav(data: PackedFloat32Array, rate: int = RATE) -> AudioStreamWAV:
	var bytes: PackedByteArray = PackedByteArray()
	bytes.resize(data.size() * 2)
	for i in data.size():
		bytes.encode_s16(i * 2, int(clampf(data[i], -1.0, 1.0) * 32000.0))
	var s: AudioStreamWAV = AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = rate
	s.stereo = false
	s.data = bytes
	return s
