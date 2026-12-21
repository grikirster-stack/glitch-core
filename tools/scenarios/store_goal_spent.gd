extends ScenarioBase
## Карточка «Сейчас» и склад (протокол прогона ребёнка 21.12.2026): карточка дошла до «Сделай доску
## склада», он сделал из брёвен доски — и цель молча откатилась на «Собери брёвна для склада» 0/6.
##  * новый мир: карточка ведёт к доске склада; брёвен хватает — карточка о следующем шаге;
##  * доски из брёвен, когда брёвен на доску склада хватало: строка «Для «Доска склада» теперь не
##    хватает: Бревно — 5 из 6.», карточка снова зовёт собирать брёвна;
##  * ещё доски, когда брёвен и так не хватало, — строки нет (не на каждый крафт);
##  * крафт без брёвен — строки нет.

var _logs0: int = 0
var _planks0: int = 0


func run() -> void:
	player.invuln = 1.0e9
	await wait(0.3)
	var v: Voyage = Game.voyage
	var hud: HUD = UI.hud
	if v == null or hud == null:
		ok("котолёт и HUD есть", false)
		finish()
		return
	_logs0 = player.inv.count_of(IDs.I.LOG)
	_planks0 = player.inv.count_of(IDs.I.PLANKS)
	hud._compute_tracker()
	ok("новый мир: карточка ведёт к доске склада", v.store_step == IDs.I.STORAGE, "%s · шаг %d" % [hud.card_text, v.store_step])
	var need: int = int(DB.find_recipe_for(IDs.I.STORAGE)["in"][IDs.I.LOG])
	var logs: int = player.inv.count_of(IDs.I.LOG)
	if logs < need:
		player.inv.add(IDs.I.LOG, need - logs)
	hud._compute_tracker()
	ok("брёвен на доску склада хватает — карточка о следующем шаге", hud.card_text != "Собери брёвна для склада"
			and v.store_step == IDs.I.STORAGE, hud.card_text)
	var planks: Dictionary = DB.find_recipe_for(IDs.I.PLANKS)
	var left: int = player.inv.count_of(IDs.I.LOG) - int(planks["in"][IDs.I.LOG])
	UI.hud.clear_notes()
	InvOps.do_craft(player, planks, null)
	var line: String = "Для «%s» теперь не хватает: %s — %d из %d." % [DB.item_name(IDs.I.STORAGE), DB.item_name(IDs.I.LOG),
			left, need]
	hud._compute_tracker()
	ok("доски из брёвен склада — строка, чего теперь не хватает, карточка снова про брёвна", note_has(line)
			and hud.card_text == "Собери брёвна для склада", "%s | %s" % [" | ".join(PackedStringArray(note_texts())), hud.card_text])
	UI.hud.clear_notes()
	InvOps.do_craft(player, planks, null)
	hud._compute_tracker()
	ok("ещё доски, когда брёвен и так не хватало, — строки нет", not note_has("теперь не хватает"),
			" | ".join(PackedStringArray(note_texts())))
	# Крафт без брёвен — строки нет.
	player.inv.add(IDs.I.LOG, need)
	hud._compute_tracker()
	var other: Dictionary = {}
	for r in DB.recipes:
		if String(r["station"]) != "hand" or (r["in"] as Dictionary).has(IDs.I.LOG) or (r["in"] as Dictionary).is_empty() \
				or int(r["out"]) == IDs.I.STORAGE or bool(r.get("free", false)):
			continue
		var enough: bool = true
		for id in r["in"]:
			if player.inv.count_of(int(id)) < int(r["in"][id]):
				enough = false
		if enough:
			other = r
			break
	UI.hud.clear_notes()
	if not other.is_empty():
		InvOps.do_craft(player, other, null)
	ok("крафт без брёвен — строки нет", not other.is_empty() and not note_has("теперь не хватает"),
			"%s | %s" % [DB.item_name(int(other.get("out", 0))), " | ".join(PackedStringArray(note_texts()))])
	_cleanup()
	finish()


func _cleanup() -> void:
	var logs: int = player.inv.count_of(IDs.I.LOG)
	if logs > _logs0:
		player.inv.remove_id(IDs.I.LOG, logs - _logs0)
	elif logs < _logs0:
		player.inv.add(IDs.I.LOG, _logs0 - logs)
	var planks: int = player.inv.count_of(IDs.I.PLANKS)
	if planks > _planks0:
		player.inv.remove_id(IDs.I.PLANKS, planks - _planks0)
	UI.hud.clear_notes()
	player.invuln = 0.0
