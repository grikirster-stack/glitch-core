extends ScenarioBase
## Элитры из перьев (docs/adr/0025-bird-feather.md, § 10): дюжина перьев ночных птиц — элитры,
## лапками. По лору крылья шили из перьев; раньше элитры были только удачей (одна птица из
## десяти), находкой в тайнике или наградой разведчика.
##  * рецепт: Balance.ELYTRA_FEATHERS перьев → одни элитры, руками, без чертежа, в разделе
##    «Основа»; слово «дюжина» в текстах — пока перьев двенадцать;
##  * халявы нет: рецепт не дешевле среднего везения и не дороже полутора; даже с самой большой
##    стаей каждую птичью ночь дюжина — не меньше восьми ночей; дюжина перьев — около смены
##    полёта птичкой; само перо по-прежнему не делают и не продают, элитр в лавках нет;
##  * карточки: перо называет элитры и число перьев, «нужен для» — элитры; у элитр «сделай
##    лапками», а пока пера не видел — состав рецепта закрыт;
##  * строка рецепта появляется с первым пером, герою об этом сказано один раз; строка
##    фейерверка ждёт самих элитр;
##  * одиннадцати перьев мало; дюжина — элитры в рюкзаке, перья ушли, лишние остались;
##    сшитые элитры — настоящие: в падении раскрываются; с ними открылся фейерверк;
##  * лететь или копить: взмахнул одним пером из дюжины — на элитры уже не хватает;
##  * двенадцатое перо со сбитой птицы — герою сказано про элитры; тринадцатое — молчим;
##    снова набралась дюжина — сказано снова; с элитрами в рюкзаке и в мастерской — молчим.
## Зал вырезан в камне под землёй: ни рельефа, ни деревьев.

const HALL_W: int = 40
const HALL_H: int = 20
## Клеток над полом, с которых котик падает, чтобы раскрыть сшитые элитры.
const DROP_TILES: int = 16
const SEWN_NOTE: String = "Теперь можно сделать: Элитры"
const DOZEN_NOTE: String = "Дюжина перьев"

var _x0: int = 0
var _floor: int = 0


func run() -> void:
	await wait(0.3)
	var low: int = 0
	_x0 = World.W / 2 + 70
	for x in range(_x0 - 2, _x0 + HALL_W + 2):
		low = maxi(low, World.surface[x])
	_floor = mini(low + 34, World.H - 8)
	_carve_box(_x0, _x0 + HALL_W - 1, _floor - HALL_H, _floor)
	_data()
	_cards()
	await _reveal()
	await _sew()
	await _fly_or_save()
	await _dozen()
	_strip()
	clear_input()
	finish()


# ------------------------------------------------------------------ РЕЦЕПТ И ЧИСЛА

func _data() -> void:
	var rec: Dictionary = _recipe(IDs.I.ELYTRA)
	ok("рецепт элитр: дюжина перьев — одни элитры, лапками и без чертежа", not rec.is_empty()
			and rec["in"] == {IDs.I.FEATHER: Balance.ELYTRA_FEATHERS} and int(rec["amount"]) == 1
			and String(rec["station"]) == "hand" and Game.blueprint_name(IDs.I.ELYTRA) == "", str(rec))
	ok("в текстах «дюжина» — перьев ровно двенадцать", Balance.ELYTRA_FEATHERS == 12
			and ItemNotes.about(IDs.I.FEATHER).contains("дюжин") and Player.FEATHER_DOZEN.contains("Дюжина"),
			"%d" % Balance.ELYTRA_FEATHERS)
	ok("рецепт записан в раздел «Основа»", CraftCats.known(IDs.I.ELYTRA)
			and CraftCats.of(IDs.I.ELYTRA) == CraftCats.BASE)
	var birds_luck: float = 1.0 / Balance.BIRD_DROP_ELYTRA
	var birds_sew: float = float(Balance.ELYTRA_FEATHERS) / float(Balance.BIRD_FEATHERS)
	ok("халявы нет: рецепт стоит птиц не меньше, чем среднее везение, и не больше полутора",
			birds_sew >= birds_luck and birds_sew <= birds_luck * 1.5,
			"рецепт %.0f птиц, везение %.0f" % [birds_sew, birds_luck])
	var best_night: float = Balance.BIRD_NIGHT_CHANCE * float(Balance.BIRD_FLOCK_MAX * Balance.BIRD_FEATHERS)
	var nights: float = float(Balance.ELYTRA_FEATHERS) / best_night
	ok("даже если стая всегда самая большая и сбиты все — на дюжину уйдёт не меньше восьми ночей",
			nights >= 8.0, "%.1f ночи" % nights)
	var flight: float = float(Balance.ELYTRA_FEATHERS) * Balance.FEATHER_TIME
	ok("лететь или копить — выбор настоящий: дюжина перьев — от половины до двух смен полёта",
			flight >= 0.5 * Game.cycle_seconds() and flight <= 2.0 * Game.cycle_seconds(),
			"%.0f с полёта, день %.0f с" % [flight, Game.cycle_seconds()])
	ok("само перо по-прежнему не делают и не продают, элитр в лавках города нет",
			_recipe(IDs.I.FEATHER).is_empty() and CityShop.deal_of(IDs.I.FEATHER).is_empty()
			and CityShop.deal_of(IDs.I.ELYTRA).is_empty())


