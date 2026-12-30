extends "res://tools/stall_reference.gd"
## Эталон ADR-037: почта. В каждом крае — запертый двор со ступеньками, в нём площадки, сундуки рядом и
## поодаль, копилки, прилавок, сад с корзинами и работники. Рассвет наступает раз в несколько секунд: ракета
## возвращается с рыбками и письмом, берёт из сундуков заказанное и улетает. В сундуки кладут то, что просят
## края, — вдоволь, мало или без угля на старт, — и забирают. Котик освобождает ящик, спрашивает о заказах,
## ставит и снимает площадки. У соседей по созвездию то одно, то другое в избытке или в нехватке: их заказы тоже висят на
## доске, посылки улетают в их папку, а доплата приходит обратно.
## В engine/target/mail.bin — то же, что в work.bin, и посылки. Повторяет это engine/examples/verify_mail.rs.
##
##     python3 -B tools/ci_tool.py res://tools/mail_reference.gd --quit-after 2

const MAIL_OUTPUT := "res://engine/target/mail.bin"
const WORLDS_FOLDER := "user://mail_reference/"
## Миры созвездия: имя, название и край.
const WORLDS: Array[Array] = [["glade", "Полянка", "forest"], ["kosmosklon", "Космосклон", "snow"], ["sonya", "Соня", "hell"]]

var _worlds: GDScript
var _mail: GDScript
var _sent := 0


func _run() -> void:
	_seconds = STALL_SECONDS
	_prepare()
	_open_farm()
	_meet_worlds()
	_play_rooms(MAIL_OUTPUT, "Почта")
	_leave_worlds()


func _meet_worlds() -> void:
	_worlds = load("res://scripts/net/links.gd")
	_mail = load("res://scripts/world/mail.gd")
	_worlds.forced = true
	_worlds.configure(WORLDS_FOLDER, "home")


func _leave_worlds() -> void:
	print("Посылок в другие миры %d" % _sent)
	_worlds.wipe()


## Комната начинается без соседей.
func _open(file: PackedByteArray) -> bool:
	_worlds.wipe()
	_worlds._ensure_dirs()
	return super(file)


## Новости почты, которые хозяин ещё не услышал, игра хранит свёртками для перевода, а ядро — словами.
func _play() -> Array:
	var seconds := super()
	var mail: Dictionary = _game.farm.get(0, {}).get("mail", {})
	if mail.has("news"):
		var tr: GDScript = load("res://scripts/core/tr.gd")
		mail["news"] = mail["news"].map(func(words: String) -> String: return tr.shown(words))
	return seconds


func _pack_bag() -> void:
	_hero.inv.slots[3] = ItemStack.new(IDs.I.MAIL_PAD, 4)


# ------------------------------------------------------------------ ДВОР

## Площадка на полу, сундуки, иногда копилка — и прилавок по соседству.
func _market() -> void:
	var c := _free()
	while _yard.has_point(c + Vector2i.DOWN) and _empty(c + Vector2i.DOWN):
		c.y += 1
	if _place("Mail", c) != null:
		for i in _rng.randi_range(0, 3):
			var chest := _place("Chest", c + Vector2i(_rng.randi_range(-7, 7), _rng.randi_range(-3, 1)))
			if chest != null:
				_pack(chest)
		if _rng.randi_range(0, 1) == 0:
			_place("Pail", c + Vector2i(_rng.randi_range(-5, 5), 0))
	if _rng.randi_range(0, 2) == 0:
		super()


## Чего ждут края от этого котика.
func _asked() -> Array:
	var farm: Dictionary = _game.farm.get(0, {})
	return farm.get("mail", {}).get("orders", [])


## Посылки: чего-то вдвое больше, чем просят, чего-то ровно столько, а чего-то не хватит. Уголь на старт —
## не всегда.
func _pack(chest: Node2D) -> void:
	for i in chest.slots.size():
		chest.slots[i] = ItemStack.new()
	for o: Array in _asked():
		if _rng.randi_range(0, 4) > 0:
			var count: int = [o[2], o[2], o[2] * 2, _rng.randi_range(1, o[2])][_rng.randi_range(0, 3)]
			chest.slots[_rng.randi_range(0, 11)] = ItemStack.new(o[1], count)
	if _rng.randi_range(0, 4) > 0:
		chest.slots[_rng.randi_range(12, 23)] = ItemStack.new(IDs.I.COAL, _rng.randi_range(1, 30))


# ------------------------------------------------------------------ СМЕНА

