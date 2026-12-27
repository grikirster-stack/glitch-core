extends ScenarioBase
## Письмо края зовёт (LetterGoal, FarmGoal.early; ADR-039, глава 2): карточка «Сейчас» ведёт к терминалу, где ждёт следующий
## кусочек. Без неё третий кусочек не находили: он в старой мастерской под землёй, а сказать об этом было некому.
##  * минута после посадки — и карточка ведёт к терминалу лагеря: конверт вместо значка, счёт «0/3»;
##  * прочитал — сразу следующий; прочитаны оба — мастерская, до которой легче докопаться: мелкая и далёкая, а не ближняя
##    в глубине;
##  * идёт к ней — карточка ведёт дольше минуты; встал — она снова о поручениях, и до завтра не зовёт;
##  * к одному кусочку — не больше пяти дней;
##  * котолёт готов, а письмо не сложено — зовёт и тогда, сложено — молчит; дома писем нет;
##  * уже копает под землёй — ведёт к той мастерской, что рядом.

var _v: Voyage = null


func run() -> void:
	_v = Game.voyage
	player.invuln = 1.0e9
	RollCall.staged = true
	await wait(0.3)
	ok("дома писем нет — и карточка о них молчит", LetterGoal.step(player).is_empty())
	ok("долетели до «Снега»", _v.travel(Biomes.SNOW))
	Game.time_of_day = 0.3
	FarmGoal.reset()
	await wait(0.4)
	await _camp()
	_ruin()
	_days()
	_bound()
	_under()
	_done()


func _done() -> void:
	RollCall.staged = false
	FarmGoal.reset()
	_v.travel(Biomes.MEADOW)
	for b in Biomes.ORDER:
		Save.remove(_v.park_slot(b))
	_v.reset()
	Tech.reset()
	finish()


## Карточка через sec секунд игры.
func _after(sec: float) -> Dictionary:
	FarmGoal.early(player)
	Game.game_time += sec
	return FarmGoal.early(player)


func _cell(step: Dictionary) -> Vector2i:
	return World.world_to_cell(step.get("at", Vector2.ZERO))


func _is_camp(cell: Vector2i) -> bool:
	return int(World.terminal_chapters.get(cell, -1)) < Lore.BASE_TERMINALS


## Клетка над травой в столбце x.
func _grass(x: int) -> Vector2:
	return World.cell_to_world(Vector2i(x, int(World.surface[x]) - 1))


# ---------------------------------------------------------------- У КОТОЛЁТА

func _camp() -> void:
	ok("первую минуту карточка о письме молчит", FarmGoal.early(player).is_empty())
	var step: Dictionary = _after(FarmGoal.EARLY_WAIT + 1.0)
	ok("потом — к терминалу лагеря, счёт с нуля", step.get("text") == "Прочитай терминал" and World.terminals.has(_cell(step))
			and _is_camp(_cell(step)) and step["have"] == 0 and step["need"] == SevenLetters.PARTS, str(step))
	var hud: HUD = UI.hud
	ok("на карточке — конверт, чьё письмо и сколько кусочков", await wait_until(func() -> bool:
		return hud.card_icon == HUD.ICON_LETTER, 3.0) and hud.card_text == "Прочитай терминал" and World.world_to_cell(hud.card_at) == _cell(step)
			and hud._voyage_caption() == "0/3 · Письмо из Снега" and hud.tracker_detail.begins_with("Письмо Первой семёрки"),
			"«%s» · %s · %s" % [hud.card_text, hud._voyage_caption(), hud.tracker_detail])
	var picture: Image = LetterMarks.picture().get_image()
	ok("картинка — конверт с печатью", picture.get_size() == Vector2i(16, 16) and picture.get_pixel(7, 8).is_equal_approx(LetterMarks.C_SEAL)
			and picture.get_pixel(3, 11).is_equal_approx(LetterMarks.C_PAPER) and picture.get_pixel(0, 0).a == 0.0)
	player._read_terminal(_cell(step))
	var next: Dictionary = FarmGoal.early(player)
	ok("прочитал — сразу к соседнему", next.get("have") == 1 and _is_camp(_cell(next)) and _cell(next) != _cell(step), str(next))
	player._read_terminal(_cell(next))


