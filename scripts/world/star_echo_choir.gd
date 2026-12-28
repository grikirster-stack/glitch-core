extends RefCounted
## Голоса над берегом (ADR-039). Нужны только для встречи с игроком:
## трогать машину, сам цветок или превращать голоса в физические тела незачем.

const ICON := Vector2(-51, -42)
const CHANGE := -1
const NONE := 0
## Чего лапе не хватает для следующего имени: лепестка в лапке у котика или нового дела двора. «Мне» здесь не
## скажешь: своих слов у того, кто за лапой, ещё нет, он только повторяет.
const TAKE_PETAL := "В рюкзаке новый лепесток! Возьми его в лапку и покажи лапе."   # i18n: таблица
const NEED_FISH := "Пусть удочка поймает рыбку. Покажи лапе новый лепесток — за рощей появится озеро."   # i18n: таблица
const NEED_WORK := "Лапа ждёт новое дело двора! Подойдут выпечка, продажа, рейс червя, тележка или свет."   # i18n: таблица

var shape: int = 0
var second: int = 0
var _icon: Texture2D
var _colors: Array[int] = []
var _revision := -1
var _current := 0
var _preview := 0


func clear() -> void:
	shape = 0
	second = 0
	_icon = null


## Лепесток для следующего имени выбирают сами. Без лепестка в лапке
## старый жест E по-прежнему зовёт рощу, даже если в сумке семь цветов.
static func held(inv) -> int:
	var st: ItemStack = inv.selected_stack()
	if st.is_empty():
		return 0
	var mask := Herbarium.mask_of(st.id)
	return mask if mask != LightBud.RAINBOW else 0


func begin(mask: int) -> void:
	var song := Game.star_song
	second = song.color if song.words.is_empty() else int(song.words.back().color)
	pick(song.next_shape(), mask)


func pick(value: int, mask: int) -> void:
	shape = value
	_icon = SkyBackdrop.shape_icon(shape, LightBud.tone_of(mask)) if shape != 0 else null


func notes(mask: int, length: int) -> Array[int]:
	return StarEchoSong.compose(mask, second, length)


func _sync(preview: int) -> void:
	var song := Game.star_song
	if _revision == song.sky_key and _current == song.color and _preview == preview:
		return
	_revision = song.sky_key
	_current = song.color
	_preview = preview
	_colors.clear()
	if song.color == 0:
		return
	_colors.append(song.color)
	for word in song.words:
		_colors.append(word.color)
	if preview != 0:
		_colors.append(preview)


func _place(i: int) -> Vector2:
	# Центры на сетке мира. Тап и E по клетке выбирают один голос.
	var x := (i * 2 - _colors.size() + 1) * 16
	return Vector2(x, -85 + (6 if absi(x) > 60 else 0))


## Положительное число — нота. Слева от ладони можно сменить форму.
func choice(at: Vector2, preview: int) -> int:
	_sync(preview)
	if _colors.size() < 2:
		return NONE
	if preview != 0 and Rect2(ICON - Vector2(18, 18), Vector2(36, 36)).has_point(at):
		return CHANGE
	for i in _colors.size():
		if Rect2(_place(i) - Vector2(16, 16), Vector2(32, 32)).has_point(at):
			return _colors[i]
	return NONE


func draw(c: Node2D, preview: int, voice: int, pulse: float) -> void:
	_sync(preview)
	if _colors.size() < 2:
		return
	if _icon != null:
		c.draw_circle(ICON, 19, Color("#252445D9"))
		c.draw_texture(_icon, ICON - Vector2(16, 14))
		if Game.star_song.next_shape(shape) != shape:
			for i in 4:
				c.draw_rect(Rect2(ICON.x - 3 + i, ICON.y + 16 + i, 7 - 2 * i, 1), StarEchoArt.LIGHT)
	for i in _colors.size():
		var mask := _colors[i]
		var at := _place(i)
		var sound := pulse if mask == voice else 0.0
		if preview != 0 and mask == second:
			c.draw_arc(at, 14, 0, TAU, 24, StarEchoArt.LIGHT, 2.0)
		StarEchoArt.singer(c, at, LightBud.tone_of(mask), Game.game_time + i * 0.4, sound)


## Новый лепесток есть, а новой формы нет: какое дело двора её откроет.
static func wants() -> String:
	return NEED_WORK if Game.star_song.worked & (1 << 1) else NEED_FISH


## Котик позвал рощу с пустыми лапками. Новый лепесток уже в рюкзаке — сказать, что с ним делать: загадка
## отправила бы растить его ещё раз. У загадки несколько решений. Предлагаем один ещё не спетый цвет.
func clue(inv) -> String:
	if Game.star_song.new_petal(inv) != 0:
		return TAKE_PETAL if Game.star_song.next_shape() != 0 else wants()
	for mask in Herbarium.ORDER:
		if mask < 8 and Game.star_song.shape_for(mask) < 0:
			return Tr.pack("Мудрец: какой голос прячется в этом свете? Подсказка — %s.", [Tr.word(Herbarium.HOW[mask])])
	return ""
