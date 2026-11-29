class_name Voyage
extends Node
## Котолёт: склад, груз, ракета, «все на борт», отсчёт, полёт и миры биомов
## (docs/rocket.md, этап 1). Узел живёт под Game (Game.voyage) всю жизнь процесса.
##
## Петля: доска склада (StorageBoard) → сундуки в радиусе STORE_RADIUS клеток — склад →
## на доске список груза для выбранного биома (Biomes.cargo) → груз собран → E у доски:
## «Построить котолёт» — груз уходит из сундуков, на ровной площадке рядом встаёт
## котолёт (Rocket) → E у дверцы — кабина (RocketCabin) → когда на борту все живые
## герои, красная кнопка: отсчёт COUNTDOWN с → полёт FLIGHT_TIME с → новый мир биома.
##
## Миры биомов: каждый биом — свой мир и свой файл. Улетая, мир пишется в слот
## «<слот>@<биом>» (park_slot), прилетая — читается оттуда же (там всё, что построили),
## а если там ещё не были — строится заново по сиду биома (Biomes.world_seed). Текущий
## мир всегда лежит в основном слоте (F5, «Продолжить», автосохранение сети). Герой,
## рюкзак, рыбки, чертежи, смена и этап цели летят с героем; постройки остаются в мире.
##
## Сеть (дома, хост — игрок): считает хост. Состояние — кадр ROCKET (var_to_bytes,
## при изменении и раз в STATE_EVERY с); перелёт — кадр TRAVEL {seed, biome}: клиент
## строит мир по сиду и биому и просит снимок, как при входе. Команды клиента
## (сесть/выйти, кнопка, построить, куда летим) — InvOp.VOYAGE.

## Склад — сундуки не дальше стольких клеток от доски.
const STORE_RADIUS: int = 8
## Отсчёт на красной кнопке, с.
const COUNTDOWN: float = 10.0
## Полёт целиком, с; на SWAP_AT с (экран уже весь в звёздах) меняется мир.
const FLIGHT_TIME: float = 6.0
const SWAP_AT: float = 3.0
## Котолёт собирается на площадке за столько секунд (ступени снизу вверх).
const BUILD_TIME: float = 4.0
## Площадку ищем не дальше стольких клеток от доски (или от лагеря после посадки).
const PAD_SEARCH: int = 18
## Над котолётом нужно небо: столько клеток выше носа без блоков.
const SKY_NEED: int = 12
## Пересчёт склада у хоста, с.
const TICK: float = 0.25
## Кадр ROCKET и без изменений — раз в столько секунд (новые клиенты, потери).
const STATE_EVERY: float = 2.0
## Действия InvOp.VOYAGE.
enum Act { NONE, BOARD_ON, BOARD_OFF, LAUNCH, BUILD, TARGET, STOP }

signal changed
## Перелёт закончен: мир биома готов (сценарии и HUD).
signal arrived(biome: String)

# --- общее для всех миров (летит с героями)
## Биом текущего мира (World.biome то же самое).
var biome: String = Biomes.MEADOW
## Где уже были: туда маршрут проложен — рейс за четверть груза.
var visited: PackedStringArray = PackedStringArray([Biomes.MEADOW])
## Сид стартового мира: от него сиды остальных биомов (Biomes.world_seed).
var home_seed: int = 0
## Перелётов за игру (журнал, сценарии).
var flights: int = 0
## Новая цель «котолёт» уже объявлена (раз за игру, на втором рассвете).
var intro_done: bool = false

# --- этот мир
## Куда летим ("" — по умолчанию: следующий открытый).
var target: String = ""
## Доска склада, которая считает (−1 — досок нет).
var board_cell: Vector2i = Vector2i(-1, -1)
var cargo_need: Dictionary = {}
var cargo_have: Dictionary = {}
var cargo_ready: bool = false
## Котолёт: клетка над серединой площадки (низ корпуса — верх этой клетки + 1). −1 — нет.
var rocket_cell: Vector2i = Vector2i(-1, -1)
## Сборка 0..1 (анимация ступеней).
var rocket_build: float = 0.0
## Отсчёт (−1 — нет) и полёт (−1 — нет), с.
var countdown: float = -1.0
var flight: float = -1.0
## На борту: пир → true (хост и одиночная); у клиента — числа из кадра.
var aboard: Dictionary = {}
var aboard_n: int = 0
var alive_n: int = 1
## Ник того, кого ждём на борт ("" — никого).
var waiting_for: String = ""
## Заданий деревни выполнено в этом мире (открывает следующий биом).
var village_done: int = 0

var rocket: Rocket = null
var _tick_t: float = 0.0
var _state_t: float = 0.0
var _sent_hash: int = 0
var _swapped: bool = false
## Клиент: прилёт ещё ждёт снимка хоста (полёт не кончается раньше).
var _await_snapshot: bool = false
var _last_cd_sec: int = -1


