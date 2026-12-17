extends ScenarioBase
## Призрак схемы для всей команды (docs/logic.md, «Что дальше», п. 2) — без сети: список
## призраков команды (GhostPlan.set_team) приходит так, как его шлёт хост (Msg.GHOSTS).
##  * копия чужого призрака встаёт по записи списка: подписана ником, клетки — как у схемы;
##    рука героя видит её клетки и без своего призрака (GhostPlan.any);
##  * свой пир, пир 0, повтор пира, запись без угла и битая схема копий не дают; название
##    копии проходит фильтр чата (телефона в нём нет);
##  * тот же список ещё раз — копия та же (погашенные клетки не вспыхивают заново); другая
##    схема того же игрока — копия новая; ушёл из списка — копии нет;
##  * ПКМ по клетке копии ставит нужный блок, и его настраивает этот процесс (одиночная —
##    хост сам себе): огонёк повёрнут и окрашен, как на схеме товарища;
##  * собрана — «Схема «…» котика Аня собрана!», счёт team_completed; свой счёт «Схема
##    собрана» и совет про уголь — у хозяйки схемы, не здесь; копия гаснет и уходит;
##  * копия уже собранной схемы не встаёт и молчит;
##  * свой призрак поверх чужого: клетка — своя (ghost_at), копия товарища жива и снова
##    отвечает, когда свой убран;
##  * пустой список убирает копии; конец сессии (team_reset) — тоже, свой призрак остаётся.

const ANYA: int = 2
const BORIS: int = 3

var _o: Vector2i = Vector2i.ZERO


func run() -> void:
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	GhostPlan.stop()
	GhostPlan.team_reset()
	_o = Vector2i(World.W / 2 - 70, 14)
	_arena()
	await wait(0.2)
	await _copies()
	await _build_copy()
	await _built_copy()
	await _own_over_team()
	await _remove()
	GhostPlan.stop()
	GhostPlan.team_reset()
	clear_input()
	finish()


## Площадка в небе: пол в ряду _o.y + 1, над ним пусто до самого верха.
func _arena() -> void:
	for y in range(0, _o.y + 4):
		for x in range(_o.x - 10, _o.x + 70):
			if World.machines.has(Vector2i(x, y)):
				remove_machine(Vector2i(x, y))
			World.set_tile(x, y, IDs.T.STONE if y == _o.y + 1 else IDs.T.AIR)


## Схема товарища: огонёк носиком влево и зелёный (не как ставит рука), кнопка, дверь.
func _scheme(title: String) -> Dictionary:
	return {"title": title, "cells": [[0, 1, IDs.I.EMBER, "", 2, Beams.G], [2, 1, IDs.I.BUTTON, "", -1, -1],
			[5, 1, IDs.I.LIGHT_DOOR, "", -1, -1], [5, 0, IDs.I.LIGHT_DOOR, "", -1, -1]]}


## Запись списка хоста: {peer, nick, title, anchor, cells}.
func _row(peer: int, nick: String, s: Dictionary, anchor: Vector2i) -> Dictionary:
	return {"peer": peer, "nick": nick, "title": s["title"], "anchor": [anchor.x, anchor.y], "cells": s["cells"]}


