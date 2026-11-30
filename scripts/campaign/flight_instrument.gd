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
	if kind in RAYS: return ["I  ↻","II  ↻","III  ↻","IV  ↻","Проверить путь"]
	match kind:
		"scope": return Scope.options()
		"signal","observe": return ["Короткая  ·","Длинная  —","Стереть","Передать"]
		"probe": return ["Питание","Наружная линия","Обратная линия"]
		"glass": return ["Ящик с пером","Ящик с бокалом","Ящик с лапой"]
		"crew": return ["Трое котиков","Четверо котиков","Три погасших фонаря"]
		"fault": return ["Сменить печку","Привезти линзу и уголь","Привезти антенну"]
		"order": return ["Кирпич и стекло","Дрова и карта","Уголь и линза"]
		"kit": return ["Развернуть мост","Испытать фонари","Закрепить ящик"]
		"trial": return ["Дать пробный сигнал"]
		"shutter": return ["Задвинуть ставню"]
		"card": return ["Перевернуть","Убрать в журнал"]
		"load": return ["Закрепить груз"]
		"sled": return ["Отпустить тормоз"]
		"cat": return ["Записать в журнал"]
		_: return ["Готово"]


static func readout(kind: String, v: Dictionary) -> String:
	if Crossing.handles(kind): return Crossing.readout(kind,v)
	if Field.handles(kind): return Field.readout(kind,v)
	var n := int(v.get("n",0))
	if kind in RAYS:
		return "Начало слева. Конец отмечен кольцом. Поворачивай секции I–IV."
	match kind:
		"scope": return Scope.readout(v)
		"signal","observe": return "Лента   %s" % String(v.get("tape","")).replace("s","·  ").replace("l","—  ")
		"probe": return "Питание %s   ·   Выход %s   ·   Вход %s" % ["●" if n & 1 else "○","×" if n & 2 else "○","×" if n & 4 else "○"]
		"kit": return ["Выбери комплект для испытания.","Два пролёта соединяют берега разлома.","Фонари освещают соседние повороты галереи."][n]
		"card": return "Лицевая сторона · две трубы" if n == 0 else "Оборот · · —   Почта Снега"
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
		v["note"] = "Посмотри, у какой секции путь уходит мимо кольца."
		return false
	match kind:
		"scope": return Scope.operate(v,button)
		"signal","observe":
			var tape := String(v.get("tape",""))
			if button < 2: v["tape"] = (tape + ("s" if button == 0 else "l")).right(3)
			elif button == 2: v["tape"] = ""
			elif tape == "ssl": return true
			else:
				v["note"] = "Ответа нет. Дождись начала следующей серии вспышек."
				v["tape"] = ""
		"probe":
			if button == 0: v["n"] = n | 1
			elif n & 1: v["n"] = n | (1 << button)
			else: v["note"] = "Сначала нужен пробный импульс от питания."
			return int(v.get("n",0)) == 7
		"kit":
			if button < 2: v["n"] = button+1
			elif n > 0: return true
			else: v["note"] = "Сначала испытай один из двух комплектов."
		"card":
			if button == 0: v["n"] = 1 - n
			elif n == 1: return true
			else: v["note"] = "На обороте тоже есть рисунок."
		"glass","crew","fault","order":
			var correct: int = {"glass":1,"crew":0,"fault":1,"order":2}[kind]
			if button == correct: return true
			v["note"] = {"glass":"Внутри глухо шуршит упаковка.","crew":"Посчитай силуэты. Последняя вспышка стоит отдельно.","fault":"От печки идёт дым. Рассмотри стекло маяка.","order":"Сверь груз с ответом снежной станции."}[kind]
		_: return true
	return false
