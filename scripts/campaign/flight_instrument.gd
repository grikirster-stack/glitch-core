extends RefCounted
const Field = preload("res://scripts/campaign/flight_field.gd")
const Scope = preload("res://scripts/campaign/flight_scope.gd")
const Crossing = preload("res://scripts/campaign/flight_crossing.gd")
## Small mechanisms on the post route. A command operates one control. The host
## derives success from the resulting path, sighting or message.
const RAYS := ["beam","beam_short","beam_return"]
const DIRS := [Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT, Vector2i.UP]


static func mirrors(kind: String) -> Array:
	match kind:
		"beam_short": return [Vector2i(2,3),Vector2i(2,1),Vector2i(5,1),Vector2i(5,2)]
		"beam_return": return [Vector2i(1,3),Vector2i(1,1),Vector2i(4,1),Vector2i(4,4)]
		_: return [Vector2i(2,3),Vector2i(2,5),Vector2i(5,5),Vector2i(5,1)]


static func outlet(kind: String) -> Vector2i:
	return Vector2i(7, mirrors(kind).back().y)


static func trace(kind: String, mask: int) -> Array:
	var parts := mirrors(kind)
	var cells: Array = [Vector2i(0,3)]
	var direction := 0
	for step in 50:
		var c: Vector2i = cells.back() + DIRS[direction]
		if c.x < 0 or c.x > 7 or c.y < 0 or c.y > 6: break
		cells.append(c)
		var i := parts.find(c)
		if i >= 0:
			if mask & (1 << i): direction = [1,0,3,2][direction]
			else: direction = [3,2,1,0][direction]
	return cells


## Надписи кнопок пульта — русские ключи (# i18n: таблица): по их числу хост проверяет
## команду, переводит окно станции (FlightDesk.refresh).
static func options(kind: String) -> Array:
	if Crossing.handles(kind): return Crossing.options(kind)
	if Field.handles(kind): return Field.options(kind)
	if kind in RAYS: return ["Уголок 1  ↻","Уголок 2  ↻","Уголок 3  ↻","Уголок 4  ↻","Проверить"]   # i18n: таблица
	match kind:
		"scope": return Scope.options()
		# «Передать» у наблюдения было чужой кнопкой: вспышки в луже не передают, а записывают.
		"signal": return ["Короткая  ·","Длинная  —","Стереть","Отправить"]   # i18n: таблица
		"observe": return ["Короткая  ·","Длинная  —","Стереть","Записать"]   # i18n: таблица
		"probe": return ["Включить питание","Проверить луч «туда»","Проверить луч «обратно»"]   # i18n: таблица
		# Щит котолёта раньше открывался пультом почты: «Питание / Наружная / Обратная линия».
		"guard": return ["Включить щит","Проверить слева","Проверить справа"]   # i18n: таблица
		"glass": return ["Посылка с пером","Посылка с бокалом","Посылка с лапой"]   # i18n: таблица
		"crew": return ["Трое котиков","Четверо котиков","Там никого нет"]   # i18n: таблица
		"fault": return ["Новую печку","Уголь и линзу для маяка","Антенну"]   # i18n: таблица
		"order": return ["Кирпич и стекло","Дрова и карта","Уголь и линза"]   # i18n: таблица
		"kit": return ["Складной мост","Фонари","Беру этот!"]   # i18n: таблица
		"trial": return ["Позвать тень"]   # i18n: таблица
		"shutter": return ["Закрыть ставню"]   # i18n: таблица
		"card": return ["Перевернуть","Взять с собой"]   # i18n: таблица
		"load": return ["Погрузить"]   # i18n: таблица
		"sled": return ["Отпустить тормоз"]   # i18n: таблица
		"cat": return ["Понятно!"]   # i18n: таблица
		_: return ["Готово"]   # i18n: таблица