func _ready() -> void:
	Net.on(NetCodec.Msg.ROCKET, _on_rocket)
	Net.on(NetCodec.Msg.TRAVEL, _on_travel)
	Net.peer_left.connect(func(id: int, _info: Dictionary) -> void: aboard.erase(id))
	Game.day_started.connect(_on_day)


## Второй рассвет: объявить большую цель — котолёт (раз за игру).
func _on_day(day: int) -> void:
	if intro_done or day < 2 or not Net.is_authority() or Game.scenario_mode or Game.in_mission():
		return
	intro_done = true
	_team_say("Новая большая цель — котолёт! Сделай доску склада, поставь рядом сундуки и копи груз: полетим в «%s»!"
			% Biomes.name_of(target_biome()), Color(1.0, 0.85, 0.4))


## Новый забег: всё с нуля (Game.reset_run). Котолёт прошлого мира — прочь.
func reset() -> void:
	reset_world()
	biome = World.biome
	visited = PackedStringArray([biome])
	home_seed = World.world_seed
	flights = 0
	intro_done = false


## Только «этот мир»: перелёт и загрузка ставят своё поверх.
func reset_world() -> void:
	target = ""
	board_cell = Vector2i(-1, -1)
	cargo_need = {}
	cargo_have = {}
	cargo_ready = false
	rocket_cell = Vector2i(-1, -1)
	rocket_build = 0.0
	countdown = -1.0
	flight = -1.0
	aboard.clear()
	aboard_n = 0
	waiting_for = ""
	village_done = 0
	_swapped = false
	_await_snapshot = false
	_sync_rocket_node()
	changed.emit()


# ------------------------------------------------------------------ КАДР

func _process(delta: float) -> void:
	if Game.player == null or not is_instance_valid(Game.player):
		return
	if rocket_build < 1.0 and rocket_cell.x >= 0:
		rocket_build = minf(1.0, rocket_build + delta / BUILD_TIME)
	if Net.is_authority():
		_host_process(delta)
	else:
		_client_process(delta)


func _host_process(delta: float) -> void:
	_tick_t -= delta
	if _tick_t <= 0.0:
		_tick_t = TICK
		_recount()
	if countdown >= 0.0:
		_count_aboard()
		if aboard_n < alive_n or aboard_n == 0:
			countdown = -1.0
			_team_say("Отсчёт отменён: кто-то выскочил из котолёта.", Color(1.0, 0.7, 0.4))
		else:
			countdown -= delta
			_beep_second()
			if countdown <= 0.0:
				countdown = -1.0
				_start_flight()
	if flight >= 0.0:
		flight += delta
		_keep_heroes_safe()
		if flight >= SWAP_AT and not _swapped:
			_swapped = true
			travel(target_biome())
		if flight >= FLIGHT_TIME:
			flight = -1.0
			_swapped = false
			_landed()
	if Net.is_host():
		_state_t -= delta
		var h: int = hash(state_dict())
		if h != _sent_hash or _state_t <= 0.0:
			_sent_hash = h
			_state_t = STATE_EVERY
			Net.send(NetCodec.Msg.ROCKET, NetCodec.encode_rocket(state_dict()))


func _client_process(delta: float) -> void:
	if countdown >= 0.0:
		countdown = maxf(0.0, countdown - delta)
		_beep_second()
	if flight >= 0.0:
		flight += delta
		if flight >= FLIGHT_TIME and not _await_snapshot:
			flight = -1.0
			_landed()


func _beep_second() -> void:
	var s: int = int(ceil(countdown))
	if s != _last_cd_sec:
		_last_cd_sec = s
		if s > 0 and s <= int(COUNTDOWN):
			Sfx.play("power", -10.0, 0.8 + 0.05 * float(int(COUNTDOWN) - s))


# ------------------------------------------------------------------ СКЛАД

## Дверца котолёта рядом (котолёт собран и стоит) — для E «сесть». null — нет.
func rocket_door_near(p: Vector2):
	if rocket == null or not is_instance_valid(rocket) or rocket_build < 1.0 or flight >= 0.0:
		return null
	return rocket if rocket.door_near(p) else null


## Пересчитать склад (хост): доска, список, сколько лежит, готово ли.
func _recount() -> void:
	board_cell = _find_board()
	village_done = _village_done()
	var tb: String = target_biome()
	if tb != target and target != "" and not can_fly_to(target):
		target = ""
	cargo_need = Biomes.cargo(tb, visited.has(tb)) if tb != "" else {}
	cargo_have = {}
	for id in cargo_need:
		cargo_have[id] = 0
	if board_cell.x >= 0:
		for ch in store_chests():
			for s in ch.slots:
				if not s.is_empty() and cargo_have.has(s.id):
					cargo_have[s.id] = int(cargo_have[s.id]) + s.count
	var ready: bool = board_cell.x >= 0 and not cargo_need.is_empty()
	for id in cargo_need:
		if int(cargo_have.get(id, 0)) < int(cargo_need[id]):
			ready = false
	if ready and not cargo_ready and rocket_cell.x < 0:
		_team_say("Груз готов! Подойди к доске склада — [E] и «Построить котолёт».",
				Color(0.5, 1.0, 0.6))
	cargo_ready = ready
	_count_aboard()
	changed.emit()


