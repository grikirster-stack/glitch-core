class_name RollCallFx
extends Node2D
## Перекличка над ядром — как она звучит и выглядит (RollCall; ADR-039, глава 4).
##
## Партитура — список [секунда, что, какой]: ядро стучит позывной, семь мест отвечают по очереди, а снизу
## повторяют. Когда в сборе все и котёнок знает семь голосов, вместо повтора — тишина, его песня, «А кто
## восьмой?», и огоньки улетают на небо. Огоньки встают кругом, а середина пустая — та же картинка, что в
## телескопе Звёздочки: семь звёзд вокруг пустого места. Промолчал — на его месте тусклая точка.
##
## Клеток мира и сохранения не трогает, только светит, как лампа: котика и ядро видно и ночью. Строки в ленту
## даёт тот, кто считает мир (NetCoop.team_notify). При «Меньше глитча» волн и вспышек нет.

enum { CALL, SEAT, TWIN, ECHO, SAY, HUSH, SING, JOIN, ASK, EIGHTH, LEAVE }

## Когда ядро начинает стучать и сколько ждать первого ответа после позывного, с.
const CALL_AT: float = 0.8
const CALL_REST: float = 1.5
## Отозвался — позывной над огоньком надо успеть прочесть; промолчал — в гамме просто дырка.
const VOICE: float = 1.15
const SILENT: float = 0.5
## Двойник повторяет слово в слово, но с опозданием; следующий его дожидается.
const TWIN_LATE: float = 0.95
const TWIN_REST: float = 0.9
const ECHO_REST: float = 0.9
const SAY_REST: float = 1.3
## Все замолчали: столько ждём, пока кто-то наберётся храбрости.
const HUSH_REST: float = 2.6
const SING_BEAT: float = 0.62
const JOIN_BEAT: float = 0.42
const ASK_REST: float = 2.2
const EIGHTH_REST: float = 2.0
const STAY: float = 3.0
const STAY_LONG: float = 6.0
## Огонёк слетает с неба и улетает обратно, с.
const FLY: float = 0.45
const RISE: float = 1.3
const SKY: float = 230.0
## Середина круга — на столько px выше ядра; радиус круга.
const HIGH: float = 64.0
const RADIUS: float = 34.0
## Луч позывного: сколько летит вверх, с.
const BEAM: float = 0.9
const RING_R: float = 96.0
## Облачко в кругу: сколько висит позывной и на сколько px низ облачка ниже середины. Вопрос — ниже: над ним
## глаза.
const HAIL: float = 1.6
const HAIL_LOW: float = 8.0
const ASK_LOW: float = 25.0
const ASK_COLS: int = 12
const SILVER: Color = Color(0.72, 0.78, 0.94)
const EYE: Color = Color("#FFE9A8")
const LIGHT_R: float = 144.0
const LIGHT_POWER: float = 1.1
## Колокольчик звенит на «соль», а гамма начинается с «до».
const BELL_DO: float = 0.66742

## Перекличка, которая идёт сейчас (одна на игру).
static var live: RollCallFx = null

var answers: int = 0
var tune: Array[int] = []
## У кого из ответивших завёлся двойник (место в кругу; −1 — ни у кого).
var twin: int = -1
var score: Array = []
## Сколько событий партитуры уже было (проверки) и что прозвучало: ноты ответов по порядку.
var struck: int = 0
var rang: Array[int] = []
var _t: float = 0.0
var _seed: int = 0
var _invite := false
## Когда каждое место отвечает: огонёк слетает к этому мигу.
var _seat_at: Array[float] = []
var _twin_at: float = -10.0
var _hush_at: float = INF
var _wake_at: float = INF
var _eighth_at: float = INF
var _leave_at: float = INF
## Вспышки, 1 → 0: котёнок поёт, семеро подхватили.
var _voice: float = 0.0
var _join: float = 0.0
## Лучи позывного [возраст, длинный ли] и круги снизу (возраст).
var _beams: Array = []
var _rings: Array[float] = []
## Облачко: слова, когда сказаны, до какого мига висят и чьи (место в кругу; −1 — всех семерых).
var _said: PackedStringArray = PackedStringArray()
var _said_at: float = 0.0
var _said_till: float = -1.0
var _speaker: int = -1
var _light: Dictionary = {}
var _glow: Node2D = null
var _bubble: Node2D = null


