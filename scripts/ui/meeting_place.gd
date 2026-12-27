extends RefCounted
## Глава 5. Встреча по ту сторону линзы. Семеро пришли из своих писем,
## каждый принёс по одному мотиву игрока. Сажаем только после подтверждения.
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
var _duet := false
var _since_song := 0.0
var knocks := 0
var _answered := false


func _init() -> void:
	if Game.star_song.gift != 0:
		bloom = 1.0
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
	if _notes.is_empty() and (_duet or _planted and not _answered and _arrived and spot == BED):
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
	_answered = _answered or knocks == KnockFx.CALL.size()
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
	elif not Net.is_online() and RollCall.enabled() and RollCall.heard_song() and Game.star_song.plant(_mask()):
		_planted = true
		_sing(Game.star_song.gift)
		PlayDiary.act(Game.local_player, "story", "meeting_gift")
		Chronicle.note("seed", Chronicle.nick_of(Game.local_player))   # хроника мира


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
		return tr("Твоё семечко ждёт гостя. Споём ещё раз? Вон там, за озером, два места пока без имени.")
	if chosen == BED:
		return tr("Это я стучал! Теперь давай встретим кого-нибудь ещё. Выбери у друзей песенку для ростка.")
	return tr("Посадим эту песенку? Можно ещё послушать друзей.")


func _action() -> String:
	if spot != BED:
		return tr("К грядке")
	if Game.star_song.gift != 0:
		return tr("Спеть вместе")
	return tr("К друзьям") if chosen == BED else tr("Посадить")


func draw(c: Control, room: Rect2, back: Rect2, shut: Rect2) -> void:
	var mask := _mask()
	var title := _title() + "  ·  " + StarEchoSong.title(Game.star_song.tune(mask))
	clearing.draw(c, room, hero_x, spot, mask, landing / LANDING, bloom, _arrived, _time)
	clearing.panel(c, room, back, shut, title, _line(), _action() if _arrived and landing == 0.0 else "", mask)