# ------------------------------------------------------------------ КАРТОЧКИ

func _cards() -> void:
	var steps: PackedStringArray = ItemNotes.howto(IDs.I.FEATHER)
	var all_steps: String = " ".join(steps)
	ok("карточка пера: шаги называют элитры и число перьев, «нужен для» — элитры",
			all_steps.contains("элитры") and all_steps.contains("%d перьев" % Balance.ELYTRA_FEATHERS)
			and ItemNotes.used_for(IDs.I.FEATHER).contains("элитры"), all_steps)
	var fits: bool = steps.size() <= ItemNotes.HOWTO_STEPS
	for step in steps:
		fits = fits and step.length() <= ItemNotes.HOWTO_MAX and not step.contains("{")
	ok("шагов у пера не больше четырёх, каждый влезает в строку", fits, "%d шагов" % steps.size())
	var how: String = ItemNotes.how_to_get(IDs.I.ELYTRA)
	ok("элитры: «как добыть» — сделай лапками из перьев, строка короткая", how.begins_with("сделай лапками")
			and how.contains("перо ночной птицы ×%d" % Balance.ELYTRA_FEATHERS)
			and how.length() <= ItemNotes.SOURCE_MAX, how)
	# Журнал: состав закрытого рецепта не называем — про птиц говорит строка «где взять».
	var seen0: Dictionary = player.inv.seen_items.duplicate()
	player.inv.seen_items.erase(IDs.I.FEATHER)
	player.inv.seen_items.erase(IDs.I.ELYTRA)
	var closed: String = " | ".join(PackedStringArray(ItemNotes.where_lines(IDs.I.ELYTRA, player)))
	player.inv.seen_items[IDs.I.FEATHER] = true
	var opened: String = " | ".join(PackedStringArray(ItemNotes.where_lines(IDs.I.ELYTRA, player)))
	player.inv.seen_items = seen0
	ok("журнал: пока пера не видел — состав закрыт, но птицы названы; увидел — «перо ×12»",
			closed.contains("Рецепт появится") and not closed.contains("×") and closed.contains("птиц")
			and opened.contains("перо ночной птицы ×%d" % Balance.ELYTRA_FEATHERS), "%s || %s" % [closed, opened])


# ------------------------------------------------------------------ СТРОКА РЕЦЕПТА