func _copies() -> void:
	var a: Vector2i = _o + Vector2i(2, 0)
	ok("своего призрака нет — руке нечего спрашивать", not GhostPlan.any())
	GhostPlan.set_team([_row(ANYA, "Аня", _scheme("Дверь Ани"), a)])
	var g = GhostPlan.team.get(ANYA)
	ok("копия призрака Ани встала по списку: ник, название, 4 клетки", g != null and is_instance_valid(g)
			and g.owner_peer == ANYA and g.owner_nick == "Аня" and g.title == "Дверь Ани" and g.pending() == 4,
			str(g))
	if g == null:
		return
	ok("своего призрака нет, а рука видит клетки копии", GhostPlan.active == null and GhostPlan.any())
	var e: Dictionary = GhostPlan.cell_entry(a)
	ok("клетка копии: нужен огонёк, подпись хозяйки", int(e.get("item", 0)) == IDs.I.EMBER
			and String(e.get("by", "")) == "Аня" and not bool(e.get("done", true)), str(e))
	ok("клетка мимо копии — ничья", GhostPlan.cell_entry(a + Vector2i(1, 0)).is_empty()
			and GhostPlan.ghost_at(a + Vector2i(1, 0)) == null)

	# Свой пир, пир 0, повтор пира, запись без угла, битая схема — мимо.
	GhostPlan.set_team([
		_row(ANYA, "Аня", _scheme("Дверь Ани"), a),
		_row(Net.my_id(), "Я", _scheme("Моя"), a + Vector2i(0, -6)),
		_row(0, "Никто", _scheme("Ничья"), a + Vector2i(10, -6)),
		_row(ANYA, "Аня-2", _scheme("Второй"), a + Vector2i(20, -6)),
		{"peer": BORIS, "nick": "Борис", "title": "Без угла", "cells": _scheme("x")["cells"]},
		{"peer": 4, "nick": "Вика", "title": "Битая", "anchor": [a.x + 30, a.y], "cells": [[99, 99, 999999, "", 0, 0]]},
	])
	ok("свой пир, пир 0, повтор, запись без угла и битая схема копий не дают; копия Ани — тот же узел",
			GhostPlan.team.size() == 1 and GhostPlan.team.get(ANYA) == g, str(GhostPlan.team.keys()))

	# Название — свой текст игрока: фильтр чата.
	var b_at: Vector2i = a + Vector2i(14, 0)
	GhostPlan.set_team([_row(ANYA, "Аня", _scheme("Дверь Ани"), a), _row(BORIS, "Борис", _scheme("звони 89161234567"), b_at)])
	var b = GhostPlan.team.get(BORIS)
	ok("название копии проходит фильтр чата: телефона в нём нет", b != null and is_instance_valid(b)
			and not String(b.title).contains("8916"), String(b.title) if b != null else "копии нет")
	ok("тот же список ещё раз — копия Ани та же", GhostPlan.team.get(ANYA) == g)

	# Аня сменила схему, Борис убрал свою.
	GhostPlan.set_team([_row(ANYA, "Аня", _scheme("Дверь Ани 2"), a)])
	var g2 = GhostPlan.team.get(ANYA)
	ok("другая схема того же игрока — копия новая", g2 != null and g2 != g and g2.title == "Дверь Ани 2"
			and g2.pending() == 4)
	await wait(0.05)
	ok("старая копия и копия Бориса убраны", (not is_instance_valid(g)) and (b == null or not is_instance_valid(b))
			and GhostPlan.team.size() == 1 and GhostPlan.cell_entry(b_at).is_empty())


func _build_copy() -> void:
	var a: Vector2i = _o + Vector2i(2, 0)
	var g = GhostPlan.team.get(ANYA)
	if g == null:
		ok("копия Ани на месте", false)
		return
	stand_at_cell(a + Vector2i(3, 0))
	_bag([[IDs.I.STONE, 6], [IDs.I.EMBER, 1], [IDs.I.BUTTON, 1], [IDs.I.LIGHT_DOOR, 2]])
	player.inv.selected = 0
	await wait(0.4)
	var done0: int = GhostPlan.completed
	var team0: int = GhostPlan.team_completed

	# В лапе камень — в клетку копии встаёт огонёк, и настроен он по схеме Ани.
	await _rmb(a)
	var em: Ember = World.machines.get(a) as Ember
	ok("ПКМ по клетке копии с камнем в лапе ставит огонёк, камень цел", em != null
			and player.inv.count_of(IDs.I.STONE) == 6, "клетка %s, камня %d" % [str(World.machines.get(a)),
			player.inv.count_of(IDs.I.STONE)])
	if em == null:
		return
	ok("огонёк в копии настроен как на схеме Ани: носик влево, зелёный", await wait_until(func() -> bool:
		return em.dir == 2 and em.color == Beams.G and g.pending() == 3, 1.0), "dir %d, цвет %d" % [em.dir, em.color])
	UI.hud.notes = []
	await _rmb(a)
	ok("второй ПКМ по готовому огоньку копии его не крутит", em.dir == 2 and note_has("уже стоит как на схеме"),
			"dir %d, «%s»" % [em.dir, _last_note()])

	player.inv.selected = 0
	await _rmb(a + Vector2i(2, 0))
	player.inv.selected = 0
	await _rmb(a + Vector2i(5, 0))
	ok("кнопка и нижняя дверь встали в копию", _kind(a + Vector2i(2, 0)) == "Button"
			and World.get_tile_v(a + Vector2i(5, 0)) == IDs.T.LIGHT_DOOR and g.pending() == 1,
			"%s, плитка %d, осталось %d" % [_kind(a + Vector2i(2, 0)), World.get_tile_v(a + Vector2i(5, 0)), g.pending()])
	player.inv.selected = 0
	UI.hud.notes = []
	await _rmb(a + Vector2i(5, -1))
	ok("последний блок — «Схема «Дверь Ани 2» котика Аня собрана!»", await wait_until(func() -> bool:
		return GhostPlan.team_completed == team0 + 1, 1.5) and note_has("котика Аня собрана"), "«%s»" % _last_note())
	ok("свой счёт «Схема собрана» не тронут: салют — у хозяйки", GhostPlan.completed == done0)
	ok("собранная копия гаснет и уходит из копий", await wait_until(func() -> bool:
		return not GhostPlan.team.has(ANYA), 3.0))
	ok("совет про уголь огоньку — хозяйке схемы, не здесь", not note_has("горит от солнца") and not note_has("Огонёк не горит"),
			"«%s»" % _last_note())
	ok("призраков больше нет — руке нечего спрашивать", not GhostPlan.any())