## Начать перекличку: bits — кто отзовётся (RollCall.answers), p_tune — имя рощи, если котёнок споёт сам.
static func play(bits: int, p_tune: Array[int] = []) -> RollCallFx:
	stop()
	var fx: RollCallFx = RollCallFx.new()
	fx.answers = bits
	fx.tune = p_tune
	# Knock отмечает голоса сразу после play. Приглашение даём в конце
	# песни, только если в этом кругу кто-нибудь заговорил впервые.
	fx._invite = bits != 0 and RollCall.fresh() != 0
	for seat in RollCall.SEATS:
		if (bits >> seat) & 1 and bool(Lore.letter_author(RollCall.land_at(seat))["impostor"]):
			fx.twin = seat
	fx.score = score_of(bits, p_tune, fx.twin)
	live = fx
	World.add_world_node(fx)
	return fx


static func playing() -> bool:
	return live != null and is_instance_valid(live) and not live.is_queued_for_deletion()


## Мир сменился или начался другой забег.
static func stop() -> void:
	if playing():
		live.queue_free()
	live = null


static func score_of(bits: int, p_tune: Array[int], p_twin: int = -1) -> Array:
	var out: Array = []
	for hit in KnockFx.CALL:
		out.append([CALL_AT + float(hit[0]), CALL, int(bool(hit[2]))])
	var t: float = float(out[-1][0]) + CALL_REST
	for seat in RollCall.SEATS:
		out.append([t, SEAT, seat])
		var here: bool = ((bits >> seat) & 1) != 0
		if here and seat == p_twin:
			out.append([t + TWIN_LATE, TWIN, seat])
			t += TWIN_REST
		t += VOICE if here else SILENT
	t += ECHO_REST
	if p_tune.is_empty():
		for hit in KnockFx.CALL:
			out.append([t + float(hit[0]), ECHO, int(bool(hit[2]))])
		t = float(out[-1][0]) + SAY_REST
		out.append([t, SAY, 0])
		out.append([t + STAY, LEAVE, 0])
		return out
	out.append([t, HUSH, 0])
	t += HUSH_REST
	for i in p_tune.size():
		out.append([t, SING, i])
		t += SING_BEAT
	t += SING_BEAT
	for i in p_tune.size():
		out.append([t, JOIN, i])
		t += JOIN_BEAT
	t += JOIN_BEAT
	out.append([t, SAY, 1])
	t += ASK_REST
	out.append([t, ASK, 0])
	t += EIGHTH_REST
	out.append([t, EIGHTH, 0])
	out.append([t + STAY_LONG, LEAVE, 0])
	return out


func _ready() -> void:
	z_index = 21   # над WorldFX, под туманом — как конверты над терминалами
	var plain: CanvasItemMaterial = CanvasItemMaterial.new()
	plain.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	material = plain
	var bright: CanvasItemMaterial = CanvasItemMaterial.new()
	bright.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	bright.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_glow = Node2D.new()
	_glow.material = bright
	_glow.show_behind_parent = true
	_glow.draw.connect(_draw_glow)
	add_child(_glow)
	_bubble = Node2D.new()
	_bubble.use_parent_material = true
	_bubble.draw.connect(_draw_bubble)
	add_child(_bubble)
	_seed = World.world_seed
	global_position = World.cell_to_world(Game.core_cell if Game.core_placed() else World.beacon_cell)
	_seat_at.resize(RollCall.SEATS)
	_seat_at.fill(INF)
	for step in score:
		match int(step[1]):
			SEAT:
				_seat_at[int(step[2])] = float(step[0])
			LEAVE:
				_leave_at = float(step[0])


func _exit_tree() -> void:
	_shine(0.0)
	if live == self:
		live = null


## Свет круга: зажёгся с первым огоньком, вполсилы, когда они улетают, и погас вместе с ними.
func _shine(power: float) -> void:
	World.remove_light_source(_light)
	_light = World.add_light_source(global_position + _middle() * 0.5, LIGHT_R, power) if power > 0.0 else {}


## Сколько секунд длится вся перекличка.
func length() -> float:
	return _leave_at + RISE + 0.1 * float(RollCall.SEATS)


func _process(delta: float) -> void:
	if World.world_seed != _seed or Game.state != Game.State.PLAYING:
		queue_free()   # мир сменился: отвечать некому
		return
	_t += delta
	while struck < score.size() and _t >= float(score[struck][0]):
		_strike(int(score[struck][1]), int(score[struck][2]))
		struck += 1
	_voice = maxf(0.0, _voice - delta / SING_BEAT)
	_join = maxf(0.0, _join - delta / (JOIN_BEAT * 1.6))
	for i in range(_beams.size() - 1, -1, -1):
		_beams[i][0] = float(_beams[i][0]) + delta
		if float(_beams[i][0]) >= BEAM:
			_beams.remove_at(i)
	for i in range(_rings.size() - 1, -1, -1):
		_rings[i] += delta
		if _rings[i] >= KnockFx.RING_TIME:
			_rings.remove_at(i)
	queue_redraw()
	_glow.queue_redraw()
	_bubble.queue_redraw()
	if _t >= length():
		queue_free()


