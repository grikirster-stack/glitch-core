class_name StarEchoSong
extends RefCounted
## Первая встреча (ADR-038). Запоминаем голос всей игры, а не координаты ростка
## или озера. Оба можно потерять при перестройке двора и смене края.

## Порядок гербария совпадает со ступенями мяу-пианино, порядок масок — нет.
const SYLLABLES: Array[String] = ["Лу", "На", "Ми", "Ра", "Мур", "Ля", "Ви"]   # i18n: таблица
## Номера форм стабильны в файле. Первая роща по-прежнему хранится в color и beats.
## «Врата», а не «Ворота»: ворота в игре уже есть, в них забивают мячик, и на других языках это Goal и Gol.
const SHAPES: Array[String] = ["Роща", "Озеро", "Домик", "Базар", "Гора", "Мост", "Врата", "Маяк", "Мельница"]   # i18n: таблица
const ALL_WORK := 0x1FE
const EXTRA := 6
## В просьбе к хосту (InvOp.NAME) на месте формы: не имя, а семечко в новом мире (RollCall.plant).
const SEED := 255

var fallen: bool = false
var awake: bool = false
var color: int = 0
var beats: int = 0
var worked: int = 0
var words: Array[Dictionary] = []
var sky_key: int = 0
var dream: int = 0
var gift: int = 0


func remember(shape: int) -> void:
	if shape > 0 and shape < SHAPES.size():
		worked |= 1 << shape


func shape_for(mask: int) -> int:
	if mask == color and color != 0:
		return 0
	for word in words:
		if word.color == mask:
			return int(word.shape)
	return -1


func unused() -> int:
	var bits := worked
	for word in words:
		bits &= ~(1 << int(word.shape))
	return 0 if words.size() >= EXTRA else bits


## После последней доступной формы снова предлагаем первую.
func next_shape(after: int = 0) -> int:
	var bits := unused()
	for i in 8:
		var shape := (after + i) % 8 + 1
		if bits & (1 << shape):
			return shape
	return 0


func tune(mask: int) -> Array[int]:
	var result: Array[int] = []
	if mask == color and color != 0:
		for i in beats:
			result.append(color)
	else:
		for word in words:
			if word.color == mask:
				result.assign(word.notes)
				break
	return result


static func title(notes: Array[int]) -> String:
	var text := ""
	for mask in notes:
		var part := Tr.s(SYLLABLES[Herbarium.ORDER.find(mask)])
		text += part if text.is_empty() else "-" + Tr.lower(part)
	return text


## То же для Tr.pack: слоги — словами каталога, и каждый прочтёт имя на своём языке.
static func packed(notes: Array[int]) -> String:
	var parts: Array = []
	for mask in notes:
		parts.append(Tr.word(SYLLABLES[Herbarium.ORDER.find(mask)], not parts.is_empty()))
	return Tr.join(parts, "-")


## Первый слог всегда новый, поэтому у имён нет тёзок и инструмент сразу
## знает, какой мотив играют. Второй выбирают из уже знакомых голосов.
static func compose(mask: int, second: int, size: int) -> Array[int]:
	var notes: Array[int] = [mask, second]
	# Нежелательные пары из ADR-038 («ми-на», «ра-на», «ви-на»).
	if size == 3 or (second == 2 and mask in [4, 3, 7]):
		notes.append(mask)
	return notes


func learn(shape: int, mask: int, notes: Array[int]) -> bool:
	if color == 0 or shape <= 0 or shape >= SHAPES.size() or not (unused() & (1 << shape)):
		return false
	if mask < 1 or mask > 7 or shape_for(mask) != -1 or notes.size() not in [2, 3]:
		return false
	if notes[1] != mask and shape_for(notes[1]) < 0:
		return false
	if notes != compose(mask, notes[1], notes.size()):
		return false
	words.append({"shape": shape, "color": mask, "notes": notes.duplicate()})
	sky_key += 1
	return true


## В Точке сбора оставляем один цвет на всю игру. Мотивы и рисунок неба остаются прежними.
func plant(mask: int) -> bool:
	if gift != 0 or not _gift_known(mask):
		return false
	gift = mask
	return true


func _gift_known(mask: int) -> bool:
	return color >= 1 and color <= 7 and beats in [2, 3] and words.size() == EXTRA \
			and mask >= 1 and mask <= 7 and shape_for(mask) >= 0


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


## Лепесток цвета, который за озером ещё не поёт, — в рюкзаке inv (0 — нет). Радужный годится только роще.
func new_petal(inv) -> int:
	for mask in Herbarium.ORDER:
		if mask != LightBud.RAINBOW and shape_for(mask) < 0 and inv.count_of(Herbarium.petal(mask)) > 0:
			return mask
	return 0


static func voice(mask: int) -> int:
	return 1 if mask == LightBud.RAINBOW else mask


## В старом файле цветение уже записано в light_blooms. Не добавляем в него
## второй признак того же события. При перелёте местный счётчик остаётся дома.
func save_state(bloomed_here: bool = false) -> Dictionary:
	if not fallen and (not awake or bloomed_here) and color == 0 and worked == 0:
		return {}
	var data := {"fallen": fallen, "awake": awake, "color": color, "beats": beats}
	if worked != 0:
		data["worked"] = worked
	if not words.is_empty():
		data["words"] = words.duplicate(true)
	if dream > 0:
		data["dream"] = dream
	if _gift_known(gift):
		data["gift"] = gift
	return data


func load_state(data: Variant, bloomed: bool) -> void:
	var d: Dictionary = data if data is Dictionary else {}
	awake = bloomed or (d.get("awake") is bool and d["awake"])
	fallen = d.get("fallen") is bool and d["fallen"]
	color = 0
	beats = 0
	words.clear()
	dream = 0
	gift = 0
	sky_key += 1
	var bits: Variant = d.get("worked")
	worked = int(bits) if bits is int and bits >= 0 and bits <= ALL_WORK and not (bits & 1) else 0
	var c: Variant = d.get("color")
	var n: Variant = d.get("beats")
	if c is int and c >= 1 and c <= 7 and n is int and n in [2, 3]:
		color = c
		beats = n
		awake = true
		fallen = true
	if color == 0 or not d.get("words") is Array:
		return
	var entries: Array = d.words
	for i in mini(entries.size(), EXTRA):
		var entry: Variant = entries[i]
		if not entry is Dictionary or not entry.get("shape") is int or not entry.get("color") is int:
			continue
		var raw: Variant = entry.get("notes")
		if not raw is Array or raw.size() not in [2, 3]:
			continue
		var notes: Array[int] = []
		for note: Variant in raw:
			if not note is int or note < 1 or note > 7:
				break
			notes.append(note)
		if notes.size() == raw.size():
			learn(entry.shape, entry.color, notes)
	var seen: Variant = d.get("dream")
	if seen is int and seen in [3, 5, 7] and seen <= words.size() + 1:
		dream = seen
	var planted: Variant = d.get("gift")
	if planted is int:
		plant(planted)