func _built_copy() -> void:
	var a: Vector2i = _o + Vector2i(2, 0)
	UI.hud.notes = []
	var team0: int = GhostPlan.team_completed
	GhostPlan.set_team([_row(BORIS, "Борис", _scheme("Дверь Ани 2"), a)])
	await wait(0.4)
	ok("копия уже собранной схемы не встаёт и молчит", not GhostPlan.team.has(BORIS)
			and GhostPlan.team_completed == team0 and not note_has("собрана"), "копии: %s, «%s»" % [
			str(GhostPlan.team.keys()), _last_note()])


func _own_over_team() -> void:
	var c: Vector2i = _o + Vector2i(30, 0)
	GhostPlan.set_team([_row(ANYA, "Аня", _scheme("Дверь Ани 3"), c)])
	var g = GhostPlan.team.get(ANYA)
	var mine: GhostPlan = GhostPlan.start(SchemeBook.PAGES[0], c)
	ok("свой призрак поверх копии: клетка — своя", GhostPlan.ghost_at(c) == mine
			and String(GhostPlan.cell_entry(c).get("by", "?")) == "", str(GhostPlan.cell_entry(c)))
	ok("копия Ани под своим призраком жива", g != null and is_instance_valid(g) and GhostPlan.team.get(ANYA) == g)
	GhostPlan.stop()
	ok("свой убран — клетка снова отвечает за Аню", GhostPlan.ghost_at(c) == g
			and String(GhostPlan.cell_entry(c).get("by", "")) == "Аня", str(GhostPlan.cell_entry(c)))


func _remove() -> void:
	var c: Vector2i = _o + Vector2i(30, 0)
	GhostPlan.set_team([_row(ANYA, "Аня", _scheme("Дверь Ани 3"), c),
			_row(BORIS, "Борис", _scheme("Дверь Бориса"), c + Vector2i(10, 0))])
	ok("две копии стоят", GhostPlan.team.size() == 2)
	GhostPlan.set_team([])
	ok("пустой список убирает все копии", GhostPlan.team.is_empty() and GhostPlan.cell_entry(c).is_empty())
	GhostPlan.set_team([_row(ANYA, "Аня", _scheme("Дверь Ани 3"), c)])
	var mine: GhostPlan = GhostPlan.start(SchemeBook.PAGES[1], c + Vector2i(20, 0))
	GhostPlan.team_reset()
	ok("конец сессии убирает копии, свой призрак остаётся", GhostPlan.team.is_empty()
			and GhostPlan.active == mine and is_instance_valid(mine))


func _bag(items: Array) -> void:
	for i in player.inv.slots.size():
		player.inv.slots[i] = ItemStack.new()
	for i in items.size():
		if int(items[i][0]) != IDs.I.NONE:
			player.inv.slots[i] = ItemStack.new(int(items[i][0]), int(items[i][1]))
	player.inv.changed.emit()


func _kind(c: Vector2i) -> String:
	var m = World.machines.get(c)
	return String(m.kind) if m != null and is_instance_valid(m) else ""


func _last_note() -> String:
	if UI.hud.notes.is_empty():
		return ""
	return String(UI.hud.notes.back().get("text", ""))


func _rmb(cell: Vector2i) -> void:
	aim(World.cell_to_world(cell))
	await wait(0.1)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.25)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.2)
