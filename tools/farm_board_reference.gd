extends "res://tools/work_reference.gd"
## Эталон ADR-037: доска хозяйства. Двор тот же, что у работников, а в нём ещё почта, ростки света, заводные котики, полные
## копилки и постройки, помятые тенями. Котик нажимает строки-кнопки доски: учит работников и устраивает праздники двора, а иногда просит
## то, чего на доске уже нет. С ракетами праздника сверяем, где они взлетели и какого они цвета. Саму доску
## раз в секунду записывает и `work`, и всё, что от него: прилавок и почта.
## На остальные строки он тоже нажимает, а настоящие журнал и HUD ведут счёт зовам, звенят и показывают
## дорогу. Их часы идут в пятнадцать раз быстрее двора: зовы проходят за пять минут, а не за двадцать секунд.
## В engine/target/farm_board.bin — то же, что в work.bin. Повторяет это engine/examples/verify_farm_board.rs.
##
##     python3 -B tools/ci_tool.py res://tools/farm_board_reference.gd --quit-after 2

const BOARD_OUTPUT := "res://engine/target/farm_board.bin"
const STEP := 1.0 / 60.0
## Столько секунд проходит на часах журнала и HUD за кадр.
const LOOK := 0.25

var _feasts: GDScript
var _sky: Node2D
## Праздники, которые идут: салют и копилка, которая его ведёт.
var _salutes: Array = []
var _ui: Node
var _hud: Control
var _journal: Control
## В этой комнате журнал открыт: доску он перечитывает чаще.
var _is_seen := false
## Что в каждом кадре: сколько зовут, звенит ли колокольчик и карточки дороги и ближайшего зова.
var _bells: Array = []


func _run() -> void:
	_seconds = WORK_SECONDS
	_prepare()
	_open_farm()
	_feasts = load("res://scripts/world/yard_feast.gd")
	var sky := GDScript.new()
	sky.source_code = "extends FireworkFx\nvar shots: Array = []\n\nfunc launch(at: Vector2, look: int) -> void:\n\tshots.append([at, look])\n"
	sky.reload()
	_sky = sky.new()
	_ui = root.get_node("UI")
	_ui.fireworks = _sky
	_hud = _ui.hud
	_journal = _ui.journal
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
			bud.raid_stopped = (c.x + c.y) % 5 == 0   # по клетке, не жребием: лишнее число сдвинуло бы все комнаты
			_order_light(c)
	for i in 4:
		var desk := _place("Clockwork", _free())
		if desk != null:
			_wind(desk)
	for m: Node2D in _world.machines.values():
		if m.kind == "Pail" and _yard.has_point(m.cell):
			m.fish = _rng.randi_range(0, 30)
			m.mail_fish = 0
		if m.kind != "LightBud" and _yard.has_point(m.cell):
			m.raid_stopped = (m.cell.x + m.cell.y) % 11 == 0
	var farm: Dictionary = _farm_book.state(0)
	farm["feasts"] = _rng.randi_range(0, 12)
	farm["best"] = maxi(0, _rng.randi_range(-15, 30))
	farm["led"] = {"day": _game.day_number - _rng.randi_range(0, 2), "now": _page(), "was": _page(),
			"raid_now": _page()[0], "raid_was": _page()[0]}


func _page() -> Array:
	return range(5).map(func(_key: int) -> int: return maxi(0, _rng.randi_range(-4, 8)))


# ------------------------------------------------------------------ СМЕНА

func _play() -> Array:
	_hud.player = _hero
	_hud.reset_calls()
	_journal.board = {}
	_journal._farm_t = 0.0
	_is_seen = _rng.randi_range(0, 1) == 0
	return super()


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
		5:
			return _ask_way()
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


## Нажать строку постройки: карточка поведёт к ней.
func _ask_way() -> Array:
	var rows: Array = []
	for section: Dictionary in _journal.board.get("sections", []):
		rows.append_array(section["rows"].filter(func(row: Dictionary) -> bool: return row["cell"].x >= 0))
	if rows.is_empty():
		return []
	var number := _rng.randi_range(0, rows.size() - 1)
	var row: Dictionary = rows[number]
	if row["mark"] == _board.Mark.ASK:
		_hud.lead_to_call(_board.call_key(row))
	else:
		_hud.lead_to_row(row)
	return ["way", number]


## Кадры здесь стоят, и салют сам не идёт. Снятая копилка в игре уносит его с собой.
func _note_frame() -> void:
	for salute: Array in _salutes:
		if is_instance_valid(salute[1]) and not salute[1].is_queued_for_deletion() and salute[0].is_valid():
			salute[0].custom_step(STEP)
	_listen()
	super()


## Журнал перечитывает доску, если пора, а HUD слушает, кто зовёт. Карточку он выбирает в том же порядке, что
## в игре: сперва зов, потом постройка, которую выбрали на доске.
func _listen() -> void:
	var farm: Dictionary = _game.farm.duplicate(true)   # доска перелистывает книгу рыбок, а ядро её только читает
	_ui.player = _hero
	_journal.visible = _is_seen   # открытый он отбирает у котика лапы, поэтому открыт только здесь
	_journal._process(LOOK)
	_journal.visible = false
	_ui.player = null   # экрана здесь нет, и вещи на земле на его героя не оглядываются
	_game.farm = farm
	var rang: int = _hud.call_rings
	_hud._note_calls()
	var told := ["%d %d" % [_hud.calls, _hud.call_rings - rang]]
	if _hud._call_card_t > 0.0 and _hud._set_call_card(_hud._call_card_key) or _hud._lead_t > 0.0 and _hud._set_lead_card():
		told.append(_card())
	else:
		told.append("")
	told.append(_card() if _hud._set_call_card() else "")
	_bells.append(" | ".join(told))


func _card() -> String:
	return "%d «%s» %s %s" % [_hud.card_icon, _hud.card_text, _hud._call_caption,
			_hud.card_at if _hud.card_at != Vector2.INF else ""]


func _noted() -> Dictionary:
	var shots: Array = _sky.shots
	var bells := _bells
	_sky.shots = []
	_bells = []
	return super().merged({"shots": shots, "bells": bells, "is_seen": _is_seen})
