extends RefCounted
## Глава 5. Встреча по ту сторону линзы. Семеро пришли из своих писем,
## каждый принёс по одному мотиву игрока. Сажаем только после подтверждения.
##
## По сети летит каждый у своей линзы, а семечко одно на всех: сажает хост (RollCall.plant), и цветок вырастает у
## того, кто сейчас на поляне, и ждёт того, кто прилетит потом. Кто стоит рядом у той же линзы, идёт следом (mates).
const Clearing = preload("res://scripts/ui/meeting_clearing.gd")
const AnswerSky = preload("res://scripts/ui/answer_sky.gd")
const LANDING := 2.2
const BED := -1
## Посадили, и цветок допел — столько секунд тихо: дочитать «Вдруг кто-то тоже ищет нас?» А потом снизу отвечают сами,
## даже если с котёнком не петь: раньше тот, кто уходил сразу, последних слов главы не слышал.
const HUSH := 6.0
# i18n: таблица
# TRANSLATORS: Первая семёрка у рощи. Реплики продолжают семь писем, порядок SevenLetters.LANDS.
const LINES: Array[String] = [
	"Помнишь стук из-под снега? Тук, тук, ту-у-ук! Я до сих пор так мигаю, когда жду друзей.",
	"Тень снова пришла на чай. Впервые она не стала за мной повторять. Подвинула мне стул!",
	"У меня ещё есть пустая табличка. Теперь я знаю, что на ней написать. «Мы тебя ждали».",
	"Мне сверху всё видно. Когда ты поёшь, у Мурры во сне шевелится одно ухо.",
	"Приложи ухо к земле. Слышишь? Теперь у стука два сердца. Одно из них твоё.",
	"Шестеро моих котят учились зевать. А этот научился у тебя растить целые миры!",
	"Копать больше не надо. Тот, кого мы искали под землёй, сидит у грядки. И лапки все в земле!",
]

var clearing := Clearing.new()
var chosen := BED
var spot := BED
var hero_x := Clearing.stop_at(BED)
var landing := LANDING
var bloom := 0.0
var _arrived := true
var _notes: Array[int] = []
var _beat := 0.0
var _time := 0.0
var _planted := false
## Попросили хост посадить, а он ещё не ответил.
var _asked := false
## Друзья на поляне: котик → где он сейчас. Кто в какой комнате, игра и так знает (Player.guest_house).
var mates: Dictionary = {}
## В какой игре последние слова главы здесь уже слышали.
static var _heard_in := ""
var _duet := false
var _since_song := 0.0
var knocks := 0
var _answered := false


func _init() -> void:
	if Game.star_song.gift != 0:
		bloom = 1.0
		# Семечко посадил друг, а этот котик здесь впервые: «На этот раз стучу не я!» услышит и он.
		_planted = Net.is_online() and _heard_in != Game.fish_run
	if GlitchFx.calm:
		landing = 0.25
	Sfx.play("knock_ding", -7.0, 0.8)


func _walk_to(seat: int) -> void:
	spot = seat
	_duet = false
	knocks = 0
	clearing.reply = 0.0
	clearing.voice = 0.0
	_notes.clear()
	_arrived = false
	if seat != BED:
		chosen = seat
	_tick_walk(0.0)


func _tick_walk(delta: float) -> void:
	var goal := Clearing.stop_at(spot)
	hero_x = move_toward(hero_x, goal, 174.0 * delta)
	if hero_x != goal:
		return
	_arrived = true
	_sing(_mask())


func _mask() -> int:
	if spot == BED and Game.star_song.gift != 0:
		return Game.star_song.gift
	return Game.star_song.color if chosen == BED else RollCall.mask_at(chosen)


func _sing(mask: int, together: bool = false) -> void:
	_duet = together
	knocks = 0
	_since_song = -0.75 if together else -HUSH
	_notes = Game.star_song.tune(mask)
	_beat = 0.0


func tick(delta: float) -> void:
	if not GlitchFx.calm:
		_time += delta
	if Game.star_song.gift != 0 and bloom == 0.0 and not _planted:
		_sprout()   # посадил друг, пока мы здесь
	_tick_mates(delta)
	if landing > 0.0:
		landing = maxf(0.0, landing - delta)
		if landing == 0.0:
			PlayDiary.act(Game.local_player, "story", "meeting_place")
			_sing(_mask())
	elif not _arrived:
		_tick_walk(delta)
	if bloom < 1.0 and _planted:
		bloom = minf(1.0, bloom + delta * 0.75)
		if bloom == 1.0:
			Sfx.play("knock_purr", -4.0)
	clearing.reply = maxf(0.0, clearing.reply - delta)
	clearing.voice = maxf(0.0, clearing.voice - delta)
	if landing == 0.0 and _notes.is_empty() and (_duet or _planted and not _answered and _arrived and spot == BED):
		_listen(delta)
	if not _notes.is_empty():
		_beat -= delta
		if _beat <= 0.0:
			var note: int = _notes.pop_front()
			_beat = 0.38
			clearing.voice = 0.26
			clearing.duet = _duet
			Sfx.play("cat_meow" if spot == BED else "knock_ding", -6.0,
					StarEchoSong.pitch(note) * (1.0 if spot == BED else RollCallFx.BELL_DO))
			if _duet:
				Sfx.play("knock_ding", -9.0, RollCallFx.BELL_DO * StarEchoSong.pitch(note))


