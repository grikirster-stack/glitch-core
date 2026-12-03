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


static func options(kind: String) -> Array:
	if Crossing.handles(kind): return Crossing.options(kind)
	if Field.handles(kind): return Field.options(kind)
	if kind in RAYS: return ["Уголок 1  ↻","Уголок 2  ↻","Уголок 3  ↻","Уголок 4  ↻","Проверить"]
	match kind:
		"scope": return Scope.options()
		# «Передать» у наблюдения было чужой кнопкой: вспышки в луже не передают, а записывают.
		"signal": return ["Короткая  ·","Длинная  —","Стереть","Отправить"]
		"observe": return ["Короткая  ·","Длинная  —","Стереть","Записать"]
		"probe": return ["Включить питание","Проверить луч «туда»","Проверить луч «обратно»"]
		# Щит котолёта раньше открывался пультом почты: «Питание / Наружная / Обратная линия».
		"guard": return ["Включить щит","Проверить слева","Проверить справа"]
		"glass": return ["Посылка с пером","Посылка с бокалом","Посылка с лапой"]
		"crew": return ["Трое котиков","Четверо котиков","Там никого нет"]
		"fault": return ["Новую печку","Уголь и линзу для маяка","Антенну"]
		"order": return ["Кирпич и стекло","Дрова и карта","Уголь и линза"]
		"kit": return ["Складной мост","Фонари","Беру этот!"]
		"trial": return ["Позвать тень"]
		"shutter": return ["Закрыть ставню"]
		"card": return ["Перевернуть","Взять с собой"]
		"load": return ["Погрузить"]
		"sled": return ["Отпустить тормоз"]
		"cat": return ["Понятно!"]
		_: return ["Готово"]


static func readout(kind: String, v: Dictionary) -> String:
	if Crossing.handles(kind): return Crossing.readout(kind,v)
	if Field.handles(kind): return Field.readout(kind,v)
	var n := int(v.get("n",0))
	if kind in RAYS:
		return "Линия идёт слева. Поворачивай уголки 1–4, пока она не дойдёт до кольца."
	match kind:
		"scope": return Scope.readout(v)
		"signal","observe":
			var tape := String(v.get("tape",""))
			return "Твоя запись:   %s" % (tape.replace("s","·  ").replace("l","—  ") if tape != "" else "пока пусто")
		"probe": return "Питание: %s   ·   Луч «туда»: %s   ·   Луч «обратно»: %s" % [
			"горит" if n & 1 else "выключено","сломан!" if n & 2 else "?","сломан!" if n & 4 else "?"]
		"guard": return "Щит: %s   ·   Слева: %s   ·   Справа: %s" % [
			"включён" if n & 1 else "выключен","дыра!" if n & 2 else "?","дыра!" if n & 4 else "?"]
		"kit": return ["Посмотри оба набора и выбери один.","Мост: перекинешь через трещину и пройдёшь поверху.","Фонари: осветишь тёмный ход и пройдёшь понизу."][n]
		"card": return "Спереди: дом с двумя трубами." if n == 0 else "Сзади: точка, точка, тире — и подпись «Почта Снега»."
	return ""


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
		v["note"] = "Линия уходит мимо кольца. Поверни уголок, после которого она сворачивает не туда."
		return false
	match kind:
		"scope": return Scope.operate(v,button)
		"signal","observe":
			var tape := String(v.get("tape",""))
			if button < 2: v["tape"] = (tape + ("s" if button == 0 else "l")).right(3)
			elif button == 2: v["tape"] = ""
			elif tape == "ssl": return true
			else:
				v["note"] = "Не тот рисунок. Посмотри ещё раз: сколько коротких и сколько длинных?"
				v["tape"] = ""
		"probe","guard":
			if button == 0: v["n"] = n | 1
			elif n & 1: v["n"] = n | (1 << button)
			else: v["note"] = "Сначала включи питание." if kind == "probe" else "Сначала включи щит."
			return int(v.get("n",0)) == 7
		"kit":
			if button < 2: v["n"] = button+1
			elif n > 0: return true
			else: v["note"] = "Сначала выбери: мост или фонари."
		"card":
			if button == 0: v["n"] = 1 - n
			elif n == 1: return true
			else: v["note"] = "Сначала переверни открытку: сзади тоже что-то есть."
		"glass","crew","fault","order":
			var correct: int = {"glass":1,"crew":0,"fault":1,"order":2}[kind]
			if button == correct: return true
			v["note"] = {"glass":"Тут что-то мягко шуршит. Стекло хрупкое — что из нарисованного бьётся?","crew":"Посчитай хвосты на ленте ещё раз.","fault":"Печка цела — ей нечем топиться. А стекло маяка треснуло.","order":"Не тот. Печке нужно топливо, а маяку — новое стекло."}[kind]
		_: return true
	return false
