extends "res://tools/work_reference.gd"
## Эталон ADR-037: доска хозяйства. Двор тот же, что у работников, а в нём ещё почта, ростки света и полные
## копилки. Котик нажимает строки-кнопки доски: учит работников и устраивает праздники двора, а иногда просит
## то, чего на доске уже нет. С ракетами праздника сверяем, где они взлетели и какого они цвета. Саму доску
## раз в секунду записывает и `work`, и всё, что от него: прилавок и почта.
## В engine/target/farm_board.bin — то же, что в work.bin. Повторяет это engine/examples/verify_farm_board.rs.
##
##     python3 -B tools/ci_tool.py res://tools/farm_board_reference.gd --quit-after 2

const BOARD_OUTPUT := "res://engine/target/farm_board.bin"
const STEP := 1.0 / 60.0

var _feasts: GDScript
var _sky: Node2D
## Праздники, которые идут: салют и копилка, которая его ведёт.
var _salutes: Array = []


func _run() -> void:
	_seconds = WORK_SECONDS
	_prepare()
	_open_farm()
	_feasts = load("res://scripts/world/yard_feast.gd")
	var sky := GDScript.new()
	sky.source_code = "extends FireworkFx\nvar shots: Array = []\n\nfunc launch(at: Vector2, look: int) -> void:\n\tshots.append([at, look])\n"
	sky.reload()
	_sky = sky.new()
	root.get_node("UI").fireworks = _sky
	_play_rooms(BOARD_OUTPUT, "Доска хозяйства")


# ------------------------------------------------------------------ ДВОР

func _furnish(room: Rect2i, circuit: int) -> void:
	super(room, circuit)
	_salutes = []
	_game.star_song.load_state(null, false)   # раскрылся цветок света — просыпается звёздное эхо, а его в ядре ещё нет
	for i in _rng.randi_range(0, 2):
		_place("Mail", _free())
	for i in 5:
		var c := _free()
		while _yard.has_point(c + Vector2i.DOWN) and _empty(c + Vector2i.DOWN):
			c.y += 1
		var bud := _place("LightBud", c)
		if bud != null:
			_grow_bud(bud)
			_order_light(c)
	for m: Node2D in _world.machines.values():
		if m.kind == "Pail" and _yard.has_point(m.cell):
			m.fish = _rng.randi_range(0, 30)
			m.mail_fish = 0
	var farm: Dictionary = _farm_book.state(0)
	farm["feasts"] = _rng.randi_range(0, 12)
	farm["best"] = maxi(0, _rng.randi_range(-15, 30))
	farm["led"] = {"day": _game.day_number - _rng.randi_range(0, 2), "now": _page(), "was": _page(),
			"raid_now": _page()[0], "raid_was": _page()[0]}


func _page() -> Array:
	return range(5).map(func(_key: int) -> int: return maxi(0, _rng.randi_range(-4, 8)))


# ------------------------------------------------------------------ СМЕНА

func _happen() -> Array:
	match _rng.randi_range(0, 9):
		0, 1, 2:
			return _buy()
		3, 4:
			var number := _pick(["Pail"])
			if number >= 0:
				var pail: Node2D = _world.machines.values()[number]
				pail.fish = _rng.randi_range(0, 30)
				pail.mail_fish = mini(pail.mail_fish, pail.fish)
				return ["fish", number, pail.fish, pail.mail_fish]
	return super()


## Нажать строку-кнопку, а иногда — ту, которой на доске уже нет.
func _buy() -> Array:
	var deals: Array = [{"feast": 1}, {"teach": _rng.randi_range(0, 15) | _rng.randi_range(1, 4) << 4}]
	if _rng.randi_range(0, 4) > 0:
		deals = []
		for section: Dictionary in _board.build(_hero)["sections"]:
			for row: Dictionary in section["rows"]:
				if row.has("action"):
					deals.append(row["action"])
	if deals.is_empty():
		return []
	var deal: Dictionary = deals[_rng.randi_range(0, deals.size() - 1)]
	if deal.has("teach"):
		var lesson: Dictionary = _workers.teach(_hero, deal["teach"])
		return ["teach", deal["teach"], int(lesson["ok"]), _tr.shown(lesson["text"])]
	var known := get_processed_tweens()
	var feast: Dictionary = _feasts.hold(_hero)
	for tween: Tween in get_processed_tweens():
		if not known.has(tween):
			_salutes = [[tween, _pails.of_owner(0)[0]]]
	return ["feast", int(feast["ok"]), _tr.shown(feast["text"])]


## Кадры здесь стоят, и салют сам не идёт. Снятая копилка в игре уносит его с собой.
func _note_frame() -> void:
	for salute: Array in _salutes:
		if is_instance_valid(salute[1]) and not salute[1].is_queued_for_deletion() and salute[0].is_valid():
			salute[0].custom_step(STEP)
	super()


func _noted() -> Dictionary:
	var shots: Array = _sky.shots
	_sky.shots = []
	return super().merged({"shots": shots})
