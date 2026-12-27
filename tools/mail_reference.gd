extends "res://tools/stall_reference.gd"
## Эталон ADR-037: почта. В каждом крае — запертый двор со ступеньками, в нём площадки, сундуки рядом и
## поодаль, копилки, прилавок, сад с корзинами и работники. Рассвет наступает раз в несколько секунд: ракета
## возвращается с рыбками и письмом, берёт из сундуков заказанное и улетает. В сундуки кладут то, что просят
## края, — вдоволь, мало или без угля на старт, — и забирают. Котик освобождает ящик, спрашивает о заказах,
## ставит и снимает площадки.
## В engine/target/mail.bin — то же, что в work.bin. Повторяет это engine/examples/verify_mail.rs.
##
##     python3 -B tools/ci_tool.py res://tools/mail_reference.gd --quit-after 2

const MAIL_OUTPUT := "res://engine/target/mail.bin"


func _run() -> void:
	_seconds = STALL_SECONDS
	_prepare()
	_open_farm()
	_play_rooms(MAIL_OUTPUT, "Почта")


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
	match _rng.randi_range(0, 15):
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