## Что видно на пульте — на языке игрока: собирает каждое устройство само из состояния v.
static func readout(kind: String, v: Dictionary) -> String:
	if Crossing.handles(kind): return Crossing.readout(kind,v)
	if Field.handles(kind): return Field.readout(kind,v)
	var n := int(v.get("n",0))
	if kind in RAYS:
		return Tr.s("Линия идёт слева. Поворачивай уголки 1–4, пока она не дойдёт до кольца.")
	match kind:
		"scope": return Scope.readout(v)
		"signal","observe":
			var tape := String(v.get("tape",""))
			return Tr.s("Твоя запись:   %s") % (tape.replace("s","·  ").replace("l","—  ") if tape != "" else Tr.s("пока пусто"))
		"probe": return Tr.s("Питание: %s   ·   Луч «туда»: %s   ·   Луч «обратно»: %s") % [
			Tr.s("горит") if n & 1 else Tr.s("выключено"), Tr.s("сломан!") if n & 2 else "?", Tr.s("сломан!") if n & 4 else "?"]
		"guard": return Tr.s("Щит: %s   ·   Слева: %s   ·   Справа: %s") % [
			Tr.s("включён") if n & 1 else Tr.s("выключен"), Tr.s("дыра!") if n & 2 else "?", Tr.s("дыра!") if n & 4 else "?"]
		"kit": return Tr.s(KIT_SAYS[n])
		"card": return Tr.s("Спереди: дом с двумя трубами.") if n == 0 else Tr.s("Сзади: точка, точка, тире — и подпись «Почта Снега».")
	return ""


## Пульт набора: что сказано до выбора и о каждом наборе.
# i18n: таблица
const KIT_SAYS := ["Посмотри оба набора и выбери один.","Мост: перекинешь через трещину и пройдёшь поверху.","Фонари: осветишь тёмный ход и пройдёшь понизу."]


## Returns success; intermediate controls and incorrect guesses keep their state.
static func operate(kind: String, v: Dictionary, button: int) -> bool:
	if button < 0 or button >= options(kind).size(): return false
	v.erase("note")
	if Crossing.handles(kind): return Crossing.operate(kind,v,button)
	if Field.handles(kind): return Field.operate(kind,v,button)
	var n := int(v.get("n",0))
	if kind in RAYS:
		if button < 4:
			v["n"] = n ^ (1 << button)
			return false
		if trace(kind,n).back() == outlet(kind): return true
		v["note"] = "Линия уходит мимо кольца. Поверни уголок, после которого она сворачивает не туда."   # i18n: таблица
		return false
	match kind:
		"scope": return Scope.operate(v,button)
		"signal","observe":
			var tape := String(v.get("tape",""))
			if button < 2: v["tape"] = (tape + ("s" if button == 0 else "l")).right(3)
			elif button == 2: v["tape"] = ""
			elif tape == "ssl": return true
			else:
				v["note"] = "Не тот рисунок. Посмотри ещё раз: сколько коротких и сколько длинных?"   # i18n: таблица
				v["tape"] = ""
		"probe","guard":
			if button == 0: v["n"] = n | 1
			elif n & 1: v["n"] = n | (1 << button)
			else: v["note"] = "Сначала включи питание." if kind == "probe" else "Сначала включи щит."   # i18n: таблица
			return int(v.get("n",0)) == 7
		"kit":
			if button < 2: v["n"] = button+1
			elif n > 0: return true
			else: v["note"] = "Сначала выбери: мост или фонари."   # i18n: таблица
		"card":
			if button == 0: v["n"] = 1 - n
			elif n == 1: return true
			else: v["note"] = "Сначала переверни открытку: сзади тоже что-то есть."   # i18n: таблица
		"glass","crew","fault","order":
			var correct: int = {"glass":1,"crew":0,"fault":1,"order":2}[kind]
			if button == correct: return true
			# i18n: таблица — ответы-ключи: их шлёт хост, переводит окно станции
			v["note"] = {"glass":"Тут что-то мягко шуршит. Стекло хрупкое — что из нарисованного бьётся?","crew":"Посчитай хвосты на ленте ещё раз.","fault":"Печка цела — ей нечем топиться. А стекло маяка треснуло.","order":"Не тот. Печке нужно топливо, а маяку — новое стекло."}[kind]
		_: return true
	return false