func _strike(what: int, k: int) -> void:
	match what:
		CALL:
			_beams.append([0.0, k == 1])
			_sound("knock_dong" if k == 1 else "knock_ding", Vector2.ZERO, -3.0)
		SEAT:
			if ((answers >> k) & 1) != 0:
				rang.append(k)
				if _light.is_empty():
					_shine(LIGHT_POWER)
				_say(Tr.f(RollCall.HAIL, {"name": _callsign(k)}), HAIL, HAIL_LOW, k)
				_sound("knock_ding", _seat(k), -2.0, _note(k))
				_wink(RollCall.mask_at(k))
		TWIN:
			_twin_at = _t
			_say("…%s…" % _callsign(k), HAIL, HAIL_LOW, k)
			_sound("knock_ding", _seat(k), -13.0, _note(k))
		ECHO:
			if not GlitchFx.calm:
				_rings.append(0.0)
			_sound("knock_purr" if k == 1 else "knock_deep", Vector2(0.0, float(KnockFx.UNDER * World.TILE)), 0.0)
		SAY:
			_tell(RollCall.line(answers) if k == 0 else RollCall.sings_line(tune))
			if answers != 0:
				PlayDiary.act(Game.local_player, "story", "roll_call" if k == 0 else "kitten_song")
		HUSH:
			_hush_at = _t
		SING:
			if k == 0:
				_wake_at = _t
			_voice = 1.0
			var sung: String = StarEchoSong.title(tune.slice(0, k + 1))
			_say(sung + ("!" if k == tune.size() - 1 else "…"), 4.0, ASK_LOW)
			_sound("cat_meow", _middle(), -4.0, StarEchoSong.pitch(tune[k]))
			_wink(tune[k])
		JOIN:
			_hush_at = INF
			_join = 1.0
			_sound("knock_ding", _middle(), -3.0, BELL_DO * StarEchoSong.pitch(tune[k]))
			_wink(tune[k])
			if k == tune.size() - 1:
				_sound("knock_dong", _middle(), -5.0, BELL_DO)
		ASK:
			_say(Tr.s(RollCall.ASK), EIGHTH_REST, ASK_LOW)
			_sound("knock_ding", _middle(), -6.0)
		EIGHTH:
			_eighth_at = _t
			_say(Tr.shown(RollCall.greeting()), _leave_at - _t, ASK_LOW)
			_tell(RollCall.eighth_line())
			_sound("fanfare", _middle(), -9.0)
			PlayDiary.act(Game.local_player, "story", "eighth")
		LEAVE:
			if _invite:
				_tell(RollCall.invite_line(tune))
			if not _light.is_empty():
				_shine(LIGHT_POWER * 0.5)


## Вещь, которую назвали этим голосом, мигает на горизонте в ответ.
static func _wink(mask: int) -> void:
	if is_instance_valid(Game.star_echo):
		Game.star_echo.wink(mask)


func _tell(line: String) -> void:
	if Net.is_authority():
		NetCoop.team_notify(line, RollCall.COLOR)


static func _callsign(k: int) -> String:
	return String(Lore.letter_author(RollCall.land_at(k))["callsign"])


## Нота места k: гамма от «до», как у клавиш мяу-пианино.
static func _note(k: int) -> float:
	return BELL_DO * StarEchoSong.pitch(RollCall.mask_at(k))


## Звук у ядра; котик далеко — колокольчики и песня доносятся тихо и ниоткуда.
func _sound(id: String, at: Vector2, db: float, pitch: float = 1.0) -> void:
	if Sfx.in_earshot(global_position + at):
		Sfx.play_at(id, global_position + at, db, pitch)
	elif id != "knock_deep" and id != "knock_purr":
		Sfx.play(id, db - 14.0, pitch)


## Слова в облачке посреди круга: место одно, и карточка HUD его не закрывает.
func _say(text: String, secs: float, low: float, k: int = -1) -> void:
	_said = SpeechBubble.wrap(text, ASK_COLS if k < 0 else 24, 3)
	_said_at = _t
	_said_till = _t + secs
	_speaker = k
	_bubble.position = _middle() + Vector2(0.0, low)


# ------------------------------------------------------------------ РИСУНОК

## Точки ниже — от ядра (координаты узла).
static func _middle() -> Vector2:
	return Vector2(0.0, -HIGH)


