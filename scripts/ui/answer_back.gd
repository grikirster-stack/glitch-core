extends RefCounted
## Игрок отвечает Первой семёрке через телескоп. Первый слог всегда уникален.
## Храним только разговор, пока открыта линза. Ни счёт сигнала, ни имена не меняем.
const AnswerSky = preload("res://scripts/ui/answer_sky.gd")
const BEAT := 0.43
const RESEND := "Письмо сложено. Пошли ещё один сигнал из ядра!"   # i18n: таблица
# i18n: таблица
# TRANSLATORS: реплика автора письма об островке, которому игрок дал имя. Порядок StarEchoSong.SHAPES.
const REPLIES: Array[String] = [
	"Между деревьями кто-то повесил качели. Попробуем вдвоём?",
	"У лодки два весла. Одно я берегу для тебя.",
	"В окошке горит свет. А на столе две чашки молока!",
	"Здесь за одну песенку дают целую корзину вишни!",
	"На вершине следы лап. А как сюда забрались без лестницы?",
	"Я иду с одного берега. С другого уже слышны шаги!",
	"Тук-тук! Кто-то стучит с той стороны.",
	"Свет маяка добрался до моего окошка!",
	"Колесо крутится, а мука летит, как снег!",
]

var sky := AnswerSky.new()
var selected := -1
var cursor := -1
var expected := -1
var completed := 0
var heading := ""
var line := ""
var shape := -1
var waving := false
var _notes: Array[int] = []
var _played := 0
var _echo_index := 0
var _reply := 0
var _wave_due := false
var _next := 0.0


func _init() -> void:
	heading = tr("Перекличка")
	line = tr("Коснись огонька. Я начну имя, а ты допой!")


## Факт ответа у ядра остаётся в сохранении. Проходить всю
## перекличку заново при каждом возвращении в рощу не придётся.
static func can_board() -> bool:
	return not Net.is_online() and not Net.dedicated and RollCall.enabled() \
			and RollCall.heard_song() and not RollCallFx.playing()


func seat_at(seat: int) -> Vector2:
	return sky.seat_at(seat)


## Можно передумать в любой момент. Даже молчащая звезда годится для
## продолжения имени, иначе «Лу-ми» нельзя было бы спеть без синего письма.
func press(seat: int) -> void:
	if seat < 0 or seat >= RollCall.SEATS:
		return
	cursor = -1
	_reply = 0
	waving = false
	if seat != expected:
		selected = seat
		_played = 0
		expected = -1
		shape = -1
		_notes.clear()
		if not (RollCall.heard() & (1 << seat)):
			heading = tr("Перекличка")
			var land := RollCall.land_at(seat)
			if Tech.letter_done(land):
				line = Tr.s(RESEND)
			elif Game.voyage.planet_locked():
				line = Tr.s(RollCall.NOBODY_LAP)
			else:
				line = Tr.f("В краю «{land}» есть письмо. Собери его по кусочкам.",
						{"land": Tr.s(Biomes.name_of(SevenLetters.LANDS[land]))})
			return
		var mask := RollCall.mask_at(seat)
		shape = Game.star_song.shape_for(mask)
		_notes = Game.star_song.tune(mask)
	_chime(seat, false)
	heading = String(Lore.letter_author(RollCall.land_at(selected))["callsign"])
	if _notes.is_empty():
		line = tr("Мой цвет ждёт имени у озера.")
		return
	_played += 1
	heading += "  ·  " + StarEchoSong.title(_notes.slice(0, _played))
	if _played < _notes.size():
		expected = Herbarium.ORDER.find(_notes[_played])
		heading += "…"
		line = Tr.f("Твоя очередь! Нажми «{part}».", {"part": Tr.s(StarEchoSong.SYLLABLES[expected])})
		return
	expected = -1
	var before := completed
	completed |= 1 << selected
	if before == 0:
		PlayDiary.act(Game.local_player, "story", "answer_back")
	line = Tr.s(REPLIES[shape])
	_echo_index = 0
	_reply = _notes.size()
	_next = BEAT * 1.5
	# Последняя вещь тоже успеет спеть. Лапа машет только при первом замыкании круга.
	if before != RollCall.ALL and completed == RollCall.ALL:
		if RollCall.heard_song():
			_wave_due = true
		else:
			line = Tr.s(RollCall.CARD_SONG)
	if _wave_due:
		_reply += 1


func _chime(seat: int, reply: bool) -> void:
	var mask := RollCall.mask_at(seat)
	var pitch := StarEchoSong.pitch(mask)
	if reply:
		Sfx.play("cat_meow", -6.0, pitch)
	else:
		Sfx.play("knock_ding", -5.0, RollCallFx.BELL_DO * pitch)
	sky.pulse = 1.0
	sky.sounding = seat


func tick(delta: float) -> void:
	sky.tick(delta)
	if _reply <= 0:
		return
	_next -= delta
	if _next > 0.0:
		return
	_next = BEAT
	_reply -= 1
	if _echo_index == _notes.size():
		_wave_due = false
		waving = true
		heading = Tr.shown(RollCall.greeting())
		line = tr("Вижу твой огонёк! Смотри, я машу тебе лапой!")
		Sfx.play("knock_purr", -6.0)
		PlayDiary.act(Game.local_player, "story", "answer_wave")
	else:
		_chime(Herbarium.ORDER.find(_notes[_echo_index]), true)
		_echo_index += 1


## Крестовина листает круг. Начинаем с первого услышанного голоса,
## а не обязательно с самой верхней звезды.
func focus_first() -> void:
	var heard := RollCall.heard()
	for seat in RollCall.SEATS:
		if heard & (1 << seat):
			cursor = seat
			return


func key(code: int) -> bool:
	match code:
		KEY_LEFT, KEY_A, KEY_RIGHT, KEY_D:
			if cursor < 0:
				if selected < 0:
					focus_first()
					return true
				cursor = selected
			cursor = posmod(cursor + (-1 if code in [KEY_LEFT, KEY_A] else 1), RollCall.SEATS)
			return true
		KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
			if cursor < 0:
				focus_first()
			var seat := cursor
			press(seat)
			cursor = seat
			return true
	if code >= KEY_1 and code <= KEY_7:
		press(code - KEY_1)
		return true
	return false


func click(pos: Vector2) -> bool:
	for seat in RollCall.SEATS:
		if pos.distance_to(seat_at(seat)) <= sky.touch_radius():
			press(seat)
			return true
	return false


func draw(c: Control, room: Rect2, back: Rect2, shut: Rect2) -> void:
	sky.draw(c, room, back, shut, self)