## Два коротких, один длинный, как под колокольчиком в начале игры.
## Молчащие места отвечают светом и без звука. Для игры это не новый сигнал.
func _listen(delta: float) -> void:
	_since_song += delta
	if knocks >= KnockFx.CALL.size() or _since_song < float(KnockFx.CALL[knocks][0]):
		return
	var long_note: bool = KnockFx.CALL[knocks][2]
	knocks += 1
	if knocks == KnockFx.CALL.size():
		_answered = true
		_heard_in = Game.fish_run
	clearing.reply = KnockFx.FADE_LONG if long_note else KnockFx.FADE_SHORT
	Sfx.play("knock_purr" if long_note else "knock_deep", -2.0)


func _act() -> void:
	if not _arrived:
		return
	if spot != BED:
		_walk_to(BED)
	elif Game.star_song.gift != 0:
		_sing(Game.star_song.gift, true)
	elif chosen == BED:
		_walk_to(Herbarium.ORDER.find(Game.star_song.color))
	elif Net.is_authority():
		_sown(RollCall.plant(Game.local_player, _mask()))
	elif not _asked:
		_asked = true
		InvOps.send(NetCodec.InvOp.NAME, {"shape": StarEchoSong.SEED, "color": _mask()},
				func(done: bool, _why: String) -> void: _sown(done))


## Хост ответил. Опоздали — на грядке уже цветок друга.
func _sown(done: bool) -> void:
	_asked = false
	if done:
		PlayDiary.act(Game.local_player, "story", "meeting_gift")
	if Game.star_song.gift != 0 and not _planted:
		_sprout()


## Семечко в земле, чьё бы оно ни было: цветок растёт и поёт, а потом снизу отвечают.
func _sprout() -> void:
	_planted = true
	if _arrived and spot == BED and landing == 0.0:
		_sing(Game.star_song.gift)


## Кто стоит рядом у той же линзы — в обсерватории или в каюте котолёта, — тот идёт следом и на поляне.
func _tick_mates(delta: float) -> void:
	var me: Player = Game.local_player
	var room: Node2D = me.guest_house() if Net.is_online() and is_instance_valid(me) else null
	var now: Dictionary = {}
	if room != null:
		for h: Player in Knock.heroes():
			if h == me or h.guest_house() != room or now.size() == Clearing.MATES:
				continue
			var goal := Clearing.mate_at(spot, now.size())
			now[h] = move_toward(float(mates.get(h, goal)), goal, 174.0 * delta)
	mates = now


func key(code: int) -> bool:
	if landing > 0.0:
		return false
	if code >= KEY_1 and code <= KEY_7:
		_walk_to(code - KEY_1)
	elif code in [KEY_LEFT, KEY_A, KEY_RIGHT, KEY_D]:
		var step := -1 if code in [KEY_LEFT, KEY_A] else 1
		var start := (3 if step < 0 else 2) if spot == BED else spot
		_walk_to(posmod(start + step, RollCall.SEATS))
	elif code in [KEY_E, KEY_SPACE, KEY_ENTER, KEY_KP_ENTER]:
		_act()
	else:
		return false
	return true


func place_at(seat: int) -> Vector2:
	return clearing.place_at(AnswerSky._room(), seat, hero_x)


func action_rect() -> Rect2:
	return clearing.action_rect(AnswerSky._room())


func click(pos: Vector2) -> void:
	if landing > 0.0:
		return
	var room := AnswerSky._room()
	if action_rect().has_point(pos):
		_act()
		return
	for side in [-1, 1]:
		if clearing.arrow(room, side).has_point(pos):
			key(KEY_LEFT if side < 0 else KEY_RIGHT)
			return
	var seat := clearing.near(room, pos, hero_x)
	if seat >= BED:
		_walk_to(seat)


func _title() -> String:
	if landing > 0.0:
		return tr("Точка сбора")
	if spot != BED:
		return String(Lore.letter_author(RollCall.land_at(spot))["callsign"])
	if chosen == BED and Game.star_song.gift == 0:
		return Tr.shown(RollCall.greeting())
	return tr("Котёнок")


func _line() -> String:
	if landing > 0.0:
		return tr("Вижу рощу! Семь огоньков… Ой, у них хвосты!")
	if spot != BED:
		return Tr.s(LINES[RollCall.land_at(spot)])
	if Game.star_song.gift != 0:
		if knocks == KnockFx.CALL.size():
			return tr("Тук, тук, ту-у-ук… Ты тоже слышишь? На этот раз стучу не я!")
		if _planted:
			return tr("Смотри, ещё семечко! Оставим его тут. Вдруг кто-то тоже ищет нас?")
		if Net.is_online():
			# TRANSLATORS: по сети семечко одно на всех друзей: «ваше» — их общее
			return tr("Ваше семечко ждёт гостя. Споём ещё раз? Вон там, за озером, два места пока без имени.")
		return tr("Твоё семечко ждёт гостя. Споём ещё раз? Вон там, за озером, два места пока без имени.")
	if chosen == BED:
		return tr("Это я стучал! Теперь давай встретим кого-нибудь ещё. Выбери у друзей песенку для ростка.")
	return tr("Посадим эту песенку? Можно ещё послушать друзей.")


func _action() -> String:
	if spot != BED:
		return tr("К грядке")
	if _asked:
		return ""
	if Game.star_song.gift != 0:
		return tr("Спеть вместе")
	return tr("К друзьям") if chosen == BED else tr("Посадить")


func draw(c: Control, room: Rect2, back: Rect2, shut: Rect2) -> void:
	var mask := _mask()
	var title := _title() + "  ·  " + StarEchoSong.title(Game.star_song.tune(mask))
	clearing.draw(c, room, hero_x, spot, mask, landing / LANDING, bloom, _arrived, _time, mates)
	clearing.panel(c, room, back, shut, title, _line(), _action() if _arrived and landing == 0.0 else "", mask)