## Место k в кругу: огоньки чуть покачиваются, каждый по-своему.
func _seat(k: int) -> Vector2:
	var sway: float = 0.0 if GlitchFx.calm else 1.4 * sin(_t * 1.5 + float(k) * 1.9)
	return (_middle() + RollCall.seat_dir(k) * RADIUS + Vector2(0.0, sway)).round()


## Где огонёк k сейчас и насколько ярок: [место, яркость]; яркость 0 — ещё не прилетел или уже улетел.
func _star(k: int) -> Array:
	var from: float = _seat_at[k] - FLY
	if ((answers >> k) & 1) == 0 or _t < from:
		return [Vector2.ZERO, 0.0]
	var at: Vector2 = _seat(k)
	if _t < _seat_at[k]:
		var way: float = Motion.ease_out((_t - from) / FLY)
		return [(_middle() - Vector2(0.0, SKY)).lerp(at, way).round(), way]
	var up: float = (_t - _leave_at - 0.1 * float(k)) / RISE
	if up > 0.0:
		return [(at - Vector2(0.0, SKY * Motion.ease_in(up))).round(), 1.0 - clampf(up, 0.0, 1.0)]
	var light: float = 1.0
	if _t > _hush_at:
		light = lerpf(1.0, 0.35, clampf((_t - _hush_at) / 0.8, 0.0, 1.0))
	return [at, light]


## Звезда-крестик цвета tone: чёрная кайма, чтобы её было видно и на дневном небе. Такая же — в телескопе и
## у сложенного письма в журнале.
static func star(canvas: CanvasItem, at: Vector2, tone: Color, arm: float, light: float = 1.0) -> void:
	var p: Vector2 = at.round()
	var r: float = maxf(1.0, roundf(arm))
	var mid: float = maxf(0.0, roundf(arm * 0.4))
	var edge: Color = Color(StarEchoArt.INK, 0.55 * light)
	canvas.draw_rect(Rect2(p.x - r - 1.0, p.y - 1.0, r * 2.0 + 3.0, 3.0), edge)
	canvas.draw_rect(Rect2(p.x - 1.0, p.y - r - 1.0, 3.0, r * 2.0 + 3.0), edge)
	canvas.draw_rect(Rect2(p.x - r, p.y, r * 2.0 + 1.0, 1.0), Color(tone, light))
	canvas.draw_rect(Rect2(p.x, p.y - r, 1.0, r * 2.0 + 1.0), Color(tone, light))
	canvas.draw_rect(Rect2(p - Vector2(mid, mid), Vector2(mid, mid) * 2.0 + Vector2.ONE), Color(tone.lightened(0.35), light))
	canvas.draw_rect(Rect2(p, Vector2.ONE), Color(1.0, 1.0, 1.0, light))


func _draw() -> void:
	if not PixelCanvas.can_draw():
		return
	for k in RollCall.SEATS:
		var now: Array = _star(k)
		if float(now[1]) > 0.0:
			var loud: float = 2.0 if k == _speaker and _t < _said_till else 0.0   # огонёк, который говорит, больше
			star(self, now[0], RollCall.tone(k), 5.0 + loud + 1.5 * _join, float(now[1]))
		elif ((answers >> k) & 1) == 0 and _t >= _seat_at[k] and _t < _leave_at:
			star(self, _seat(k), SILVER, 2.0, 0.42)   # промолчал: место есть, а огонька нет
	var ghost: float = 1.0 - (_t - _twin_at) / HAIL
	if ghost > 0.0 and twin >= 0:
		star(self, _seat(twin) + Vector2(8.0, 6.0), SILVER, 3.0, 0.6 * ghost)
	if _t >= _wake_at:
		_draw_eyes(_middle() - Vector2(0.0, 6.0))
	if _t >= _eighth_at:
		_draw_eighth()