func _reveal() -> void:
	_strip()
	await _stand(6)
	for id in [IDs.I.FEATHER, IDs.I.ELYTRA, IDs.I.FIREWORK]:
		player.inv.seen_items.erase(id)
	var rec: Dictionary = _recipe(IDs.I.ELYTRA)
	var rocket: Dictionary = _recipe(IDs.I.FIREWORK)
	var panel: InventoryPanel = UI.panel
	key_event(KEY_I)
	await wait(0.3)
	panel._check_cache()
	ok("пера ещё не было: строки элитр в рюкзаке нет", panel.visible and not DB.recipe_unlocked(rec, player)
			and not panel._recipes("hand").has(rec))
	UI.hud.clear_notes()
	player.collect(IDs.I.FEATHER, 1)
	await wait(0.2)
	panel._check_cache()
	ok("первое перо — строка элитр появилась, герою сказано один раз, с иконкой элитр",
			DB.recipe_unlocked(rec, player) and panel._recipes("hand").has(rec) and _count_notes(SEWN_NOTE) == 1
			and _note_icon(SEWN_NOTE) == IDs.I.ELYTRA, _notes())
	ok("перо назвало себя — и в этой строке тоже про элитры", note_has(ItemNotes.first_line(IDs.I.FEATHER))
			and ItemNotes.first_line(IDs.I.FEATHER).contains("элитры"), _notes())
	ok("строка фейерверка ждёт самих элитр", not rocket.is_empty() and not DB.recipe_unlocked(rocket, player))
	player.collect(IDs.I.FEATHER, 1)
	await wait(0.2)
	ok("второе перо строку про рецепт не повторяет", _count_notes(SEWN_NOTE) == 1, _notes())
	var tip: String = _tip_text(panel._recipe_tooltip(rec))
	ok("подсказка строки: что такое элитры и как добыть перья, которых не хватает",
			tip.contains(ItemNotes.about(IDs.I.ELYTRA)) and tip.contains(ItemNotes.how_to_get(IDs.I.FEATHER)), tip)
	key_event(KEY_I)
	await wait(0.2)


# ------------------------------------------------------------------ ШЬЁМ

func _sew() -> void:
	_strip()
	var rec: Dictionary = _recipe(IDs.I.ELYTRA)
	var rocket: Dictionary = _recipe(IDs.I.FIREWORK)
	var inv: Inventory = player.inv
	var panel: InventoryPanel = UI.panel
	key_event(KEY_I)
	await wait(0.3)
	_give_feathers(Balance.ELYTRA_FEATHERS - 1)
	panel._craft(rec)
	await wait(0.1)
	ok("одиннадцати перьев мало: элитр нет, перья целы", inv.count_of(IDs.I.ELYTRA) == 0
			and inv.count_of(IDs.I.FEATHER) == Balance.ELYTRA_FEATHERS - 1, panel.last_feedback)
	inv.add(IDs.I.FEATHER, 3)
	UI.hud.clear_notes()
	panel._craft(rec)
	await wait(0.2)
	ok("дюжина перьев — элитры в рюкзаке: ушло ровно двенадцать, два пера остались",
			inv.count_of(IDs.I.ELYTRA) == 1 and inv.count_of(IDs.I.FEATHER) == 2 and player.has_elytra(),
			"элитр %d, перьев %d, «%s»" % [inv.count_of(IDs.I.ELYTRA), inv.count_of(IDs.I.FEATHER), panel.last_feedback])
	ok("первые элитры: герою сказано, как лететь, и открылся рецепт фейерверка", note_has("Элитры!")
			and note_has("Новый рецепт: фейерверк") and DB.recipe_unlocked(rocket, player), _notes())
	key_event(KEY_I)
	await wait(0.2)
	# Сшитые элитры — те же элитры: в падении раскрываются.
	await _stand(6)
	player.global_position = _stand_at(_x0 + 6, _floor) - Vector2(0.0, float(DROP_TILES * World.TILE))
	player.vel = Vector2.ZERO
	player.on_ground = false
	await wait(0.25)
	await _tap(KEY_SPACE)
	await wait(0.15)
	ok("сшитые элитры — настоящие: в падении крылья раскрылись", player.gliding,
			"скорость %s" % str(player.vel))
	var landed: bool = await wait_until(func() -> bool: return player.on_ground, 8.0)
	await wait(0.1)
	ok("посадка: котик на полу, крылья сложены", landed and not player.gliding)
	clear_input()


# ------------------------------------------------------------------ ЛЕТЕТЬ ИЛИ КОПИТЬ