## Первая доска склада (по клетке). Прежняя, если ещё стоит, — она и считает.
func _find_board() -> Vector2i:
	var prev = World.machines.get(board_cell) if board_cell.x >= 0 else null
	if prev != null and is_instance_valid(prev) and prev is StorageBoard and not prev.is_queued_for_deletion():
		return board_cell
	var best: Vector2i = Vector2i(-1, -1)
	for c in World.machines:
		var m = World.machines[c]
		if m is StorageBoard and is_instance_valid(m) and not m.is_queued_for_deletion():
			if best.x < 0 or c.y * World.W + c.x < best.y * World.W + best.x:
				best = c
	return best


## Сундуки склада: в радиусе STORE_RADIUS клеток от доски.
func store_chests() -> Array:
	var out: Array = []
	if board_cell.x < 0:
		return out
	for c in World.machines:
		var m = World.machines[c]
		if not (m is Chest) or not is_instance_valid(m) or m.is_queued_for_deletion():
			continue
		if absi(c.x - board_cell.x) <= STORE_RADIUS and absi(c.y - board_cell.y) <= STORE_RADIUS:
			out.append(m)
	return out


## Сколько строк списка уже собрано и всего.
func cargo_lines_done() -> int:
	var n: int = 0
	for id in cargo_need:
		if int(cargo_have.get(id, 0)) >= int(cargo_need[id]):
			n += 1
	return n


## Доля собранного груза 0..1 (по штукам, каждая строка не больше своей нормы).
func cargo_fraction() -> float:
	var need: int = 0
	var have: int = 0
	for id in cargo_need:
		need += int(cargo_need[id])
		have += mini(int(cargo_have.get(id, 0)), int(cargo_need[id]))
	return float(have) / float(need) if need > 0 else 0.0


func _village_done() -> int:
	var n: int = 0
	for e in Game.village:
		if e is Array and e.size() >= 1:
			n += int(e[0])
	return n


# ------------------------------------------------------------------ КУДА ЛЕТИМ

## Можно ли лететь в биом b: не сюда же; уже были — маршрут открыт; следующий по
## цепочке — первый (Снег) всегда, дальше — после TASKS_TO_OPEN заданий деревни здесь.
func can_fly_to(b: String) -> bool:
	if b == biome or not Biomes.is_known(b):
		return false
	if visited.has(b):
		return true
	if Biomes.next_of(_frontier()) != b:
		return false
	return Biomes.index_of(b) <= 1 or village_done >= Biomes.TASKS_TO_OPEN


## Почему в биом b пока нельзя ("" — можно).
func locked_reason(b: String) -> String:
	if b == biome:
		return "мы здесь"
	if can_fly_to(b):
		return ""
	if Biomes.next_of(_frontier()) == b:
		return "помоги котикам этого мира: заданий %d/%d" % [mini(village_done, Biomes.TASKS_TO_OPEN),
				Biomes.TASKS_TO_OPEN]
	return "сначала открой биомы по порядку"


## Самый дальний открытый биом по цепочке.
func _frontier() -> String:
	var best: String = Biomes.MEADOW
	for b in visited:
		if Biomes.index_of(b) > Biomes.index_of(best):
			best = b
	return best


## Биом, куда сейчас собираем груз.
func target_biome() -> String:
	if target != "" and can_fly_to(target):
		return target
	var nxt: String = Biomes.next_of(_frontier())
	if nxt != "" and can_fly_to(nxt):
		return nxt
	for b in Biomes.ORDER:
		if can_fly_to(b):
			return b
	return nxt if nxt != "" else ""


## Список биомов для карты: [{id, name, open, here, visited, why}].
func map_entries() -> Array:
	var out: Array = []
	for b in Biomes.ORDER:
		out.append({"id": b, "name": Biomes.name_of(b), "open": can_fly_to(b), "here": b == biome,
				"visited": visited.has(b), "why": locked_reason(b), "target": b == target_biome()})
	return out


## Сменить цель (стрелки на доске и карта в кабине). Клиент — командой хосту.
func pick_target(hero, b: String) -> String:
	if not Net.is_authority():
		_send_cmd(Act.TARGET, maxi(0, Biomes.index_of(b)))
		return ""
	if not can_fly_to(b):
		return "Туда пока нельзя: %s." % locked_reason(b)
	if countdown >= 0.0 or flight >= 0.0:
		return "Отсчёт уже идёт!"
	target = b
	_recount()
	return "Летим в «%s»! Груз: %s." % [Biomes.name_of(b), cargo_text()]


## Следующий открытый биом по кругу (стрелка ▶) или предыдущий (◀).
func cycle_target(step: int) -> String:
	var open: Array = []
	for b in Biomes.ORDER:
		if can_fly_to(b):
			open.append(b)
	if open.is_empty():
		return ""
	var i: int = open.find(target_biome())
	return String(open[posmod(i + step, open.size())])