# ---------------------------------------------------------------- ПОСЛЕДНИЙ КУСОЧЕК

func _ruin() -> void:
	var step: Dictionary = FarmGoal.early(player)
	var cell: Vector2i = _cell(step)
	var deep: int = FarmGoal._depth(cell)
	var ruins: Array = World.terminals.map(func(t: Vector2i) -> int: return FarmGoal._depth(t))
	ok("прочитаны оба — к мастерской под землёй", step.get("text") == "Найди кусочек письма" and step["have"] == 2
			and World.terminals.has(cell) and not _is_camp(cell), str(step))
	ok("к той, до которой легче докопаться, и глубина названа", deep <= Balance.WORM_DEPTH and String(step["detail"]).contains("глубина %d" % deep),
			"%d из %s, «%s»" % [deep, ruins, step["detail"]])
	# Дорога длинная: двадцать шагов — и карточка ведёт ещё минуту.
	var way: int = signi(cell.x - World.world_to_cell(player.global_position).x)
	var lost: Array = []
	for i in 4:
		Game.game_time += FarmGoal.EARLY_SEC - 10.0
		player.global_position = _grass(World.world_to_cell(player.global_position).x + way * 20)
		if _cell(FarmGoal.early(player)) != cell:
			lost.append(i)
	ok("идёт — карточка ведёт и на четвёртой минуте", lost.is_empty(), str(lost))
	Game.game_time += FarmGoal.EARLY_SEC + 1.0
	ok("встал — через минуту карточка о своём", FarmGoal.early(player).is_empty())


func _days() -> void:
	var was: Vector2 = player.global_position
	player.global_position = _v.rocket.door_pos()
	var calls: Array = []
	for day in 8:
		var step: Dictionary = _after(FarmGoal.EARLY_WAIT + 1.0)
		Game.game_time += FarmGoal.EARLY_SEC + 1.0
		FarmGoal.early(player)
		var again: Dictionary = _after(FarmGoal.EARLY_WAIT + 1.0)
		calls.append([step.get("part", ""), again.get("part", "")])
		Game.day_number += 1
	ok("раз в день и пять дней, не больше", calls.slice(0, FarmGoal.KNOCK_TIMES).all(func(c: Array) -> bool: return c == ["letter0.2", ""])
			and calls.slice(FarmGoal.KNOCK_TIMES).all(func(c: Array) -> bool: return c == ["", ""]), str(calls))
	player.global_position = was


# ---------------------------------------------------------------- ПЕРЕД ВЗЛЁТОМ

func _bound() -> void:
	FarmGoal.reset()
	FarmGoal.early(player, true)
	Game.game_time += FarmGoal.EARLY_WAIT + 1.0
	var step: Dictionary = FarmGoal.early(player, true)
	ok("котолёт готов, а письмо не сложено — карточка зовёт за кусочком", step.get("part") == "letter0.2", str(step))


func _under() -> void:
	var here: Vector2i = World.world_to_cell(_v.rocket.door_pos())
	var near: Vector2i = Vector2i(-1, -1)
	for t: Vector2i in World.terminals:
		if FarmGoal._depth(t) > Balance.WORM_DEPTH and (near.x < 0 or absi(t.x - here.x) < absi(near.x - here.x)):
			near = t
	var was: Vector2 = player.global_position
	player.global_position = World.cell_to_world(near + Vector2i(8, -4))
	var step: Dictionary = LetterGoal.step(player)
	player.global_position = was
	ok("копает рядом с глубокой мастерской — ведёт к ней", near.x >= 0 and _cell(step) == near, "%s, а позвала к %s" % [near, _cell(step)])
	player._read_terminal(near)
	ok("письмо сложено — звать некуда", Tech.letter_done(0) and LetterGoal.step(player).is_empty())
