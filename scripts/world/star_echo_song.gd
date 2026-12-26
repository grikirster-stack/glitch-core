class_name StarEchoSong
extends RefCounted
## Первая встреча (ADR-038). Запоминаем голос всей игры, а не координаты ростка
## или озера. Оба можно потерять при перестройке двора и смене края.

## Порядок гербария совпадает со ступенями мяу-пианино, порядок масок — нет.
const SYLLABLES: Array[String] = ["Лу", "На", "Ми", "Ра", "Мур", "Ля", "Ви"]   # i18n: таблица

var fallen: bool = false
var awake: bool = false
var color: int = 0
var beats: int = 0


static func name_for(mask: int, n: int) -> String:
	if mask < 1 or mask > 7 or n not in [2, 3]:
		return ""
	var first: String = Tr.s(SYLLABLES[Herbarium.ORDER.find(mask)])
	return first + ("-" + Tr.lower(first)).repeat(n - 1)


static func pitch(mask: int) -> float:
	var step: int = Herbarium.ORDER.find(clampi(mask, 1, 7))
	return pow(2.0, float(MeowPiano.SEMI[step]) / 12.0)


## Лепесток в лапке выбирает цвет. Иначе годится первый из рюкзака.
## Радужный хранит все голоса сразу. Первый голос выбираем по красному лучу.
static func petal(inv) -> int:
	var held: ItemStack = inv.selected_stack()
	var mask: int = 0 if held.is_empty() else Herbarium.mask_of(held.id)
	if mask != 0:
		return mask
	for m in Herbarium.ORDER:
		if inv.count_of(Herbarium.petal(m)) > 0:
			return m
	return 0


static func voice(mask: int) -> int:
	return 1 if mask == LightBud.RAINBOW else mask


## В старом файле цветение уже записано в light_blooms. Не добавляем в него
## второй признак того же события. При перелёте местный счётчик остаётся дома.
func save_state(bloomed_here: bool = false) -> Dictionary:
	if not fallen and (not awake or bloomed_here) and color == 0:
		return {}
	return {"fallen": fallen, "awake": awake, "color": color, "beats": beats}


func load_state(data: Variant, bloomed: bool) -> void:
	var d: Dictionary = data if data is Dictionary else {}
	awake = bloomed or (d.get("awake") is bool and d["awake"])
	fallen = d.get("fallen") is bool and d["fallen"]
	color = 0
	beats = 0
	var c: Variant = d.get("color")
	var n: Variant = d.get("beats")
	if c is int and c >= 1 and c <= 7 and n is int and n in [2, 3]:
		color = c
		beats = n
		awake = true
		fallen = true