## Груз строкой: «брёвна 12/30, камень 80/80…».
func cargo_text() -> String:
	var parts: PackedStringArray = PackedStringArray()
	for id in cargo_need:
		parts.append("%s %d/%d" % [DB.item_name(int(id)).to_lower(), mini(int(cargo_have.get(id, 0)),
				int(cargo_need[id])), int(cargo_need[id])])
	return ", ".join(parts)


# ------------------------------------------------------------------ КОТОЛЁТ

## «Построить котолёт» (E у доски, кнопка в окне склада). Итог — строка герою.
func build_rocket(hero) -> String:
	if not Net.is_authority():
		_send_cmd(Act.BUILD, 0)
		return ""
	_recount()
	if rocket_cell.x >= 0:
		return "Котолёт уже стоит — садись в него!"
	if board_cell.x < 0:
		return "Нужна доска склада."
	if not cargo_ready:
		return "Груза не хватает: %s." % cargo_text()
	var pad: Vector2i = find_pad(board_cell)
	if pad.x < 0:
		return "Нужна ровная площадка рядом со складом: 3 клетки земли и небо над ними."
	_take_cargo()
	rocket_cell = pad
	rocket_build = 0.0
	cargo_ready = false
	_sync_rocket_node()
	_recount()
	_team_say("Котолёт собран! Садитесь все: [E] у дверцы — и красная кнопка в кабине.",
			Color(1.0, 0.85, 0.4))
	Sfx.play("power", -4.0, 0.9)
	return ""


## Груз уходит из сундуков склада (по списку, сундук за сундуком).
func _take_cargo() -> void:
	var left: Dictionary = cargo_need.duplicate()
	for ch in store_chests():
		for s in ch.slots:
			if s.is_empty() or int(left.get(s.id, 0)) <= 0:
				continue
			var k: int = mini(s.count, int(left[s.id]))
			left[s.id] = int(left[s.id]) - k
			s.take(k)
		ch.queue_redraw()


## Ровная площадка под котолёт рядом с from: 3 клетки твёрдой земли в ряд, над ними
## воздух на высоту котолёта, без построек и тайлов. Клетка — над серединой площадки.
func find_pad(from: Vector2i) -> Vector2i:
	for r in range(2, PAD_SEARCH + 1):
		for sgn in [1, -1]:
			var x: int = from.x + r * sgn
			var c: Vector2i = _pad_at_column(x, from.y)
			if c.x >= 0:
				return c
	return Vector2i(-1, -1)


func _pad_at_column(x: int, near_y: int) -> Vector2i:
	if x < 3 or x > World.W - 4:
		return Vector2i(-1, -1)
	# Земля в столбце x: первая твёрдая клетка вниз от near_y − 10.
	var y0: int = clampi(near_y - 10, 2, World.H - 3)
	for y in range(y0, mini(near_y + 12, World.H - 2)):
		if not World.is_solid_cell(Vector2i(x, y)):
			continue
		if World.is_solid_cell(Vector2i(x, y - 1)):
			continue
		for dx in [-1, 0, 1]:
			if not World.is_solid_cell(Vector2i(x + dx, y)):
				return Vector2i(-1, -1)
			# Высота котолёта и небо над носом (иначе кнопка скажет «нужно небо»).
			for dy in range(1, Rocket.H_TILES + SKY_NEED + 1):
				var c: Vector2i = Vector2i(x + dx, y - dy)
				if c.y < 0:
					break
				if World.get_tile_v(c) != IDs.T.AIR or World.machines.has(c):
					return Vector2i(-1, -1)
		return Vector2i(x, y - 1)
	return Vector2i(-1, -1)


## Небо над котолётом: SKY_NEED клеток выше носа пусто (или до верха мира).
func sky_clear() -> bool:
	if rocket_cell.x < 0:
		return false
	# Ряды над носом: котолёт занимает rocket_cell.y − H_TILES + 1 … rocket_cell.y.
	var top: int = rocket_cell.y - Rocket.H_TILES
	for dx in [-1, 0, 1]:
		for y in range(maxi(0, top - SKY_NEED + 1), top + 1):
			var t: int = World.get_tile(rocket_cell.x + dx, y)
			if t != IDs.T.AIR and t != IDs.T.WATER:
				return false
	return true


func _sync_rocket_node() -> void:
	if rocket_cell.x < 0:
		if rocket != null and is_instance_valid(rocket):
			rocket.queue_free()
		rocket = null
		return
	if rocket == null or not is_instance_valid(rocket) or rocket.is_queued_for_deletion():
		rocket = Rocket.new()
		rocket.voyage = self
		World.add_world_node(rocket)
	rocket.place(rocket_cell)


# ------------------------------------------------------------------ НА БОРТ И КНОПКА

## Герой сел в кабину или вышел (Player._enter_house / _leave_house). Клиент — командой.
func set_aboard(hero, on: bool) -> void:
	if hero == null or not is_instance_valid(hero):
		return
	if not Net.is_authority():
		if hero == Game.player:
			_send_cmd(Act.BOARD_ON if on else Act.BOARD_OFF, 0)
		return
	var id: int = int(hero.peer_id) if int(hero.peer_id) > 0 else 1
	if on:
		aboard[id] = true
	else:
		aboard.erase(id)
	_count_aboard()
	changed.emit()


