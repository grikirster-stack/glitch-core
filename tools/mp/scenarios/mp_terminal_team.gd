extends "res://tools/mp/scenarios/mp_coop_base.gd"
## mp_terminal_team (ADR-002 § 4.7; MP-I, #94): терминал — команде.
##
## Хост и Аня у терминала лагеря, оба держат E одновременно: задание и чертёж — один раз
## на команду. Кто прочёл — видит, что в нём было; второму — кто это сделал. Обе строки сразу не видит никто: о
## самом читателе «Аня: терминал «…» прочитан» было лишним. И у Ани прочитанный терминал больше не ждёт: до 27.12.2026 он оставался в списке до
## нового снимка мира, и E, миникарта и карточка «Прочитай терминал» звали её туда снова.
##
## Раньше сценарий звался mp_vent_one и сперва проверял «одна вентиляция — один герой».
## Укрытие в вентиляции снято (#705), половина про терминал осталась.

const WAIT: float = 6.0


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	ok("хост + клиент вошли", await wait_players(2, 45.0))
	ok("прокси клиента с вводом", await wait_proxies(1, 10.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	# Терминал: оба держат E. Питание не нужно (#170).
	var term: Vector2i = _terminal()
	ok("терминал базы есть", term.x >= 0)
	if p0 == null or term.x < 0:
		await barrier("term")
		await barrier("read")
		await barrier("seen")
		finish()
		return
	var tp: Vector2 = World.cell_to_world(term)
	var stand: Vector2 = _stand_near(tp)
	var at_term: bool = await teleport_proxy(p0, stand)
	ok("Аня у терминала", at_term, "%.1f px от места" % p0.global_position.distance_to(stand))
	player.global_position = stand
	player.vel = Vector2.ZERO
	await wait(0.4)
	var done0: int = Game.tasks_done
	var bp0: int = Game.blueprints.size()
	notes.clear()
	share_put("term", term)
	await barrier("term")
	hold(KEY_E)
	await wait_until(func() -> bool: return Game.tasks_done > done0, 8.0)
	await wait(1.0)
	release(KEY_E)
	ok("терминал прочитан один раз на команду: задание +1 и чертёж",
			Game.tasks_done == done0 + 1 and Game.blueprints.size() == bp0 + 1,
			"задания %d → %d, чертежи %s" % [done0, Game.tasks_done, str(Game.blueprints)])
	ok("терминал отработал", not World.terminals.has(term))
	ok("хост: прочёл сам — что в нём было, прочла Аня — что это она", _told_once(), str(notes))
	share_put("host_read", _read_it())
	await barrier("read")
	await barrier("seen")
	share_clear(["term", "host_read"])
	finish()


## Этот игрок прочёл терминал сам: он видит, что в нём было.
func _read_it() -> bool:
	return notes_with("Терминал «") == 1


## О терминале — ровно одна строка: своя или о том, кто его прочёл.
func _told_once() -> bool:
	return notes_with("Терминал «") + notes_with("прочитан") == 1


func _terminal() -> Vector2i:
	for t in World.terminals:
		if int(World.terminal_chapters.get(t, -1)) == 0:
			return t
	return World.terminals[0] if not World.terminals.is_empty() else Vector2i(-1, -1)


func _stand_near(spot: Vector2) -> Vector2:
	for o in [Vector2(0, -24), Vector2(24, 0), Vector2(-24, 0), Vector2(24, -24), Vector2(-24, -24)]:
		var p: Vector2 = spot + o
		if not World.rect_solid(Rect2(p - Player.SIZE * 0.5, Player.SIZE)):
			return p
	return spot + Vector2(0, -24)


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(_i: int) -> void:
	await barrier("in")
	var done0: int = Game.tasks_done
	notes.clear()
	await barrier("term")
	hold(KEY_E)
	await wait_until(func() -> bool: return Game.tasks_done > done0, 9.0)
	release(KEY_E)
	await barrier("read")
	ok("c0: задание засчитано один раз (глобальный пакет)", Game.tasks_done == done0 + 1,
			"%d → %d" % [done0, Game.tasks_done])
	ok("c0: прочла сама — что в нём было, прочёл хозяин — что это он", await wait_until(_told_once, WAIT)
			and _read_it() != bool(share_get("host_read")), str(notes))
	var term = share_get("term")
	ok("c0: прочитанный терминал больше не ждёт и гостя — E к нему не зовёт", term is Vector2i and await wait_until(func() -> bool:
		return not World.terminals.has(term) and player.interact_target().get("kind", "") != Player.ET_TERMINAL, WAIT),
			"%s, E: %s" % [str(term), player.interact_target().get("kind", "")])
	await barrier("seen")
	finish()
