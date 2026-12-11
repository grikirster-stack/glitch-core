extends ScenarioBase
## Общая часть сценариев кампании (ADR-004): мир сида Campaign.SEED на время сценария
## и глава в сцене.

var mission: Mission = null
var _seed0: int = 0


## Свежий мир кампании и глава id (как main.gd: база, время, первый этап, набор).
func start_chapter(id: String) -> Mission:
	end_chapter()
	if _seed0 == 0:
		_seed0 = int(scene.get("seed_value"))
	scene.set("seed_value", Campaign.SEED)
	# Как main.gd: в мире главы у лагеря стоит площадка главы — двор у Большого дерева там не
	# ставится (ADR-012). Иначе крона закрывала бы небо над котолётом главы.
	World.yard_skip = true
	runner._reset_world()
	for i in player.inv.slots.size():
		player.inv.slots[i] = ItemStack.new()
	player.invuln = 1.0e9
	mission = Campaign.start(scene, id)
	if mission != null:
		mission.give_kit(player)
	return mission


## Убрать главу из сцены (до следующей или в конце сценария).
func end_chapter() -> void:
	if mission != null and is_instance_valid(mission):
		mission.get_parent().remove_child(mission)
		mission.free()
	mission = null
	Game.mission = null
	var es = scene.get("end_screen")
	if es != null:
		es.hide_end()


## Конец сценария: глава прочь, сид сцены назад (следующий сценарий — на своём мире).
func finish() -> void:
	end_chapter()
	release_all()
	if _seed0 != 0:
		scene.set("seed_value", _seed0)
	World.yard_skip = false
	super()