## Сколько живых героев и сколько из них на борту; кого ждём.
func _count_aboard() -> void:
	if not Net.is_authority():
		return
	var alive: int = 0
	var on: int = 0
	waiting_for = ""
	for p in Game.players:
		if p == null or not is_instance_valid(p) or bool(p.get("server_ghost")) or bool(p.dead):
			continue
		alive += 1
		var id: int = int(p.peer_id) if int(p.peer_id) > 0 else 1
		if aboard.has(id):
			on += 1
		elif waiting_for == "":
			waiting_for = String(p.nick) if String(p.nick) != "" else "друга"
	alive_n = maxi(alive, 1)
	aboard_n = on


## Красная кнопка в кабине. Итог — строка герою ("" — пошёл отсчёт или команда ушла).
func request_launch(hero) -> String:
	if not Net.is_authority():
		_send_cmd(Act.LAUNCH, 0)
		return ""
	if countdown >= 0.0:
		countdown = -1.0
		_team_say("Отсчёт остановлен.", Color(1.0, 0.8, 0.5))
		return ""
	if flight >= 0.0:
		return "Летим!"
	if rocket_cell.x < 0 or rocket_build < 1.0:
		return "Котолёт ещё собирается…"
	if not sky_clear():
		return "Над котолётом нужно небо! Убери блоки над носом."
	var tb: String = target_biome()
	if tb == "":
		return "Лететь пока некуда."
	_count_aboard()
	if aboard_n < alive_n:
		return "На борту %d из %d — ждём: %s." % [aboard_n, alive_n, waiting_for]
	countdown = COUNTDOWN
	_last_cd_sec = -1
	_team_say("Летим в «%s»! 10… 9… 8…" % Biomes.name_of(tb), Color(1.0, 0.85, 0.4))
	return ""


func _start_flight() -> void:
	flight = 0.0
	_swapped = false
	flights += 1
	Sfx.play("power", 0.0, 0.6)


## Пока летим — все герои целы (и на хосте прокси).
func _keep_heroes_safe() -> void:
	for p in Game.players:
		if p != null and is_instance_valid(p):
			p.invuln = maxf(float(p.invuln), 2.0)


func _landed() -> void:
	Sfx.play("place", -2.0, 0.6)
	if rocket != null and is_instance_valid(rocket):
		rocket.dust()
	var p = Game.player
	if p != null and is_instance_valid(p):
		p.invuln = maxf(float(p.invuln), 3.0)
	Game.notify("Посадка! Это «%s»: %s." % [Biomes.name_of(biome), String(Biomes.BLURBS.get(biome, ""))],
			Color(0.7, 0.95, 1.0))
	arrived.emit(biome)
	changed.emit()


# ------------------------------------------------------------------ ПЕРЕЛЁТ

## Слот, где ждёт мир биома b: «<основной слот>@<биом>».
func park_slot(b: String) -> String:
	return "%s@%s" % [main_slot(), b]


## Основной слот текущей игры: F5 в одиночной, автосохранение в сети.
func main_slot() -> String:
	if Net.is_host():
		return Save.net_auto_slot(String(Net.session.get("session_name", "")))
	return Save.slot


## Перелёт в биом to (хост и одиночная): прежний мир — в его слот, новый — из слота
## или по сиду; герои у дверцы котолёта. В сети — кадр TRAVEL клиентам.
func travel(to: String) -> bool:
	if not Net.is_authority() or to == "" or to == biome:
		return false
	var keep: Dictionary = _keep_global()
	var from: String = biome
	# Полёт ещё идёт (экран в звёздах): мир новый, а таймер полёта — тот же.
	var fl_keep: float = flight
	_take_heroes_out()
	Save.close_windows()
	if Net.is_host() and Game.net_world != null:
		Game.net_world.stop_for_travel()
	# Прежний мир — в его слот: котолёт улетел, его там нет.
	var rc: Vector2i = rocket_cell
	rocket_cell = Vector2i(-1, -1)
	var parked_ok: bool = Save.save_park(park_slot(from))
	rocket_cell = rc
	if not parked_ok:
		push_warning("Котолёт: мир «%s» не записан: %s" % [from, Save.last_error])
	var loaded: bool = false
	var d: Dictionary = Save.read_park(park_slot(to), home_seed)
	if not d.is_empty():
		loaded = Save.apply_world_only(d)
	if not loaded:
		_fresh_world(to, keep)
	_restore_global(keep)
	biome = to
	World.biome = to
	if not visited.has(to):
		visited.append(to)
	reset_world_keep_global()
	flight = fl_keep
	_swapped = fl_keep >= 0.0
	_land_rocket()
	_place_heroes()
	Save.save_park(main_slot())
	if Net.is_host():
		Net.session["seed"] = World.world_seed
		Net.session["biome"] = to
		Net.send(NetCodec.Msg.TRAVEL, NetCodec.encode_travel(World.world_seed, to))
	print("КОТОЛЁТ: %s → %s, сид %d, %s" % [from, to, World.world_seed, "из слота" if loaded else "новый мир"])
	changed.emit()
	return true


