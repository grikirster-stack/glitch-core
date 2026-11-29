extends ScenarioBase
## Мурград — деревня котиков (docs/cats.md). Только шов ввода, как у человека.
##  * в мире есть деревня: три домика из стеблей под медными крышами, шесть жителей;
##  * у жителя подсказка «[E] — поговорить», над головой метка задания «!»;
##  * E без нужного — житель говорит, что принести (облачко и уведомление);
##  * принёс часть — задание копится; принёс всё — награда в рюкзак и новое задание;
##  * хватает, чтобы сдать, — метка «?»;
##  * третье задание разведчика Уголька — элитры;
##  * состояние деревни переживает сохранение и загрузку.

const SMITH: int = 1      ## Рыжик-кузнец: первое задание — медная руда
const SCOUT: int = 2      ## Уголёк-разведчик: на третьем задании — элитры


func run() -> void:
	player.invuln = 1.0e9
	await wait(0.3)
	var vc: Vector2i = World.village_cell
	ok("в мире есть Мурград", vc.x >= 0, str(vc))
	if vc.x < 0:
		finish()
		return
	var walls: int = 0
	for off in World.VILLAGE_HOUSES:
		if World.get_tile(vc.x + off - 3, vc.y - 2) == IDs.T.LOG \
				and World.get_tile(vc.x + off, vc.y - 6) == IDs.T.COPPER_BLOCK:
			walls += 1
	ok("три домика из стеблей под медными крышами", walls == 3, "%d" % walls)
	ok("шесть жителей в деревне", World.village_npcs.size() == Village.count()
			and get_tree().get_nodes_in_group("village_cat").size() == Village.count(),
			"%d" % World.village_npcs.size())
	Game.village = Village.fresh_state()

	# --- Рыжик: задание, часть, всё, награда.
	var smith: VillageCat = World.village_npcs[SMITH]
	await _stand_by(smith)
	await wait(0.4)
	ok("подсказка — поговорить с Рыжиком", UI.hud.hint_text == HUD.HINT_TALK % Village.npc_name(SMITH),
			"«%s»" % UI.hud.hint_text)
	ok("над жителем метка задания «!»", smith.marker == "!", smith.marker)
	await _press_e()
	var q0: Dictionary = Village.quest(SMITH, 0)
	ok("житель сказал, что принести (облачко и уведомление)", smith.say_t > 0.0
			and smith.say_text.contains(DB.item_name(int(q0["item"]))) and _note_has("Принеси"),
			smith.say_text)
	player.inv.add(int(q0["item"]), 3)
	await _press_e()
	ok("принёс часть — задание копится", int(Game.village[SMITH][0]) == 0 and int(Game.village[SMITH][1]) == 3
			and player.inv.count_of(int(q0["item"])) == 0, str(Game.village[SMITH]))
	player.inv.add(int(q0["item"]), int(q0["need"]))
	await wait(0.4)
	ok("хватает, чтобы сдать, — метка «?»", smith.marker == "?", smith.marker)
	var r0: Dictionary = Village.reward(SMITH, 0)
	var had: int = player.inv.count_of(int(r0["item"]))
	Game.fish_in_scenario = true
	var fish0: int = Profile.read_fish()
	await _press_e()
	ok("за задание — рыбки в кошелёк профиля", Profile.read_fish() == fish0 + Game.FISH_QUEST,
			"%d → %d" % [fish0, Profile.read_fish()])
	Game.fish_in_scenario = false
	ok("принёс всё — награда в рюкзаке", player.inv.count_of(int(r0["item"])) == had + int(r0["count"]),
			"%s %d → %d" % [DB.item_name(int(r0["item"])), had, player.inv.count_of(int(r0["item"]))])
	ok("лишнее осталось у героя, задание следующее", int(Game.village[SMITH][0]) == 1
			and int(Game.village[SMITH][1]) == 0 and player.inv.count_of(int(q0["item"])) == 3,
			"%s, руды %d" % [str(Game.village[SMITH]), player.inv.count_of(int(q0["item"]))])
	ok("житель благодарит и даёт новое задание",
			smith.say_text.contains("Новое задание") and smith.say_text.contains(
					DB.item_name(int(Village.quest(SMITH, 1)["item"]))), smith.say_text)

	# --- Уголёк: на третьем задании — элитры.
	var scout: VillageCat = World.village_npcs[SCOUT]
	Game.village[SCOUT] = [2, 0]
	var q2: Dictionary = Village.quest(SCOUT, 2)
	player.inv.add(int(q2["item"]), int(q2["need"]))
	var wings: int = player.inv.count_of(IDs.I.ELYTRA)
	await _stand_by(scout)
	await wait(0.3)
	await _press_e()
	ok("третье задание Уголька — элитры", player.inv.count_of(IDs.I.ELYTRA) == wings + 1,
			"%d → %d" % [wings, player.inv.count_of(IDs.I.ELYTRA)])

	# --- Сохранение и загрузка.
	var saved: Dictionary = Game.save_state()
	var keep: Array = Game.village.duplicate(true)
	Game.village = Village.fresh_state()
	Game.load_state(saved)
	ok("задания деревни переживают сохранение", Game.village == keep, str(Game.village))
	ok("битое состояние — деревня с нуля", Village.clean_state("мур") == Village.fresh_state()
			and Village.clean_state([[3, 2]]).size() == Village.count())
	clear_input()
	finish()


## Встать рядом с жителем, лицом к нему.
func _stand_by(cat: VillageCat) -> void:
	var c: Vector2i = World.world_to_cell(cat.global_position)
	var side: int = 1 if World.get_tile(c.x + 1, c.y) == IDs.T.AIR else -1
	stand_at_cell(Vector2i(c.x + side, c.y))
	player.vel = Vector2.ZERO
	cat.home = cat.global_position
	await wait(0.3)


func _press_e() -> void:
	hold(KEY_E)
	await wait(0.12)
	release(KEY_E)
	await wait(0.2)


func _note_has(part: String) -> bool:
	for n in UI.hud.notes:
		if String(n.get("text", "")).contains(part):
			return true
	return false
