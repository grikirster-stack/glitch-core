extends "res://tools/mp/scenarios/mp_coop_base.gd"
## mp_lossy_join (ADR-002, § 4.10; #1516): вход в чужой мир на плохой связи и герой внутри блоков.
##
## Раньше снимок шёл одной надёжной посылкой: на связи с потерями он не доходил минутами, а игрок в
## это время стоял в мире-заготовке по сиду. Место, здоровье и рюкзак были уже от хоста, поэтому кот
## оказывался «впечатанным» в породу и не мог ходить.
##  * Аня возвращается: её герой в парковке, а место, где он стоял, — глубоко в породе;
##  * первые DEAF_SEC до клиента не доходит ни одна часть снимка, потом теряется доля LOSS;
##  * пока снимка нет, у клиента экран входа: ввод у мира забран, герой стоит на месте;
##  * личное сообщение, ушедшее после сборки снимка, обогнало его — и всё равно применяется после;
##  * снимок собрался — экран закрыт, герой в мире хоста, не в блоках и там же, где у хоста;
##  * стену поставили прямо на героя — через Player.BURIED_WAIT он стоит рядом, у хоста и у клиента.

const DEAF_SEC: float = 2.5
const LOSS: float = 0.5
## Глубина под поверхностью, где «стоял» герой Ани, клеток.
const DEEP: int = 24
## Личная строка клиенту: уходит, пока снимок ещё в пути.
const NOTE: String = "Письмо обогнало снимок"
const KEYS: Array = ["lossy_spot", "lossy_after"]


func _init() -> void:
	auto_launch = false
	early_client = true


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	player.invuln = 1.0e9
	await wait(0.3)
	var rock: Vector2i = _rock_cell()
	ok("хост: в породе есть место, где кругом блоки", rock.x >= 0, str(rock))
	if rock.x < 0:
		finish()
		return
	var entry: Dictionary = Save.hero_entry(player)
	entry["nick"] = "Аня"
	(entry["state"] as Dictionary)["pos"] = World.cell_to_world(rock)
	Net.parked[client_uid(0)] = entry

	launch([0])
	ok("клиент подключился", await wait_players(2, 45.0))
	ok("хост: снимок собран и уходит", await wait_until(func() -> bool:
		return Game.net_world.snapshots_sent > 0, 20.0))
	Net.send_on(2, NetCodec.Msg.EVENT, NetCodec.encode_notify(player.global_position, NOTE, Color.WHITE, 0),
			peer_of_uid(client_uid(0)))
	await barrier("joined", 1, 60.0)
	var p: Player = hero_of(0)
	ok("хост: герой Ани есть", p != null)
	if p == null:
		finish()
		return
	ok("хост: герой вернулся в породу — его поставили на свободное место", p.unburied >= 1 and not p.buried()
			and World.world_to_cell(p.global_position) != rock, "вынут %d раз, клетка %s" % [p.unburied,
			World.world_to_cell(p.global_position)])
	ok("хост: снимок собран один раз — потерянное дослано частями", Game.net_world.snapshots_sent == 1,
			"%d" % Game.net_world.snapshots_sent)
	await wait(0.6)   # герой опустился на пол, если под ним был воздух
	share_put("lossy_spot", p.global_position)
	await barrier("spot", 1, 30.0)

	# --- Стена прямо на герое.
	var stand: Vector2 = surface_stand(clampi(World.beacon_cell.x + 30, 20, World.W - 20))
	ok("хост: Аня на поверхности", await teleport_proxy(p, stand))
	var was: int = p.unburied
	var c: Vector2i = World.world_to_cell(p.global_position)
	for dx in range(-2, 3):
		for dy in range(-2, 2):
			var at: Vector2i = c + Vector2i(dx, dy)
			if World.in_bounds(at.x, at.y) and not World.machines.has(at):
				World.set_tile(at.x, at.y, IDs.T.STEEL)
	ok("хост: Аня внутри стены", p.buried())
	ok("хост: через %.1f с её поставили рядом" % Player.BURIED_WAIT, await wait_until(func() -> bool:
		return p.unburied > was and not p.buried(), Player.BURIED_WAIT + 3.0))
	await wait(0.8)
	share_put("lossy_after", p.global_position)
	await barrier("after", 1, 30.0)
	await barrier("done", 1, 30.0)
	share_clear(KEYS)
	finish()


## Клетка глубоко под поверхностью, вокруг которой одна порода: герою там не встать.
func _rock_cell() -> Vector2i:
	for dx in range(16, 160):
		for side in [1, -1]:
			var x: int = World.beacon_cell.x + int(side) * dx
			if x < 8 or x > World.W - 8:
				continue
			var c: Vector2i = Vector2i(x, int(World.surface[x]) + DEEP)
			var solid: bool = true
			for ox in range(-1, 2):
				for oy in range(-1, 2):
					if not World.is_solid_cell(c + Vector2i(ox, oy)):
						solid = false
			if solid:
				return c
	return Vector2i(-1, -1)


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(_i: int) -> void:
	Game.net_world.test_loss = 1.0
	player.invuln = 1.0e9
	await get_tree().process_frame   # сценарий стартует раньше, чем сцена досчитала первый кадр
	await get_tree().process_frame
	ok("клиент начал до снимка: мир хоста ещё в пути", Game.net_world.entering())
	var screen: LoadingScreen = _loading()
	ok("экран входа открыт с первого кадра, ввод у мира забран", screen != null and screen.visible and UI.blocking())
	var from: Vector2 = player.global_position
	hold(KEY_D)
	await wait(DEAF_SEC)
	release(KEY_D)
	ok("пока мира нет, герой стоит", Game.net_world.entering() and player.global_position.distance_to(from) < 1.0,
			"сдвинулся на %.1f px" % player.global_position.distance_to(from))
	ok("личное сообщение новее снимка ждёт его", not note_has(NOTE))
	Game.net_world.test_loss = LOSS
	var t0: float = now()
	ok("половина частей теряется — снимок всё равно собран", await wait_until(func() -> bool:
		return Net.is_client() and Game.net_world.is_joined, 30.0))
	print("  ЗАМЕР снимок при потере %d%% частей собран за %.1f с" % [int(LOSS * 100.0), now() - t0])
	Game.net_world.test_loss = 0.0
	if not Net.is_client():
		finish()
		return
	await wait(0.3)
	ok("после снимка личное сообщение на месте", note_has(NOTE))
	ok("экран входа закрыт, игра принимает ввод", not screen.visible and screen.shown == 1 and not UI.blocking())
	await barrier("joined")
	await barrier("spot")
	await _same_place("вошёл", "lossy_spot")
	await barrier("after")
	await _same_place("вышел из стены", "lossy_after")
	await barrier("done")
	finish()


## Свой герой там же, где у хоста, и не в блоках.
func _same_place(what: String, key: String) -> void:
	var at = share_get(key)
	var near: bool = at is Vector2 and await wait_until(func() -> bool:
		return player.global_position.distance_to(at) < 12.0, 4.0)
	ok("%s: герой там же, где у хоста" % what, near, "клиент %s, хост %s" % [player.global_position, at])
	ok("%s: герой не внутри блоков" % what, not player.buried())


func _loading() -> LoadingScreen:
	var layer: Node = scene.get_node_or_null("Loading")
	return layer.get_child(0) as LoadingScreen if layer != null and layer.get_child_count() > 0 else null
