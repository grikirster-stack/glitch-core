extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_light_threads и mp_light_threads_off: нитки света за лепестки — по сети (ADR-018 § 4.9, #942).
##
## Рюкзак героя считает хост, а нашивка лежит в профиле клиента. Клиент жмёт правой кнопкой с
## лепестками в лапе — хост списывает лепестки и личным событием говорит клиенту, что нитка
## вшита: тот пишет её в свой профиль. В списке игроков хост поднимает бит нитки — остальные
## видят свечение без перезахода.
##
## mp_light_threads — хост и два клиента, у каждого своя нашивка:
##  * клиент 1 входит уже с жёлтой ниткой (флаг --light): она в приветствии, в списке игроков,
##    на его прокси у хоста и на марионетке у клиента 0 — жёлтые клетки светятся;
##  * клиент 0 с четырьмя красными лепестками: хост говорит, сколько нужно и сколько есть;
##  * с семью: первое нажатие спрашивает, второе вшивает — у хоста шесть лепестков потрачены,
##    у клиента нитка в профиле и свой герой светится, у клиента 1 марионетка засветилась без
##    перезахода; двойник в маске товарища светится так же;
##  * третье нажатие — «уже есть», лепесток цел;
##  * хост вшивает зелёную нитку сам — оба клиента видят свечение на его марионетке.
##
## mp_light_threads_off — хозяин игры рисунки выключил. Нитка всё равно вшивается и остаётся в
## профиле клиента; хост помнит её (второй раз не вошьёт), а в списке игроков её нет.

const HOST_ART: String = "bbbbbbbb000000007777777700000000bbbbbbbb0000000077777777"
const ARTS: Array = ["04400440414444444444444404444440004444000004400000000000",
		"00066000000660006666666606666660006666000660066066000066"]
const NICKS: Array = ["Аня", "Борис"]
## Нитка, с которой клиент 1 входит в игру: жёлтая (номер 3).
const YELLOW: int = 3
const WAIT: float = 8.0
const BARS: Array[String] = ["plan", "short", "sewn", "seen", "again", "host", "done"]


func client_args(i: int) -> PackedStringArray:
	var args: PackedStringArray = PackedStringArray(["--nick=" + String(NICKS[i]), "--chest=" + String(ARTS[i])])
	if i == 1:
		args.append("--light=%d" % Atelier.light_bit(YELLOW))
	return args


func _off() -> bool:
	return mp_name == "mp_light_threads_off"


func _skip(bars: Array) -> void:
	for b in bars:
		await barrier(String(b))


## Свечение полосок цвета color в рисунке героя: Atelier.Glow, −1 — таких полосок нет.
func _glow(p: Player, color: int) -> int:
	if p == null:
		return -1
	for run in p._chest_runs:
		if int(run[3]) == color:
			return int(run[4])
	return -1


func _light_of(uid: int) -> int:
	var id: int = peer_of_uid(uid)
	return int(Net.peers[id].get("light", -1)) if Net.peers.has(id) else -1


## Свой герой: лепестки item в лапу и правая кнопка. Курсор — далеко над героем: нитке клетка
## не нужна, а у лагеря под курсором не окажется постройки.
func _press(item: int) -> void:
	for k in player.inv.hotbar_size:
		if int(player.inv.slots[k].id) == item and not player.inv.slots[k].is_empty():
			player.inv.selected = k
	aim(player.global_position + Vector2(0.0, -Player.REACH * 3.0))
	await wait(0.3)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.2)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.4)