func _fly_or_save() -> void:
	_strip()
	var rec: Dictionary = _recipe(IDs.I.ELYTRA)
	await _stand(6)
	var slot: int = _give_feathers(Balance.ELYTRA_FEATHERS)
	player.inv.selected = slot
	var enough: bool = String(InvOps.craft_check(player, rec)["code"]) == "ok"
	aim(player.global_position + Vector2(200.0, -100.0))
	await wait(0.1)
	press_mouse(MOUSE_BUTTON_RIGHT)
	var became: bool = await wait_until(func() -> bool: return player.is_bird(), 1.0)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.1)
	var check: Dictionary = InvOps.craft_check(player, rec)
	ok("лететь или копить: взмахнул одним пером из дюжины — на элитры уже не хватает", enough and became
			and player.inv.count_of(IDs.I.FEATHER) == Balance.ELYTRA_FEATHERS - 1 and String(check["code"]) != "ok",
			"хватало %s, птичка %s, перьев %d, крафт «%s»" % [str(enough), str(became),
			player.inv.count_of(IDs.I.FEATHER), String(check["code"])])
	player.bird_end()
	player.feather_fall = false
	clear_input()


# ------------------------------------------------------------------ ДЮЖИНА НАБРАЛАСЬ

func _dozen() -> void:
	_strip()
	await _stand(6)
	var inv: Inventory = player.inv
	_give_feathers(Balance.ELYTRA_FEATHERS - 2)
	player.feather_told = true
	UI.hud.clear_notes()
	var first: Bird = _put_bird(player.global_position + Vector2(30.0, -14.0))
	select_empty_slot()
	await _slash(first.global_position)
	var got: bool = await wait_until(func() -> bool: return inv.count_of(IDs.I.FEATHER) == Balance.ELYTRA_FEATHERS - 1, 4.0)
	await wait(0.2)
	ok("одиннадцатое перо со сбитой птицы — про элитры пока молчим", got and not note_has(DOZEN_NOTE), _notes())
	var second: Bird = _put_bird(player.global_position + Vector2(-30.0, -14.0))
	await wait(0.5)
	await _slash(second.global_position)
	got = await wait_until(func() -> bool: return inv.count_of(IDs.I.FEATHER) == Balance.ELYTRA_FEATHERS, 4.0)
	await wait(0.2)
	ok("двенадцатое перо — герою сказано, что из дюжины шьют элитры, с иконкой элитр", got
			and _count_notes(DOZEN_NOTE) == 1 and _note_icon(DOZEN_NOTE) == IDs.I.ELYTRA, _notes())
	player.collect(IDs.I.FEATHER, 1)
	await wait(0.1)
	ok("тринадцатое перо строку не повторяет", _count_notes(DOZEN_NOTE) == 1, _notes())
	inv.remove_id(IDs.I.FEATHER, 2)
	player.collect(IDs.I.FEATHER, 1)
	await wait(0.1)
	ok("потратил перья и снова набрал дюжину — сказано снова", inv.count_of(IDs.I.FEATHER) == Balance.ELYTRA_FEATHERS
			and _count_notes(DOZEN_NOTE) == 2, _notes())
	# У кого элитры уже есть, тому про дюжину не говорим: рецепт он видит и так.
	UI.hud.clear_notes()
	inv.remove_id(IDs.I.FEATHER, 1)
	inv.add(IDs.I.ELYTRA, 1)
	player.collect(IDs.I.FEATHER, 1)
	await wait(0.1)
	ok("с элитрами в рюкзаке про дюжину молчим", inv.count_of(IDs.I.FEATHER) == Balance.ELYTRA_FEATHERS
			and not note_has(DOZEN_NOTE), _notes())
	# Мастерская: там всё берут из каталога, копить нечего.
	_strip()
	_give_feathers(Balance.ELYTRA_FEATHERS - 1)
	Game.creative = true
	player.collect(IDs.I.FEATHER, 1)
	Game.creative = false
	await wait(0.1)
	ok("в мастерской про дюжину молчим", inv.count_of(IDs.I.FEATHER) == Balance.ELYTRA_FEATHERS
			and not note_has(DOZEN_NOTE), _notes())