## Новый мир биома: как старт забега, но общее (смена, чертежи, этап) остаётся.
func _fresh_world(to: String, _keep: Dictionary) -> void:
	_clear_live_world()
	World.biome = to
	Game.reset_run()
	Threat.reset()
	if World.tilemap:
		World.tilemap.clear()
	World.generate(Biomes.world_seed(home_seed, to))
	Game.tasks_total = World.terminals.size()


## Фантомы, кот, птицы, мобы и предметы прошлого мира — прочь (как раннер сценариев).
func _clear_live_world() -> void:
	for group in ["phantom", "bird", "cat_mob", "shuriken"]:
		for n in get_tree().get_nodes_in_group(group):
			if is_instance_valid(n) and n.get_parent() != null:
				n.get_parent().remove_child(n)
				n.queue_free()
	if RainbowCat.live != null and is_instance_valid(RainbowCat.live):
		RainbowCat.live.queue_free()
		RainbowCat.live = null
	Save._clear_world_nodes()


## Состояние этого мира — с нуля, общее (биом, где были, сид дома) — как было.
func reset_world_keep_global() -> void:
	var b: String = biome
	var v: PackedStringArray = visited.duplicate()
	var hs: int = home_seed
	var fl: int = flights
	var intro: bool = intro_done
	reset_world()
	biome = b
	visited = v
	home_seed = hs
	flights = fl
	intro_done = intro


## То, что летит с героями: смена и время, чертежи, этап цели, сигнал, счётчики.
func _keep_global() -> Dictionary:
	return {
		"day_number": Game.day_number, "time_of_day": Game.time_of_day,
		"blueprints": Game.blueprints.duplicate(), "objective_stage": Game.objective_stage,
		"signal_sent": Game.signal_sent, "signal_sends": Game.signal_sends,
		"stats_mined": Game.stats_mined, "stats_ore": Game.stats_ore,
		"nights_survived": Game.nights_survived, "stats_crafted": Game.stats_crafted,
		"stats_kills": Game.stats_kills, "stats_deaths": Game.stats_deaths,
		"game_time": Game.game_time, "ninjas_freed": Game.ninjas_freed,
		"guide_latch": Game.guide_latch, "help_hidden": Game.help_hidden,
		"tech": Tech.save_state(),
		"biome": biome, "visited": visited.duplicate(), "home_seed": home_seed, "flights": flights,
		"intro_done": intro_done,
	}


func _restore_global(k: Dictionary) -> void:
	Game.day_number = int(k["day_number"])
	Game.time_of_day = float(k["time_of_day"])
	Game.blueprints = k["blueprints"]
	Game.objective_stage = int(k["objective_stage"])
	Game.signal_sent = bool(k["signal_sent"])
	Game.signal_sends = int(k["signal_sends"])
	Game.stats_mined = int(k["stats_mined"])
	Game.stats_ore = int(k["stats_ore"])
	Game.nights_survived = int(k["nights_survived"])
	Game.stats_crafted = int(k["stats_crafted"])
	Game.stats_kills = int(k["stats_kills"])
	Game.stats_deaths = int(k["stats_deaths"])
	Game.game_time = float(k["game_time"])
	Game.ninjas_freed = int(k["ninjas_freed"])
	Game.guide_latch = int(k["guide_latch"])
	Game.help_hidden = bool(k["help_hidden"])
	Tech.load_state(k["tech"])
	Game._apply_blueprint_flag()
	biome = String(k["biome"])
	visited = k["visited"]
	home_seed = int(k["home_seed"])
	flights = int(k["flights"])
	intro_done = bool(k["intro_done"])
	Game.state = Game.State.PLAYING


## Свой герой — из кабины (котолёт сейчас пропадёт вместе с миром).
func _take_heroes_out() -> void:
	var p = Game.player
	if p != null and is_instance_valid(p) and p.get("house") != null:
		p.call("_leave_house")
	aboard.clear()


## Котолёт садится у лагеря нового мира (площадка рядом с местом высадки).
func _land_rocket() -> void:
	var near: Vector2i = World.world_to_cell(World.spawn_point)
	var pad: Vector2i = find_pad(near)
	if pad.x < 0:
		pad = _force_pad(near + Vector2i(6, 0))
	rocket_cell = pad
	rocket_build = 1.0
	_sync_rocket_node()


## Площадки нет — расчистить: 3 клетки земли и воздух над ними.
func _force_pad(c: Vector2i) -> Vector2i:
	var x: int = clampi(c.x, 4, World.W - 5)
	var ground: int = World.surface[x] if x < World.surface.size() else c.y + 1
	for dx in [-1, 0, 1]:
		World.set_tile(x + dx, ground, IDs.T.STONE)
		for dy in range(1, Rocket.H_TILES + 2):
			if World.get_tile(x + dx, ground - dy) != IDs.T.AIR:
				World.set_tile(x + dx, ground - dy, IDs.T.AIR)
	return Vector2i(x, ground - 1)


