extends ScenarioBase
## Рекорд батута (docs/rubber.md, «Рекорд батута»; поручение владельца в чате, пункт 3 списка
## «На согласование»: в «Что не сделано» плейтеста хозяйства — «Рекорда прыжка на батуте нет»).
##  * раскачался на батуте в один слой и встал — «Прыжок на батуте: N клеток — это твой рекорд!»
##    и совет про резину толще; рекорд — в профиле;
##  * прыжок не выше прежнего — строки нет, рекорд прежний;
##  * батут в три слоя подбрасывает выше — «Новый рекорд батута: M клеток! Прошлый — N.», без
##    совета: толще резины не бывает;
##  * сценарии рекорд не пишут, пока сами не попросят (Player.tramp_in_scenario).

## Площадка в небе: ряд клеток P, слева батут в один слой, правее — в три.
const P: int = 30
const TILE: float = 16.0
const PAD_1: int = 0
const PAD_3: int = 6

var bx: int = 0
var top: float = float(P) * TILE
var _best0: int = 0


func run() -> void:
	player.invuln = 1.0e9
	_best0 = Profile.read_jump_best()
	Profile.write_jump_best(0)
	Player.tramp_in_scenario = true
	_build()
	await _thin()
	await _again()
	await _thick()
	await _quiet()
	Player.tramp_in_scenario = false
	Profile.write_jump_best(_best0)
	clear_input()
	finish()


func _build() -> void:
	bx = World.beacon_cell.x + 30
	if World.village_cell.x >= 0 and absi(World.village_cell.x - (bx + 10)) < 60:
		bx = World.beacon_cell.x - 60
	clear_box(Vector2i(bx - 6, 0), 24, P + 6)
	for k in 3:
		World.set_tile(bx + PAD_1 + k, P, IDs.T.RUBBER)
		for d in 3:
			World.set_tile(bx + PAD_3 + k, P + d, IDs.T.RUBBER)


func _cx(col: int) -> float:
	return float(bx + col) * TILE + 8.0


## Встать на батут над клеткой col и дождаться земли.
func _stand(col: int) -> void:
	release_all()
	player.global_position = Vector2(_cx(col), top - 11.5)
	player.vel = Vector2.ZERO
	await wait_until(func() -> bool: return player.on_ground, 2.0)
	await wait(0.2)


## Раскачаться с зажатым прыжком secs секунд, потом сесть (S) и встать.
func _pump(col: int, secs: float) -> void:
	await _stand(col)
	UI.hud.clear_notes()
	hold(KEY_SPACE)
	await wait(secs)
	release(KEY_SPACE)
	hold(KEY_S)
	await wait_until(func() -> bool: return player.on_ground and player.bounce_chain == 0, 6.0)
	release(KEY_S)
	await wait(0.3)


func _cells(n: int) -> String:
	return "%d %s" % [n, Tr.n(n, ["клетка", "клетки", "клеток"])]


func _thin() -> void:
	await _pump(PAD_1 + 1, 5.5)
	var h: int = ItemNotes.rubber_height(1)
	ok("раскачался на батуте в один слой и встал — прыжок серии %s" % _cells(h), player.last_tramp_cells == h,
			"%d клеток" % player.last_tramp_cells)
	ok("первый рекорд: строка, совет про резину толще и запись в профиль", Profile.read_jump_best() == h
			and note_has("Прыжок на батуте: %s — это твой рекорд! Чем толще резина, тем выше подбросит." % _cells(h)), _notes())


func _again() -> void:
	await _pump(PAD_1 + 1, 5.5)
	ok("прыжок не выше прежнего — про рекорд тишина, рекорд прежний", Profile.read_jump_best() == ItemNotes.rubber_height(1)
			and not note_has("рекорд"), _notes())


func _thick() -> void:
	await _pump(PAD_3 + 1, 7.0)
	var h1: int = ItemNotes.rubber_height(1)
	var h3: int = ItemNotes.rubber_height(3)
	ok("батут в три слоя подбрасывает выше — новый рекорд, прошлый назван, совета нет", h3 > h1
			and Profile.read_jump_best() == h3 and note_has("Новый рекорд батута: %s! Прошлый — %d." % [_cells(h3), h1])
			and not note_has("толще"), _notes())


func _quiet() -> void:
	Player.tramp_in_scenario = false
	Profile.write_jump_best(0)
	await _pump(PAD_1 + 1, 5.5)
	ok("сценарии рекорд не пишут, пока сами не попросят", Profile.read_jump_best() == 0 and not note_has("рекорд")
			and player.last_tramp_cells == ItemNotes.rubber_height(1), _notes())


func _notes() -> String:
	var parts: PackedStringArray = PackedStringArray()
	for n in UI.hud.notes:
		parts.append(String(n.get("text", "")))
	return " | ".join(parts)