func _empty(p: Player) -> void:
	for s in p.inv.slots:
		s.take(s.count)
	p.inv.changed.emit()


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	ok("хост + %d клиент(а) вошли" % clients, await wait_players(1 + clients, 45.0))
	ok("прокси клиентов с вводом", await wait_proxies(clients, 10.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	var p1: Player = hero_of(1) if clients > 1 else null
	if p0 == null or (clients > 1 and p1 == null):
		ok("прокси клиентов есть", false)
		await _skip(BARS)
		finish()
		return
	Game.time_of_day = 0.3
	Atelier.write_light(0)
	for h in ([p0, p1] if p1 != null else [p0]):
		h.invuln = 1.0e9
		_empty(h)
	_empty(player)
	player.invuln = 1.0e9
	var id0: int = peer_of_uid(client_uid(0))
	if not _off():
		ok("хост: жёлтая нитка клиента 1 пришла в приветствии — в списке игроков и на его прокси, жёлтое светится",
				_light_of(client_uid(1)) == Atelier.light_bit(YELLOW) and p1.threads == Atelier.light_bit(YELLOW)
				and p1.chest_light == Atelier.light_bit(YELLOW) and _glow(p1, 6) == Atelier.Glow.LIT,
				"в списке %d, у прокси %d" % [_light_of(client_uid(1)), p1.threads])
		ok("хост: у клиента 0 и у хоста ниток нет — рисунки не светятся", _light_of(client_uid(0)) == 0 and p0.threads == 0
				and _glow(p0, 4) == Atelier.Glow.NONE and int(Net.peers[1].get("light", -1)) == 0
				and _glow(player, 7) == Atelier.Glow.NONE)
	p0.inv.add(IDs.I.PETAL_R, 4)
	p0.inv.changed.emit()
	await barrier("plan")

	# --- 1. Четырёх лепестков мало.
	await barrier("short", -1, 40.0)
	ok("хост: четырёх лепестков мало — у героя клиента 0 всё на месте", p0.inv.count_of(IDs.I.PETAL_R) == 4
			and p0.threads == 0 and p0.threads_sewn == 0, "лепестков %d" % p0.inv.count_of(IDs.I.PETAL_R))
	p0.inv.add(IDs.I.PETAL_R, 3)
	p0.inv.changed.emit()

	# --- 2. Семь лепестков: спросили и вшили.
	await barrier("sewn", -1, 60.0)
	ok("хост: шесть лепестков героя клиента 0 потрачены, нитка записана за ним", p0.inv.count_of(IDs.I.PETAL_R) == 1
			and Atelier.light_has(p0.threads, 1) and p0.threads_sewn == 1,
			"лепестков %d, ниток %d" % [p0.inv.count_of(IDs.I.PETAL_R), p0.threads])
	ok("хост: в свой профиль нитку клиента не записал", Atelier.read_light() == 0)
	if _off():
		ok("хост: рисунки выключены — нитку игрока хост помнит, а в списке игроков её нет",
				int(Net.peers[id0].get("threads", 0)) == 1 and int(Net.peers[id0].get("light", -1)) == 0
				and p0.chest.is_empty() and p0.chest_light == 0)
	else:
		ok("хост: нитка — в списке игроков, рисунок на прокси светится без перезахода: красное — да, белое — нет",
				_light_of(client_uid(0)) == 1 and p0.chest_light == 1 and _glow(p0, 4) == Atelier.Glow.LIT
				and _glow(p0, 1) == Atelier.Glow.NONE, "в списке %d, на прокси %d" % [_light_of(client_uid(0)), p0.chest_light])
	await barrier("seen", -1, 40.0)

	# --- 3. Та же нитка второй раз.
	await barrier("again", -1, 40.0)
	ok("хост: вторая попытка ничего не взяла — лепесток цел", p0.inv.count_of(IDs.I.PETAL_R) == 1 and p0.threads_sewn == 1)

	# --- 4. Хост вшивает сам.
	if not _off():
		player.inv.add(IDs.I.PETAL_G, 6)
		UI.hud.clear_notes()
		await _press(IDs.I.PETAL_G)
		var asked: bool = note_has("Вшить в нашивку зелёную нитку света")
		await _press(IDs.I.PETAL_G)
		ok("хост вшил зелёную нитку сам: лепестки потрачены, нитка в его профиле и в списке игроков, салатовое светится",
				asked and player.inv.count_of(IDs.I.PETAL_G) == 0 and Atelier.read_light() == Atelier.light_bit(2)
				and int(Net.peers[1].get("light", 0)) == Atelier.light_bit(2) and player.chest_light == Atelier.light_bit(2)
				and _glow(player, 7) == Atelier.Glow.LIT and _glow(player, 11) == Atelier.Glow.NONE
				and note_has("Зелёная нитка света — твоя!"),
				"лепестков %d, в профиле %d, в списке %d" % [player.inv.count_of(IDs.I.PETAL_G), Atelier.read_light(),
				int(Net.peers[1].get("light", 0))])
	await barrier("host", -1, 40.0)
	await barrier("done", -1, 40.0)
	# Профиль процесса хоста — один на все сценарии прогона: нитку за собой убираем.
	Atelier.write_light(0)
	Net.local_profile["light"] = 0
	clear_input()
	finish()


# ------------------------------------------------------------------ КЛИЕНТЫ

func run_client(i: int) -> void:
	await barrier("in")
	var other: int = 1 - i
	var mate: Player = null
	if not _off():
		ok("c%d: марионетки хоста и товарища на месте" % i, await wait_puppets([other], WAIT)
				and await wait_until(func() -> bool: return np().heroes.has(1), WAIT))
		mate = hero_of(other)
		if i == 1:
			ok("c1: вошёл с жёлтой ниткой — свой герой светится жёлтым, нитка в списке игроков",
					player.threads == Atelier.light_bit(YELLOW) and player.chest_light == Atelier.light_bit(YELLOW)
					and _glow(player, 6) == Atelier.Glow.LIT and _light_of(client_uid(1)) == Atelier.light_bit(YELLOW),
					"ниток %d, в списке %d" % [player.threads, _light_of(client_uid(1))])
		else:
			ok("c0: марионетка товарища с жёлтой ниткой светится с первого списка игроков", mate != null
					and mate.chest_light == Atelier.light_bit(YELLOW) and _glow(mate, 6) == Atelier.Glow.LIT
					and player.chest_light == 0 and _glow(player, 4) == Atelier.Glow.NONE)
	await barrier("plan", -1, 40.0)
	UI.hud.clear_notes()

	# --- 1. Четырёх лепестков мало.
	if i == 0:
		ok("c0: четыре красных лепестка пришли в рюкзак", await wait_until(func() -> bool:
			return player.inv.count_of(IDs.I.PETAL_R) == 4, WAIT))
		await _press(IDs.I.PETAL_R)
		ok("c0: хост сказал, сколько лепестков нужно и сколько есть; в профиле ниток нет", await wait_until(func() -> bool:
			return note_has("На красную нитку света нужно 6 красных лепестков, а у тебя 4"), WAIT)
				and Atelier.read_light() == 0 and player.inv.count_of(IDs.I.PETAL_R) == 4)
	await barrier("short", -1, 40.0)

	# --- 2. Семь лепестков: спросили и вшили.
	if i == 0:
		ok("c0: лепестков стало семь", await wait_until(func() -> bool: return player.inv.count_of(IDs.I.PETAL_R) == 7, WAIT))
		ok("c0: плашка зовёт вшить нитку", await wait_until(func() -> bool:
			return UI.hud.hint_text == "ПКМ — вшить красную нитку света (6 лепестков)", WAIT), "«%s»" % UI.hud.hint_text)
		UI.hud.clear_notes()
		await _press(IDs.I.PETAL_R)
		ok("c0: первое нажатие — вопрос, лепестки целы", await wait_until(func() -> bool:
			return note_has("Вшить в нашивку красную нитку света? Уйдут 6 красных лепестков"), WAIT)
				and player.inv.count_of(IDs.I.PETAL_R) == 7 and Atelier.read_light() == 0)
		await _press(IDs.I.PETAL_R)
		ok("c0: второе нажатие — нитка в своём профиле, и об этом сказано", await wait_until(func() -> bool:
			return Atelier.read_light() == 1 and note_has("Красная нитка света — твоя!"), WAIT),
				"в профиле %d" % Atelier.read_light())
		ok("c0: шесть лепестков ушли из рюкзака", await wait_until(func() -> bool:
			return player.inv.count_of(IDs.I.PETAL_R) == 1, WAIT), "лепестков %d" % player.inv.count_of(IDs.I.PETAL_R))
		if _off():
			ok("c0: рисунков в этой игре нет — на герое пусто, а нитка в профиле остаётся", player.chest.is_empty()
					and player.chest_light == 0 and player.threads == 1 and int(Net.local_profile.get("light", 0)) == 1
					and int(Net.peers[Net.my_id()].get("light", -1)) == 0)
		else:
			ok("c0: свой герой светится: красное — да, белое — нет; нитка в списке игроков", await wait_until(func() -> bool:
				return _light_of(client_uid(0)) == 1, WAIT) and player.chest_light == 1 and player.threads == 1
					and _glow(player, 4) == Atelier.Glow.LIT and _glow(player, 1) == Atelier.Glow.NONE
					and int(Net.local_profile.get("light", 0)) == 1)
	await barrier("sewn", -1, 60.0)
	if i == 1 and not _off():
		ok("c1: рисунок товарища засветился без перезахода", await wait_until(func() -> bool:
			return mate != null and mate.chest_light == 1 and _glow(mate, 4) == Atelier.Glow.LIT, WAIT)
				and _light_of(client_uid(0)) == 1 and _glow(mate, 1) == Atelier.Glow.NONE,
				"в списке %d" % _light_of(client_uid(0)))
		# Двойник в маске товарища: рисунок — как у него, со свечением.
		var ph: Phantom = Phantom.new()
		ph.kind = "doppel"
		ph.net_apply_mask(String(NICKS[0]), mate.look if mate != null else 0)
		var stitch: Array = ph._mask_stitch()
		ok("c1: двойник в маске «Аня» светится так же, как она", mate != null and stitch == mate._chest_runs
				and not stitch.is_empty() and int(stitch[0][4]) == Atelier.Glow.LIT)
		ph.free()
		ok("c1: своя жёлтая нитка на месте — чужая её не затёрла", player.chest_light == Atelier.light_bit(YELLOW)
				and Atelier.read_light() == 0)
	await barrier("seen", -1, 40.0)

	# --- 3. Та же нитка второй раз.
	if i == 0:
		UI.hud.clear_notes()
		await _press(IDs.I.PETAL_R)
		ok("c0: та же нитка второй раз — «уже есть», лепесток цел", await wait_until(func() -> bool:
			return note_has("Красная нитка света у тебя уже есть"), WAIT) and player.inv.count_of(IDs.I.PETAL_R) == 1)
	await barrier("again", -1, 40.0)

	# --- 4. Нитка хоста.
	await barrier("host", -1, 40.0)
	if not _off():
		ok("c%d: хост вшил зелёную нитку — салатовое на его марионетке светится" % i, await wait_until(func() -> bool:
			var hp: Player = np().heroes.get(1) as Player
			return hp != null and hp.chest_light == Atelier.light_bit(2) and _glow(hp, 7) == Atelier.Glow.LIT, WAIT)
				and int(Net.peers[1].get("light", 0)) == Atelier.light_bit(2))
	await barrier("done", -1, 40.0)
	clear_input()
	finish()
