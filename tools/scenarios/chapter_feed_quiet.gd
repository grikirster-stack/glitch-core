extends "res://tools/scenarios/campaign_common.gd"
## Лента в главе — у главы (#1483): таблички мира (руины, «Мурград →», курорт, пекарня) при
## первом подходе строку в ленту не пишут, итога дня нет; в свободной игре — пишут, как раньше.

const NOTICE: String = "Тестовая табличка: до курорта рукой подать"


func run() -> void:
	player.invuln = 1.0e9
	var m: Mission = start_chapter("postcard")
	ok("глава для проверки", m != null and Game.in_mission())
	if m == null:
		finish()
		return
	UI.hud.clear_notes()
	var sign: Node2D = _sign_near_hero()
	await wait(0.6)
	ok("глава: табличка рядом — названия над ней видно, строки в ленте нет", sign != null
			and float(sign.get("alpha")) > 0.0 and not note_has(NOTICE) and not bool(sign.get("announced")),
			"видно %.2f" % (float(sign.get("alpha")) if sign != null else -1.0))
	Game.shift_in_scenario = true   # итог смены сценариям слышен, только если попросить
	Game.shift_reset()
	Game.stats_mined += 7
	var line: String = Game.shift_summary()
	Game.shift_in_scenario = false
	await wait(0.1)
	ok("глава: итог дня в ленту не идёт", line == "" and not note_has("За день"), line)
	end_chapter()
	await wait(0.3)
	ok("свободная игра после главы: та же табличка при подходе говорит", not Game.in_mission()
			and is_instance_valid(sign) and bool(sign.get("announced")) and note_has(NOTICE),
			"в главе %s, сказала %s" % [Game.in_mission(), bool(sign.get("announced")) if is_instance_valid(sign) else false])
	if is_instance_valid(sign):
		sign.queue_free()
	finish()


## Табличка мира у героя (тот же вид, что «Мурград →» и курорт).
func _sign_near_hero() -> Node2D:
	var sign: Node2D = preload("res://scripts/autoload/world.gd").RuinSign.new()
	sign.set("title", "Курорт →")
	sign.set("notice", NOTICE)
	sign.position = player.global_position + Vector2(24.0, 0.0)
	World.add_world_node(sign)
	return sign
