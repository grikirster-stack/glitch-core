extends ScenarioBase
## Макет двора у Большого дерева (docs/adr/0012-home-yard.md, этап Д0): файл мира
## worlds/home_yard.json. Макет показывают владельцу и детям, поэтому он должен оставаться
## играбельным, пока двор не переехал в генерацию:
##  * файл разбирается без ошибок и предупреждений, дерево стоит там, где задумано;
##  * ствол твёрдый, дупло у корней и листва — проходные, настилы держат;
##  * под стволом можно пройти насквозь, не прыгая;
##  * с батута у ствола котик на когтях добирается до макушки;
##  * батут справа подбрасывает выше правой площадки;
##  * фонарики светят, в сундуках — гостинцы; снятый файл возвращает обычный мир.

const FILE: String = "res://worlds/home_yard.json"
var _seed0: int = 0
## Левый нижний угол постройки: столбец и ряд земли под ней.
var _x0: int = 0
var _gy: int = 0


func run() -> void:
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_seed0 = World.world_seed
	var plain_hash: int = hash(World.tiles)
	var src: String = FileAccess.get_file_as_string(FILE)
	var r: Dictionary = WorldPack.parse(src)
	ok("файл макета разобран без ошибок и предупреждений", bool(r["ok"]) and (r["errors"] as Array).is_empty()
			and (r["warnings"] as Array).is_empty(), "%s / %s" % [str(r["errors"]), str(r["warnings"])])
	ok("файл макета применён", WorldPack.apply_text(src) == "" and WorldPack.active())
	_make()
	await wait(0.4)
	var tree: Dictionary = World.pack_structures[0] if not World.pack_structures.is_empty() else {}
	var rect: Rect2i = tree.get("rect", Rect2i())
	# Место — слева у лагеря; если там по сиду стоит Мурград, файл мира сам сдвигает постройку.
	ok("Большое дерево встало: 48 × 27 клеток, лагерь не задет", bool(tree.get("ok", false)) and rect.size == Vector2i(48, 27)
			and (rect.end.x <= World.W / 2 - 20 or rect.position.x >= World.W / 2 + 20),
			"%s, %s" % [str(rect), String(tree.get("why", ""))])
	_x0 = rect.position.x
	_gy = rect.end.y
	_blocks()
	await _walk_through()
	await _climb()
	await _bounce()
	WorldPack.clear()
	_make()
	ok("файл снят — обычный мир", not WorldPack.active() and hash(World.tiles) == plain_hash)
	clear_input()
	finish()


## Клетка макета: столбец x от левого края, высота h над землёй двора (0 — первый ряд над травой).
func _c(x: int, h: int) -> Vector2i:
	return Vector2i(_x0 + x, _gy - 1 - h)


func _blocks() -> void:
	var bark: int = WorldPack.tile_id("custom:bark")
	var hollow: int = WorldPack.tile_id("custom:hollow")
	var leaf: int = WorldPack.tile_id("custom:leaf")
	ok("ствол твёрдый, дупло у корней и листва — проходные", World.get_tile_v(_c(23, 6)) == bark and World.is_solid_cell(_c(23, 6))
			and World.get_tile_v(_c(23, 0)) == hollow and not World.is_solid_cell(_c(23, 0)) and not World.is_solid_cell(_c(25, 1))
			and World.get_tile_v(_c(24, 23)) == leaf and not World.is_solid_cell(_c(24, 23)),
			"ствол %d, дупло %d, листва %d" % [World.get_tile_v(_c(23, 6)), World.get_tile_v(_c(23, 0)), World.get_tile_v(_c(24, 23))])
	ok("настилы держат: нижняя площадка, домик, правая площадка", World.is_solid_cell(_c(16, 6)) and World.is_solid_cell(_c(12, 11))
			and World.is_solid_cell(_c(29, 9)))
	var shaft_free: bool = true
	for h in range(1, 17):
		shaft_free = shaft_free and not World.is_solid_cell(_c(21, h))
	ok("лаз вдоль левого бока ствола свободен до макушки, внизу — батут", shaft_free and World.get_tile_v(_c(21, 0)) == IDs.T.RUBBER)
	ok("батут справа — два слоя резины, корыто с водой, мухоморные подушки", World.get_tile_v(_c(35, 0)) == IDs.T.RUBBER
			and World.get_tile_v(_c(35, 1)) == IDs.T.RUBBER and World.get_tile_v(_c(41, 0)) == IDs.T.WATER
			and World.get_tile_v(_c(6, 0)) == IDs.T.MUSH_CAP)
	ok("фонарик на макушке светит", World.light_at(_c(23, 18)) >= 0.8, "%.2f" % World.light_at(_c(23, 18)))
	var gifts: int = 0
	for cell in [_c(17, 0), _c(13, 12)]:
		var m = World.machines.get(cell)
		if m is Chest and chest_count(m, IDs.I.APPLE) > 0 and chest_count(m, IDs.I.FIREWORK) > 0:
			gifts += 1
	ok("в сундуках у корней и в домике — гостинцы", gifts == 2, "%d" % gifts)


func _walk_through() -> void:
	stand_at_cell(_c(29, 0))
	await wait(0.2)
	hold(KEY_A)
	var inside: bool = await wait_until(func() -> bool: return World.world_to_cell(player.global_position).x <= _x0 + 22, 4.0)
	release(KEY_A)
	ok("под стволом можно пройти насквозь, не прыгая", inside and player.on_ground,
			"столбец %d" % (World.world_to_cell(player.global_position).x - _x0))


func _climb() -> void:
	stand_at_cell(_c(21, 1))
	await wait(0.2)
	hold(KEY_D)
	hold(KEY_SPACE)
	var up: bool = await wait_until(func() -> bool:
		return player.on_ground and _height() >= 14.5 and World.world_to_cell(player.global_position).x >= _x0 + 22, 6.0)
	release(KEY_D)
	release(KEY_SPACE)
	ok("с батута у ствола котик на когтях добирается до макушки", up, "высота %.1f, столбец %d" % [_height(),
			World.world_to_cell(player.global_position).x - _x0])


func _bounce() -> void:
	stand_at_cell(_c(35, 2))
	await wait(0.2)
	var top: Dictionary = {"h": 0.0}
	hold(KEY_SPACE)
	await wait_until(func() -> bool:
		top["h"] = maxf(float(top["h"]), _height())
		return float(top["h"]) >= 12.0, 4.0)
	release(KEY_SPACE)
	ok("батут справа подбрасывает выше правой площадки (она на высоте 10)", float(top["h"]) >= 11.0, "%.1f клеток" % float(top["h"]))


## Высота ступней героя над землёй двора, клеток.
func _height() -> float:
	return float(_gy * World.TILE) / float(World.TILE) - player.foot_point().y / float(World.TILE)


func _make() -> void:
	if World.tilemap:
		World.tilemap.clear()
	World.biome = WorldPack.biome() if WorldPack.active() else Biomes.MEADOW
	World.generate(_seed0)
	Game.reset_run()
	Threat.reset()
	Game.tasks_total = World.terminals.size()
	player.global_position = World.spawn_point
	player.vel = Vector2.ZERO