func _happen() -> Array:
	var number := _pick(["Mail"])
	if number < 0:
		return super()
	var pad: Node2D = _world.machines.values()[number]
	match _rng.randi_range(0, 19):
		16, 17, 18:
			return _change_worlds()
		19:
			return _pay()
		0, 1, 2, 3:
			_game.time_of_day = [0.0395, 0.0395, 0.0395, 0.2, 0.655][_rng.randi_range(0, 4)]
			return ["clock", _game.time_of_day]
		4, 5, 6, 7, 8:
			var chests: Array = load("res://scripts/machines/workplace.gd").chests_near(pad.cell)
			if not chests.is_empty():
				var chest: Node2D = chests[_rng.randi_range(0, chests.size() - 1)]
				_pack(chest)
				return ["chest", _world.machines.values().find(chest),
						chest.slots.map(func(s: ItemStack) -> Array: return [s.id, s.count])]
		9, 10, 11, 12:
			# К самой площадке: у неё E забирает рыбок. В воздухе котик к нажатию уже пролетел бы мимо.
			var c: Vector2i = pad.cell + Vector2i(_rng.randi_range(-1, 1), 0)
			var at: Vector2 = _world.cell_to_world(c) + Vector2(0.0, -3.5)
			if _world.is_solid_cell(c + Vector2i.DOWN) \
					and not _world.rect_solid_hero(Rect2(at - Vector2(6.0, 11.0), Vector2(12.0, 22.0))):
				_hero.global_position = at
				_hero.vel = Vector2.ZERO
				_mark = pad
				return ["stand", at]
	return super()


# ------------------------------------------------------------------ СОЗВЕЗДИЕ

## Чего ждут соседи других миров и чего у них в избытке. Кто-то из них спит.
func _change_worlds() -> Array:
	var worlds: Array = []
	for world: Array in WORLDS:
		var awake := _rng.randi_range(0, 4) > 0
		var keeper: String = ["", "Иней", "Попрыгун"][_rng.randi_range(0, 2)]
		var asks := _goods(3, 40)
		var gives := _goods(2, 60)
		var card := {"id": world[0], "name": world[1], "biome": world[2], "port": 1, "players": 0, "max": 8,
				"proto": root.get_node("Net").PROTO, "t": Time.get_unix_time_from_system() + 1000000.0 if awake else 0.0,
				"keeper": keeper, "orders": _keyed(asks), "gives": _keyed(gives)}
		var file := FileAccess.open(WORLDS_FOLDER + "worlds/%s.json" % world[0], FileAccess.WRITE)
		file.store_string(JSON.stringify(card))
		file.close()
		worlds.append([world[0], world[1], world[2], awake, keeper, asks, gives])
	_worlds.neighbors(true)
	return ["worlds", worlds]


func _goods(most: int, count: int) -> Array:
	var goods: Array = []
	for i in _rng.randi_range(0, most):
		var item: int = _mail.WORLD_GOODS.keys()[_rng.randi_range(0, _mail.WORLD_GOODS.size() - 1)]
		if goods.all(func(row: Array) -> bool: return row[0] != item):
			goods.append([item, _rng.randi_range(1, count)])
	return goods


func _keyed(goods: Array) -> Array:
	return goods.map(func(row: Array) -> Array: return [IDs.I.keys()[row[0]], row[1]])


## Сосед другого мира доплатил за посылку: вещами или рыбками.
func _pay() -> Array:
	var world: Array = WORLDS[_rng.randi_range(0, WORLDS.size() - 1)]
	var goods := _goods(1, 120)
	var fish := _rng.randi_range(1, 9) if goods.is_empty() else 0
	_mail.receive_back(0, world[1], goods, fish)
	return ["paid", world[0], world[1], goods, fish]


## Посылки, которые улетели за эту секунду.
func _noted() -> Dictionary:
	var parcels: Array = []
	for world: Array in WORLDS:
		var folder := WORLDS_FOLDER + "parcels/%s/" % world[0]
		if not DirAccess.dir_exists_absolute(folder):
			continue
		for name in DirAccess.get_files_at(folder):
			var parcel: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(folder + name))
			var goods: Array = _worlds.parse_items(parcel["items"], true)
			var row: Array = [world[0], parcel["nick"], goods[0][0], goods[0][1]]
			var back: Dictionary = parcel.get("back", {})
			if not back.is_empty():
				row.append_array([int(back["uid"]), IDs.I.keys().find(back["item"]), int(back["n"]), int(back["fish"])])
			parcels.append(row)
			DirAccess.remove_absolute(folder + name)
	_sent += parcels.size()
	return super().merged({"parcels": parcels})