# ------------------------------------------------------------------ ПОМОЩНИКИ

## Рецепт, который делает предмет out_id ({} — такого нет).
func _recipe(out_id: int) -> Dictionary:
	for r in DB.recipes:
		if int(r["out"]) == out_id:
			return r
	return {}


## Герой стоит в k клетках от левой стены зала, котиком и без крыльев.
func _stand(k: int) -> void:
	clear_input()
	player.bird_end()
	player.feather_fall = false
	player.gliding = false
	player.hp = Player.MAX_HP
	player.invuln = 1.0e9
	player.global_position = _stand_at(_x0 + k, _floor)
	player.vel = Vector2.ZERO
	await wait_until(func() -> bool: return player.on_ground, 2.0)
	await wait(0.15)


func _stand_at(x: int, floor_row: int) -> Vector2:
	return Vector2(float(x * World.TILE) + 8.0, float(floor_row * World.TILE) - Player.SIZE.y * 0.5 - 0.5)


## Ночная птица в точке at: стоит на месте, элитр с неё не будет.
func _put_bird(at: Vector2) -> Bird:
	var bird: Bird = Bird.create(at, 1)
	World.add_world_node(bird)
	bird.global_position = at
	bird.set_physics_process(false)
	bird.rng.seed = _seed_where(func(x: float) -> bool: return x >= Balance.BIRD_DROP_ELYTRA)
	return bird


## Взмах лапой в точку at.
func _slash(at: Vector2) -> void:
	aim(at)
	await wait(0.1)
	press_mouse(MOUSE_BUTTON_LEFT)
	await wait(0.15)
	release_mouse(MOUSE_BUTTON_LEFT)


## Короткое нажатие: два кадра физики — герой видит фронт.
func _tap(code: int) -> void:
	hold(code)
	await wait(0.06)
	release(code)


## Сид ГСЧ, у которого первое randf() удовлетворяет условию.
func _seed_where(cond: Callable) -> int:
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	for s in range(1, 5000):
		r.seed = s
		if cond.call(r.randf()):
			return s
	return 1


## Перья в пустой ячейке хотбара; возвращает её номер.
func _give_feathers(n: int) -> int:
	_strip()
	var slot: int = empty_slot()
	player.inv.slots[slot] = ItemStack.new(IDs.I.FEATHER, n)
	return slot


## Убрать перья, элитры и фейерверки из рюкзака.
func _strip() -> void:
	for id in [IDs.I.FEATHER, IDs.I.ELYTRA, IDs.I.FIREWORK]:
		while player.inv.count_of(id) > 0:
			player.inv.remove_id(id, 1)


## Пустой короб из воздуха [x0..x1] × [y0..y1) в каменной рамке, пол — y1.
func _carve_box(x0: int, x1: int, y0: int, y1: int) -> void:
	for x in range(x0 - 1, x1 + 2):
		for y in range(y0 - 1, y1 + 1):
			var edge: bool = x == x0 - 1 or x == x1 + 1 or y == y0 - 1 or y == y1
			World.set_tile(x, y, IDs.T.STONE if edge else IDs.T.AIR)


func _count_notes(part: String) -> int:
	var n: int = 0
	for e in UI.hud.notes:
		if String(e.get("text", "")).contains(part):
			n += 1
	return n


## Иконка оповещения с этим текстом (−1 — такого нет).
func _note_icon(part: String) -> int:
	for e in UI.hud.notes:
		if String(e.get("text", "")).contains(part):
			return int(e.get("icon", 0))
	return -1


## Все строки подсказки одним текстом.
func _tip_text(lines: Array) -> String:
	var parts: PackedStringArray = []
	for l in lines:
		parts.append(String(l.get("t", "")))
	return "\n".join(parts)


func _notes() -> String:
	var out: PackedStringArray = PackedStringArray()
	for n in UI.hud.notes:
		out.append(String(n.get("text", "")))
	return " | ".join(out)
