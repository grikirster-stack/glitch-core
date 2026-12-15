extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_daily_task: задание дня по сети (#1048, docs/adr/0023-daily-world.md, § 8).
##
## Задание общее: одно на всех, счёт ведёт хост. Хост называет свой мир миром дня — как кнопка
## «Мир дня» в форме «Создать игру» (Net.session["daily"]). Проверки:
##  * клиент узнаёт задание из пакета GLOBAL: ему сказано, какое оно, строка о нём — в журнале;
##  * команда InvOp.DAILY, пока герой клиента не на трубе, — хост отказывает, счёт не растёт;
##  * «заберись на трубу своего дома»: герой клиента сам встаёт на трубу дома героя — уступы
##    у клиента, он говорит хосту командой; хост сверяет место и засчитывает; «выполнено»
##    приходит клиенту в пакете GLOBAL — ему сказано, как и хосту;
##  * «спустись на пятьдесят клеток»: глубину хост считает по всем героям — герой клиента в
##    пещере глубже пятидесяти клеток, герой хоста на земле: засчитано, у клиента счёт полный.

const WAIT: float = 8.0
const BARS: Array[String] = ["task", "refused", "hold", "above", "roof", "deep_task", "deep_seen", "deep", "done"]
## На сколько клеток под землёй хост выкапывает пещеру для героя клиента.
const DEEP_ROWS: int = 56


func _skip(bars: Array) -> void:
	for b in bars:
		await barrier(String(b))


func _notes() -> String:
	var out: PackedStringArray = PackedStringArray()
	for n in UI.hud.notes:
		out.append(String(n.get("text", "")))
	return " | ".join(out)


## Строка задания так, как её пишет игра (на языке игрока): «Задание дня: …» и «… выполнено: …!».
func _task_text(key: String) -> String:
	return DailyWorld.task_text(DailyWorld.task_by_key(key))


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	ok("хост + клиент вошли", await wait_players(1 + clients, 45.0))
	ok("прокси клиента с вводом", await wait_proxies(clients, 10.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	var home: VillageHouse = World.house_of(-1)
	if p0 == null or home == null or home.chimney_top() == INF:
		ok("прокси клиента и дом героя с трубой есть", false)
		await _skip(BARS)
		finish()
		return
	p0.invuln = 1.0e9
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	# Мир дня с заданием «заберись на трубу своего дома» — как после кнопки «Мир дня».
	Net.session["daily"] = World.world_seed
	Game.daily_key = "roof"
	Game.daily_have = 0
	Game.daily_done = false
	ok("хост: мир — мир дня, задание — труба своего дома", DailyTask.number() == World.world_seed
			and String(DailyTask.task().get("key", "")) == "roof")
	await barrier("task")

	# --- 1. Команда не с трубы.
	await barrier("refused", -1, 20.0)
	ok("хост: герой клиента не на трубе — команда задания не засчитана", not Game.daily_done and Game.daily_have == 0,
			"счёт %d" % Game.daily_have)

	# --- 2. Клиент держит «вверх»; хост ставит его героя над трубой — он встаёт на неё сам.
	await barrier("hold", -1, 20.0)
	var cx: float = home.floor_left.x + float(home.chimney["x"]) + float(home.chimney["w"]) * 0.5
	var top: float = home.chimney_top()
	ok("хост: герой клиента над трубой дома героя", await teleport_proxy(p0, Vector2(cx, top - Player.SIZE.y * 0.5 - 6.0), 4.0))
	await barrier("above")
	ok("хост: герой клиента встал на трубу — задание выполнено, засчитал хост", await wait_until(func() -> bool:
		return Game.daily_done, WAIT), "счёт %d" % Game.daily_have)
	await barrier("roof", -1, 30.0)

	# --- 3. Глубина: самый глубокий из героев. Пещера — в стороне от героя хоста.
	Game.daily_key = "deep"
	Game.daily_have = 0
	Game.daily_done = false
	var x: int = clampi(World.world_to_cell(player.global_position).x + 14, 4, World.W - 5)
	var floor_y: int = int(World.surface[x]) + DEEP_ROWS
	for cx2 in range(x - 1, x + 2):
		for cy in range(floor_y - 3, floor_y):
			World.set_tile(cx2, cy, IDs.T.AIR)
		World.set_tile(cx2, floor_y, IDs.T.STONE)
	await wait(0.6)   # клетки пещеры — клиенту, раньше поправки позиции
	await barrier("deep_task", -1, 20.0)
	# Пакет GLOBAL идёт раз в секунду: пока клиент не увидел новое задание невыполненным, героя
	# в пещеру не ставим — иначе «выполнено» пришло бы к нему вместе с самим заданием.
	await barrier("deep_seen", -1, 20.0)
	var spot: Vector2 = Vector2(float(x * World.TILE) + 8.0, float(floor_y * World.TILE) - Player.SIZE.y * 0.5 - 0.5)
	ok("хост: герой клиента в пещере на %d клеток под землёй, герой хоста на земле" % (DEEP_ROWS - 1),
			await teleport_proxy(p0, spot, 4.0) and DailyTask._depth_of(player) == 0)
	ok("хост: глубину считает хост по всем героям — задание выполнено", await wait_until(func() -> bool:
		return Game.daily_done, WAIT), "счёт %d, глубина %d" % [Game.daily_have, DailyTask.depth_now()])
	await barrier("deep", -1, 30.0)
	await barrier("done", -1, 30.0)
	Net.session.erase("daily")
	Game.daily_key = ""
	Game.daily_have = 0
	Game.daily_done = false
	finish()


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(i: int) -> void:
	# Ленту — до барьера: хост называет задание сразу за ним, и пакет может прийти раньше, чем
	# клиент выйдет из барьера.
	UI.hud.clear_notes()
	await barrier("in")
	await barrier("task")
	var home: VillageHouse = World.house_of(-1)
	ok("c%d: задание пришло в пакете GLOBAL — труба своего дома" % i, await wait_until(func() -> bool:
		return String(DailyTask.task().get("key", "")) == "roof", WAIT))
	var line: String = Tr.f("Задание дня: {task}.", {"task": _task_text("roof")})
	ok("c%d: клиенту сказано, какое задание; в журнале строка о нём" % i, note_has(line) and DailyTask.line() == line
			and not DailyTask.done(), "«%s» | %s" % [DailyTask.line(), _notes()])

	# --- 1. Команда не с трубы: хост отказывает.
	var answer: Array = [null]
	InvOps.send(NetCodec.InvOp.DAILY, {"task": DailyTask.index_of("roof")}, func(said: bool, _text: String) -> void:
		answer[0] = said)
	await wait_until(func() -> bool: return answer[0] != null, WAIT)
	ok("c%d: команда задания не с трубы — хост отказал" % i, answer[0] == false, str(answer[0]))
	await barrier("refused")

	# --- 2. «Вверх» держим заранее: уступ ловит героя, где бы его ни поставил хост.
	if home == null or home.chimney_top() == INF:
		ok("c%d: дом героя с трубой есть и у клиента" % i, false)
		await _skip(BARS.slice(2))
		finish()
		return
	var notes0: int = DailyTask.net_notes
	hold(KEY_W)
	await barrier("hold")
	await barrier("above")
	var told: bool = await wait_until(func() -> bool: return DailyTask.net_notes > notes0, WAIT)
	release(KEY_W)
	ok("c%d: герой клиента сам встал на трубу дома героя — клиент сказал хосту" % i, told and player.ledge_lands > 0,
			"сказано %d, встал на уступ %d раз" % [DailyTask.net_notes - notes0, player.ledge_lands])
	var done_line: String = Tr.f("Задание дня выполнено: {task}! Расскажи друзьям — у них сегодня такой же мир.",
			{"task": _task_text("roof")})
	ok("c%d: «выполнено» пришло от хоста — клиенту сказано" % i, await wait_until(func() -> bool:
		return DailyTask.done() and note_has(done_line), WAIT), _notes())
	await barrier("roof")

	# --- 3. Глубина считается у хоста.
	await barrier("deep_task")
	ok("c%d: новое задание — глубина, счёт с нуля" % i, await wait_until(func() -> bool:
		return String(DailyTask.task().get("key", "")) == "deep" and not DailyTask.done(), WAIT))
	await barrier("deep_seen")
	ok("c%d: глубину засчитал хост — у клиента выполнено, счёт полный" % i, await wait_until(func() -> bool:
		return DailyTask.done() and DailyTask.have(DailyTask.task()) == 50, WAIT + 4.0),
			"счёт %d" % DailyTask.have(DailyTask.task()))
	await barrier("deep")
	await barrier("done")
	finish()