## Свой герой — у дверцы котолёта. Прокси встанут сами: позицию шлёт их клиент.
func _place_heroes() -> void:
	var at: Vector2 = rocket.door_pos() + Vector2(0.0, 4.0) if rocket != null else World.spawn_point
	for p in Game.players:
		if p == null or not is_instance_valid(p):
			continue
		if p == Game.player:
			p.global_position = at
			p.vel = Vector2.ZERO
		p.invuln = maxf(float(p.invuln), 3.0)


# ------------------------------------------------------------------ КАРТОЧКА «СЕЙЧАС»

## Шаг котолёта для карточки HUD: {text, have, need, icon, at, title, detail} или {} —
## котолёт ещё не начат (always — показать и «сделай доску склада»).
func card(always: bool = false) -> Dictionary:
	var tb: String = target_biome()
	var title: String = "Котолёт → «%s»" % Biomes.name_of(tb) if tb != "" else "Котолёт"
	if rocket_cell.x >= 0 and rocket != null and is_instance_valid(rocket):
		var door: Vector2 = rocket.door_pos()
		if countdown >= 0.0:
			return {"text": "Отсчёт: %d…" % int(ceil(countdown)), "have": int(COUNTDOWN - ceil(countdown)),
					"need": int(COUNTDOWN), "icon": IDs.I.STORAGE, "at": door, "title": title,
					"detail": "выскочить — отсчёт остановится"}
		var me = Game.player
		var me_in: bool = me != null and is_instance_valid(me) and me.get("house") is Rocket
		if not me_in:
			return {"text": "Садись в котолёт", "have": aboard_n, "need": alive_n, "icon": IDs.I.STORAGE,
					"at": door, "title": title, "detail": "[E] у дверцы"}
		if aboard_n < alive_n:
			return {"text": "Ждём всех на борт", "have": aboard_n, "need": alive_n, "icon": IDs.I.STORAGE,
					"at": door, "title": title, "detail": "ждём: %s" % waiting_for}
		return {"text": "Жми красную кнопку!", "have": aboard_n, "need": alive_n, "icon": IDs.I.STORAGE,
				"at": door, "title": title, "detail": "все на борту"}
	if board_cell.x >= 0:
		var at: Vector2 = World.cell_to_world(board_cell)
		if cargo_ready:
			return {"text": "Построй котолёт у доски", "have": 1, "need": 1, "icon": IDs.I.STORAGE, "at": at,
					"title": title, "detail": "груз собран · [E] у доски склада"}
		return {"text": "Неси груз на склад", "have": cargo_lines_done(), "need": maxi(cargo_need.size(), 1),
				"icon": _missing_icon(), "at": at, "title": title, "detail": cargo_text()}
	if not (always or flights > 0 or biome != Biomes.MEADOW):
		return {}
	var me2 = Game.player
	if me2 != null and is_instance_valid(me2) and me2.inv.count_of(IDs.I.STORAGE) > 0:
		return {"text": "Поставь доску склада", "have": 0, "need": 1, "icon": IDs.I.STORAGE,
				"at": World.cell_to_world(Game.base_mark_cell()), "title": title,
				"detail": "рядом с сундуками базы"}
	return {"text": "Сделай доску склада", "have": 0, "need": 1, "icon": IDs.I.STORAGE, "at": Vector2.INF,
			"title": title, "detail": "6 волокна стебля и 2 медных слитка"}


## Картинка первой несобранной строки груза.
func _missing_icon() -> int:
	for id in cargo_need:
		if int(cargo_have.get(id, 0)) < int(cargo_need[id]):
			return int(id)
	return IDs.I.STORAGE


# ------------------------------------------------------------------ СЕТЬ

func state_dict() -> Dictionary:
	return {"b": biome, "v": Array(visited), "hs": home_seed, "t": target, "bc": board_cell,
			"need": cargo_need, "have": cargo_have, "ready": cargo_ready, "rc": rocket_cell,
			"rb": snappedf(rocket_build, 0.05), "cd": snappedf(countdown, 0.25), "fl": flight >= 0.0,
			"ab": aboard_n, "al": alive_n, "wait": waiting_for, "vd": village_done, "fn": flights}


## Клиент: состояние хоста.
func _on_rocket(sender: int, payload: PackedByteArray) -> void:
	if not Net.is_client() or sender != 1:
		return
	var d: Dictionary = NetCodec.decode_rocket(payload)
	if d.is_empty():
		return
	apply_state(d)