## Глаза в пустой середине: открылись, моргают, а на каждый слог жмурятся. Самого котёнка не видно — он внутри.
func _draw_eyes(at: Vector2) -> void:
	var life: float = _t - _wake_at
	var fade: float = 1.0 - clampf((_t - _leave_at) / 0.6, 0.0, 1.0)
	if fade <= 0.0:
		return
	var shut: bool = life < 0.12 or fade < 0.5 or fposmod(life, 2.9) > 2.78
	var singing: bool = _voice > 0.35
	for side in [-7.0, 7.0]:
		var eye: Vector2 = at + Vector2(float(side), 0.0)
		draw_rect(Rect2(eye - Vector2(3.0, 2.0), Vector2(7.0, 5.0)), Color(StarEchoArt.INK, 0.55 * fade))
		draw_rect(Rect2(eye - Vector2(2.0, 3.0), Vector2(5.0, 1.0)), Color(StarEchoArt.INK, 0.55 * fade))
		draw_rect(Rect2(eye + Vector2(-2.0, 3.0), Vector2(5.0, 1.0)), Color(StarEchoArt.INK, 0.55 * fade))
		if singing:
			draw_rect(Rect2(eye + Vector2(-2.0, 0.0), Vector2.ONE), Color(EYE, fade))
			draw_rect(Rect2(eye + Vector2(-1.0, -1.0), Vector2(3.0, 1.0)), Color(EYE, fade))
			draw_rect(Rect2(eye + Vector2(2.0, 0.0), Vector2.ONE), Color(EYE, fade))
		elif shut:
			draw_rect(Rect2(eye + Vector2(-2.0, 0.0), Vector2(5.0, 1.0)), Color(EYE, fade))
		else:
			draw_rect(Rect2(eye - Vector2(2.0, 1.0), Vector2(5.0, 3.0)), Color(EYE, fade))
			draw_rect(Rect2(eye - Vector2(1.0, 2.0), Vector2(3.0, 5.0)), Color(EYE, fade))
			draw_rect(Rect2(eye - Vector2(0.0, 1.0), Vector2(1.0, 3.0)), Color(StarEchoArt.INK, fade))
			draw_rect(Rect2(eye - Vector2(1.0, 2.0), Vector2.ONE), Color(1.0, 1.0, 1.0, fade))


## Восьмая звезда: из середины круга — к котику, чьё имя назвали. По сети — к каждому; у товарища над
## головой ещё и ник, звезда — над ним.
func _draw_eighth() -> void:
	var way: float = Motion.ease_out((_t - _eighth_at) / 0.9)
	var fade: float = 1.0 - clampf((_t - _leave_at) / RISE, 0.0, 1.0)
	for h in Knock.heroes():
		var over: float = Player.SIZE.y * 0.5 + (16.0 if h == Game.local_player else 26.0)
		var beat: float = 0.0 if GlitchFx.calm else 0.06 * sin(_t * 4.0)
		StarEchoArt.draw_star(self, _middle().lerp(to_local(h.global_position) - Vector2(0.0, over), way), (0.55 + beat) * fade)


func _draw_bubble() -> void:
	if PixelCanvas.can_draw() and _t < _said_till:
		SpeechBubble.draw(_bubble, _said, 0.0, minf(1.0, (_said_till - _t) / SpeechBubble.FADE),
				(_t - _said_at) / SpeechBubble.GROW)


## Свет: лучи позывного, ореолы огоньков, круги снизу и сияние в середине.
func _draw_glow() -> void:
	if not PixelCanvas.can_draw() or DB.glow_texture == null:
		return
	var calm: float = 0.5 if GlitchFx.calm else 1.0
	for beam in _beams:
		var k: float = float(beam[0]) / BEAM
		var tall: float = 64.0 if bool(beam[1]) else 26.0
		var y: float = roundf(-SKY * 1.3 * Motion.ease_in(0.35 + 0.65 * k))
		_glow.draw_rect(Rect2(-2.0, y - tall, 4.0, tall), Color(1.0, 1.0, 1.0, 0.75 * (1.0 - k) * calm))
		_halo(Vector2(0.0, y - tall * 0.5), 22.0, Color(Game.RELAY_COLOR, 0.8 * (1.0 - k) * calm))
		_halo(Vector2.ZERO, 40.0, Color(Game.RELAY_COLOR, 0.7 * (1.0 - k) * calm))
	for k in RollCall.SEATS:
		var now: Array = _star(k)
		if float(now[1]) > 0.0:
			_halo(now[0], 15.0 + 9.0 * _join * calm, Color(RollCall.tone(k), 0.75 * float(now[1])))
	for age in _rings:
		KnockFx.dots(_glow, Vector2.ZERO, lerpf(12.0, RING_R, Motion.ease_out(age / KnockFx.RING_TIME)),
				Color(KnockFx.WARM, 0.6 * (1.0 - age / KnockFx.RING_TIME)))
	if _t >= _wake_at:
		var fade: float = 1.0 - clampf((_t - _leave_at) / RISE, 0.0, 1.0)
		var warm: Color = LightBud.tone_of(tune[0]).lerp(KnockFx.WARM, 0.35)
		_halo(_middle(), 30.0 + 16.0 * _voice * calm, Color(warm, (0.4 + 0.45 * _voice * calm) * fade))


func _halo(at: Vector2, r: float, color: Color) -> void:
	_glow.draw_texture_rect(DB.glow_texture, Rect2(at - Vector2(r, r), Vector2(r, r) * 2.0), false, color)