func apply_state(d: Dictionary) -> void:
	visited = PackedStringArray(d.get("v", [biome]))
	home_seed = int(d.get("hs", home_seed))
	target = String(d.get("t", ""))
	board_cell = d.get("bc", Vector2i(-1, -1))
	cargo_need = MachineBase.load_counts(d.get("need", {}))
	cargo_have = {}
	var hv = d.get("have", {})
	if hv is Dictionary:
		for k in hv:
			cargo_have[int(k)] = int(hv[k])
	cargo_ready = bool(d.get("ready", false))
	var rc: Vector2i = d.get("rc", Vector2i(-1, -1))
	if rc != rocket_cell:
		rocket_cell = rc
		_sync_rocket_node()
	rocket_build = maxf(rocket_build, float(d.get("rb", 0.0))) if rc.x >= 0 else 0.0
	var cd: float = float(d.get("cd", -1.0))
	if cd < 0.0 or absf(cd - countdown) > 0.6:
		countdown = cd
	var fl: bool = bool(d.get("fl", false))
	if fl and flight < 0.0:
		flight = 0.0
		countdown = -1.0
	aboard_n = int(d.get("ab", 0))
	alive_n = int(d.get("al", 1))
	waiting_for = String(d.get("wait", ""))
	village_done = int(d.get("vd", 0))
	flights = int(d.get("fn", flights))
	changed.emit()


## Клиент: хост улетел в новый мир — строим его по сиду и биому, просим снимок.
func _on_travel(sender: int, payload: PackedByteArray) -> void:
	if not Net.is_client() or sender != 1:
		return
	var d: Dictionary = NetCodec.decode_travel(payload)
	if d.is_empty():
		return
	var to: String = String(d["biome"])
	var sd: int = int(d["seed"])
	var fl_keep: float = flight
	_take_heroes_out()
	Save.close_windows()
	var keep: Dictionary = _keep_global()
	_clear_live_world()
	World.biome = to
	Game.reset_run()
	Threat.reset()
	Threat.set_process(false)
	if World.tilemap:
		World.tilemap.clear()
	World.generate(sd)
	_restore_global(keep)
	biome = to
	if not visited.has(to):
		visited.append(to)
	reset_world_keep_global()
	flight = maxf(fl_keep, SWAP_AT)
	Net.session["seed"] = sd
	Net.session["biome"] = to
	_await_snapshot = true
	if Game.net_world != null:
		Game.net_world.request_snapshot()
		if not Game.net_world.snapshot_applied.is_connected(_on_snapshot_after_travel):
			Game.net_world.snapshot_applied.connect(_on_snapshot_after_travel, CONNECT_ONE_SHOT)
	print("КОТОЛЁТ (клиент): → %s, сид %d" % [to, sd])


func _on_snapshot_after_travel() -> void:
	_await_snapshot = false
	var p = Game.player
	if p != null and is_instance_valid(p) and rocket != null and is_instance_valid(rocket):
		p.global_position = rocket.door_pos() + Vector2(0.0, 4.0)
		p.vel = Vector2.ZERO


## Хост: команда клиента (InvOp.VOYAGE). Итог — строка ответа.
func net_cmd(hero, act: int, arg: int) -> String:
	match act:
		Act.BOARD_ON:
			set_aboard(hero, true)
			return ""
		Act.BOARD_OFF:
			set_aboard(hero, false)
			return ""
		Act.LAUNCH:
			return request_launch(hero)
		Act.BUILD:
			return build_rocket(hero)
		Act.TARGET:
			if arg >= 0 and arg < Biomes.ORDER.size():
				return pick_target(hero, Biomes.ORDER[arg])
	return ""


## Клиент: команда хосту; ответ (почему нельзя) — уведомлением.
func _send_cmd(act: int, arg: int) -> void:
	if not Net.is_client():
		return
	InvOps.send(NetCodec.InvOp.VOYAGE, {"act": act, "arg": arg}, func(_ok: bool, why: String) -> void:
		if why != "":
			Game.notify(why, Color(1.0, 0.85, 0.55)))


func _team_say(text: String, color: Color) -> void:
	if Net.is_host():
		NetCoop.team_notify(text, color)
	else:
		Game.notify(text, color)


# ------------------------------------------------------------------ СОХРАНЕНИЕ

func save_state() -> Dictionary:
	return {"biome": biome, "visited": Array(visited), "home_seed": home_seed, "flights": flights,
			"intro_done": intro_done, "target": target, "rocket_cell": rocket_cell, "rocket_build": rocket_build}


func load_state(d: Dictionary) -> void:
	reset_world()
	if d.is_empty():
		biome = World.biome
		visited = PackedStringArray([biome])
		home_seed = World.world_seed
		return
	biome = String(d.get("biome", World.biome))
	visited = PackedStringArray(d.get("visited", [biome]))
	if not visited.has(biome):
		visited.append(biome)
	home_seed = int(d.get("home_seed", World.world_seed))
	flights = int(d.get("flights", 0))
	intro_done = bool(d.get("intro_done", false))
	target = String(d.get("target", ""))
	rocket_cell = d.get("rocket_cell", Vector2i(-1, -1))
	rocket_build = float(d.get("rocket_build", 1.0))
	_sync_rocket_node()
	_tick_t = 0.0
	changed.emit()
