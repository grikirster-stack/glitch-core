extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_atelier и mp_atelier_off (docs/adr/0010-atelier.md, этап А2): рисунок из ателье по сети.
##
## Рисунок уходит хосту в приветствии и раздаётся всем в списке игроков. У хоста он — из
## профиля для сети (реестр "chest"), у клиентов — флагом --chest.
##
## mp_atelier — игра рисунки раздаёт. Хост и два клиента, у каждого свой рисунок:
##  * список игроков у всех несёт три рисунка — те, что вышили хозяева;
##  * и их блестящие нитки (ADR-010, А3б; #1340): у хоста сапфировая (реестр "shine"), у клиента 0
##    рубиновая (флаг --shine), у клиента 1 — никакой; на героях блестит только их цвет;
##  * и наряд работникам (ADR-010, А4; #1350): у хоста сердечко (реестр "crew"), у клиента 0
##    звезда (флаг --crew), у клиента 1 — никакого; работники каждого хозяина у всех троих носят
##    его наряд на фартуках — хост узнаёт хозяина по uid, клиент по метке хозяина otag; со
##    скрытыми рисунками чужие фартуки простые, свои — нет;
##  * и шапки (ADR-010, А4, § 7д): у хоста корона (реестр "hat"), у клиента 0 бантик (флаг --hat), у
##    клиента 1 — никакой; на прокси, марионетках и своих героях — шапки хозяев;
##  * прокси на хосте и марионетки у клиентов носят рисунки своих хозяев, свой герой — свой;
##  * «Рисунки других котиков: скрыты» у хоста и у клиента 1 прячет чужие рисунки только на
##    их экранах, свой рисунок на месте; вернули — рисунки вернулись без перезахода;
##  * двойник в маске товарища носит его рисунок — и у хоста (маска — сам герой), и у
##    клиента (товарища находят по нику); со скрытыми рисунками и на двойнике пусто.
##
## mp_atelier_off — хозяин игры рисунки выключил (реестр "patterns": false; у сервера это
## флаг --patterns=off). Клиент узнаёт об этом из приветствия; рисунков нет ни в списке
## игроков, ни на прокси, ни на марионетках, ни на своих героях; блестящих ниток и шапок в списке
## тоже нет; клиенту сказано словами.

const HOST_ART: String = "bbbbbbbb000000007777777700000000bbbbbbbb0000000077777777"
const ARTS: Array = ["04400440414444444444444404444440004444000004400000000000",
		"00066000000660006666666606666660006666000660066066000066"]
const NICKS: Array = ["Аня", "Борис"]
## Шапки (ADR-010, А4): у хоста корона (реестр "hat"), у Ани бантик (флаг --hat), у Бориса никакой.
const HOST_HAT: String = "60066006660660666666666666466466"
const HATS: Array = ["dd0000ddddd44dddddd44ddddd0000dd", ""]
## Блестящие нитки: у хоста сапфировая (синий его рисунка блестит, салатовый — нет), у Ани
## рубиновая (красный блестит, белый — нет), у Бориса — никакой. Хосту — из реестра "shine".
const SAPPHIRE: int = 5
const RUBY: int = 3
const WAIT: float = 6.0


func client_args(i: int) -> PackedStringArray:
	var args: PackedStringArray = PackedStringArray(["--nick=" + String(NICKS[i]), "--chest=" + String(ARTS[i])])
	if i == 0:
		args.append("--shine=%d" % Atelier.shine_bit(RUBY))
		args.append("--crew=" + String(ARTS[1]))
		args.append("--hat=" + String(HATS[0]))
	return args


## Шапка игрока с этим uid в списке игроков ("?" — игрока нет).
func _listed_hat(uid: int) -> String:
	var id: int = peer_of_uid(uid)
	return String(Net.peers[id].get("hat", "")) if Net.peers.has(id) else "?"


## Герой в шапке code ("" — без шапки): клетки и полоски для рисования.
func _hatted(p: Player, code: String) -> bool:
	if p == null:
		return false
	if code == "":
		return p.hat.is_empty() and p._hat_runs.is_empty()
	return p.hat == Atelier.decode_hat(code) and not p._hat_runs.is_empty()


## Полоски наряда работникам хозяина с рисунком code (по нему узнаём, чей он): хост — сердечко с
## сапфировой ниткой, клиент 0 — звезда с рубиновой, клиент 1 — без наряда.
func _crew_runs_of(code: String) -> Array:
	if code == HOST_ART:
		return Atelier.runs(_cells(String(ARTS[0])), 0, Atelier.shine_bit(SAPPHIRE))
	if code == String(ARTS[0]):
		return Atelier.runs(_cells(String(ARTS[1])), 0, Atelier.shine_bit(RUBY))
	return []


## Блестящие нитки хозяина рисунка code (по рисунку узнаём, чей он).
func _shine_of(code: String) -> int:
	if code == HOST_ART:
		return Atelier.shine_bit(SAPPHIRE)
	return Atelier.shine_bit(RUBY) if code == String(ARTS[0]) else 0


## Блестящие нитки игрока с этим uid в списке игроков (−1 — игрока нет).
func _shine_listed(uid: int) -> int:
	var id: int = peer_of_uid(uid)
	return int(Net.peers[id].get("shine", -1)) if Net.peers.has(id) else -1


## Наряд работникам игрока с этим uid в списке игроков ("?" — игрока нет).
func _listed_crew(uid: int) -> String:
	var id: int = peer_of_uid(uid)
	return String(Net.peers[id].get("crew", "")) if Net.peers.has(id) else "?"


## Блестящая нитка полосок цвета color в рисунке героя (последнее поле полоски): −1 — таких нет.
func _shiny(p: Player, color: int) -> int:
	if p == null:
		return -1
	for run in p._chest_runs:
		if int(run[3]) == color:
			return int(run[5])
	return -1


func _off() -> bool:
	return mp_name == "mp_atelier_off"


func _cells(code: String) -> PackedByteArray:
	return Atelier.decode(code)


## Рисунок игрока с этим uid в списке игроков ("?" — игрока нет).
func _listed(uid: int) -> String:
	var id: int = peer_of_uid(uid)
	return String(Net.peers[id].get("chest", "")) if Net.peers.has(id) else "?"


## Герой носит рисунок code — с блестящими нитками его хозяина.
func _wears(p: Player, code: String) -> bool:
	return (p != null and p.chest == _cells(code) and p.chest_shine == _shine_of(code)
			and p._chest_runs == Atelier.runs(_cells(code), 0, _shine_of(code)))


func _bare(p: Player) -> bool:
	return p != null and p.chest.is_empty() and p._chest_runs.is_empty()


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	ok("хост + %d клиент(а) вошли" % clients, await wait_players(1 + clients, 45.0))
	ok("прокси клиентов с вводом", await wait_proxies(clients, 10.0))
	await barrier("in")
	if _off():
		await _host_off()
	else:
		await _host_on()
	await barrier("done")
	finish()


func _host_on() -> void:
	var p0: Player = hero_of(0)
	var p1: Player = hero_of(1)
	ok("хост: игра рисунки раздаёт", Net.patterns_on() and bool(Net.session.get("patterns", false)))
	ok("хост: в списке игроков — три рисунка, каждый от своего хозяина",
			String(Net.peers[1].get("chest", "")) == HOST_ART and _listed(client_uid(0)) == String(ARTS[0])
			and _listed(client_uid(1)) == String(ARTS[1]),
			"хост %s…, c0 %s…, c1 %s…" % [String(Net.peers[1].get("chest", "")).left(8), _listed(client_uid(0)).left(8),
			_listed(client_uid(1)).left(8)])
	ok("хост: прокси носят рисунки своих хозяев, свой герой — свой", _wears(p0, String(ARTS[0]))
			and _wears(p1, String(ARTS[1])) and _wears(player, HOST_ART))
	ok("хост: блестящие нитки — в списке игроков от хозяев: у хоста сапфировая, у Ани рубиновая, у Бориса нет",
			int(Net.peers[1].get("shine", -1)) == Atelier.shine_bit(SAPPHIRE) and _shine_listed(client_uid(0)) == Atelier.shine_bit(RUBY)
			and _shine_listed(client_uid(1)) == 0,
			"хост %d, Аня %d, Борис %d" % [int(Net.peers[1].get("shine", -1)), _shine_listed(client_uid(0)), _shine_listed(client_uid(1))])
	ok("хост: блестит только цвет нитки — у Ани красный, а не белый; у хоста синий, а не салатовый; у Бориса ничего",
			_shiny(p0, 4) == RUBY and _shiny(p0, 1) == 0 and _shiny(player, 11) == SAPPHIRE and _shiny(player, 7) == 0
			and _shiny(p1, 6) == 0)
	ok("хост: шапки — в списке игроков от хозяев: у хоста корона, у Ани бантик, у Бориса нет; на героях — они же",
			String(Net.peers[1].get("hat", "")) == HOST_HAT and _listed_hat(client_uid(0)) == String(HATS[0])
			and _listed_hat(client_uid(1)) == "" and _hatted(player, HOST_HAT) and _hatted(p0, String(HATS[0])) and _hatted(p1, ""),
			"хост «%s», Аня «%s»" % [String(Net.peers[1].get("hat", "")).left(8), _listed_hat(client_uid(0)).left(8)])
	var host_uid: int = int(Net.local_profile.get("uid", 0))
	ok("хост: наряд работникам — в списке игроков от хозяев, с меткой хозяина: у хоста сердечко, у Ани звезда, у Бориса нет",
			String(Net.peers[1].get("crew", "")) == String(ARTS[0]) and _listed_crew(client_uid(0)) == String(ARTS[1])
			and _listed_crew(client_uid(1)) == "" and int(Net.peers[peer_of_uid(client_uid(0))].get("otag", -1)) == Net.owner_tag(client_uid(0)),
			"хост «%s…», Аня «%s…»" % [String(Net.peers[1].get("crew", "")).left(8), _listed_crew(client_uid(0)).left(8)])
	ok("хост: работники хоста — в сердечке, работники Ани — в звезде, у Бориса фартуки простые",
			Workers.crew_of({"owner_uid": host_uid}) == _crew_runs_of(HOST_ART)
			and Workers.crew_of({"owner_uid": client_uid(0)}) == _crew_runs_of(String(ARTS[0]))
			and Workers.crew_of({"owner_uid": client_uid(1)}).is_empty() and not _crew_runs_of(HOST_ART).is_empty())
	# Двойник в маске товарища: рисунок — как у него.
	var doppel: Node = spawn_phantom_at(player.global_position + Vector2(160.0, 0.0), "doppel")
	var masked: bool = false
	if doppel != null and p0 != null:
		# Двойник стоит: жертву и маску сам не выбирает — маску даёт сценарий.
		doppel.set_physics_process(false)
		doppel._net_set_mask(p0)
		doppel.queue_redraw()
		await wait(0.2)   # пара кадров рисования в маске
		masked = doppel.nick == "Аня" and doppel._mask_stitch() == p0._chest_runs and not p0._chest_runs.is_empty()
	ok("хост: двойник в маске Ани носит её рисунок", masked)
	# «Рисунки других котиков: скрыты» — только на этом экране.
	np().set_show_patterns(false)
	ok("хост скрыл чужие рисунки — у работников Ани фартуки простые, у своих наряд на месте",
			Workers.crew_of({"owner_uid": client_uid(0)}).is_empty()
			and Workers.crew_of({"owner_uid": int(Net.local_profile.get("uid", 0))}) == _crew_runs_of(HOST_ART))
	var hidden: bool = _bare(p0) and _bare(p1) and _wears(player, HOST_ART) and _hatted(p0, "") and _hatted(player, HOST_HAT)
	var bare_mask: bool = doppel != null and (doppel._mask_stitch() as Array).is_empty()
	ok("хост скрыл чужие рисунки: прокси без рисунков и шапок, свой рисунок и шапка на месте, на двойнике пусто", hidden and bare_mask)
	ok("хост скрыл у себя — список игроков прежний: клиентам рисунки идут",
			_listed(client_uid(0)) == String(ARTS[0]) and _listed(client_uid(1)) == String(ARTS[1]))
	np().set_show_patterns(true)
	ok("хост вернул — рисунки и шапки на прокси без перезахода", _wears(p0, String(ARTS[0])) and _wears(p1, String(ARTS[1]))
			and _hatted(p0, String(HATS[0])))
	if doppel != null:
		doppel.queue_free()
	await barrier("seen", -1, 20.0)


func _host_off() -> void:
	var p0: Player = hero_of(0)
	ok("хост: игра рисунки не раздаёт", not Net.patterns_on())
	ok("хост: в списке игроков рисунков нет — ни своего, ни присланного клиентом",
			String(Net.peers[1].get("chest", "?")) == "" and _listed(client_uid(0)) == "",
			"хост «%s», c0 «%s»" % [String(Net.peers[1].get("chest", "?")), _listed(client_uid(0))])
	ok("хост: прокси и свой герой — без рисунков и шапок", _bare(p0) and _bare(player) and _hatted(p0, "") and _hatted(player, "")
			and String(Net.peers[1].get("hat", "?")) == "" and _listed_hat(client_uid(0)) == "")
	ok("хост: блестящих ниток в списке игроков нет — ни своих, ни присланных клиентом",
			int(Net.peers[1].get("shine", -1)) == 0 and _shine_listed(client_uid(0)) == 0 and p0.chest_shine == 0,
			"хост %d, c0 %d" % [int(Net.peers[1].get("shine", -1)), _shine_listed(client_uid(0))])
	ok("хост: нарядов работникам нет — ни в списке игроков, ни на фартуках, ни своих, ни клиента",
			String(Net.peers[1].get("crew", "?")) == "" and _listed_crew(client_uid(0)) == ""
			and Workers.crew_of({"owner_uid": client_uid(0)}).is_empty()
			and Workers.crew_of({"owner_uid": int(Net.local_profile.get("uid", 0))}).is_empty())
	await barrier("seen", -1, 20.0)


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(i: int) -> void:
	await barrier("in")
	if _off():
		await _client_off(i)
	else:
		await _client_on(i)
	await barrier("done")
	finish()


func _client_on(i: int) -> void:
	var other: int = 1 - i
	ok("c%d: из приветствия — игра рисунки раздаёт" % i, Net.patterns_on() and bool(Net.session.get("patterns", false)))
	ok("c%d: марионетки хоста и товарища на месте" % i, await wait_puppets([other], WAIT)
			and await wait_until(func() -> bool: return np().heroes.has(1), WAIT))
	var host_puppet: Player = np().heroes.get(1) as Player
	var mate: Player = hero_of(other)
	ok("c%d: в списке игроков — три рисунка" % i, String(Net.peers[1].get("chest", "")) == HOST_ART
			and String(Net.peers[Net.my_id()].get("chest", "")) == String(ARTS[i])
			and _listed(client_uid(other)) == String(ARTS[other]),
			"хост %s…, свой %s…, товарищ %s…" % [String(Net.peers[1].get("chest", "")).left(8),
			String(Net.peers[Net.my_id()].get("chest", "")).left(8), _listed(client_uid(other)).left(8)])
	ok("c%d: свой герой носит свой рисунок" % i, _wears(player, String(ARTS[i])))
	ok("c%d: марионетки носят рисунки хоста и товарища" % i, _wears(host_puppet, HOST_ART)
			and _wears(mate, String(ARTS[other])))
	ok("c%d: шапки — в списке игроков и на героях: у хоста корона, у Ани бантик, у Бориса нет" % i,
			String(Net.peers[1].get("hat", "")) == HOST_HAT and String(Net.peers[Net.my_id()].get("hat", "?")) == String(HATS[i])
			and _listed_hat(client_uid(other)) == String(HATS[other]) and _hatted(host_puppet, HOST_HAT)
			and _hatted(player, String(HATS[i])) and _hatted(mate, String(HATS[other])))
	ok("c%d: блестящие нитки в списке игроков — от хозяев; у хоста блестит синий, у Ани красный" % i,
			int(Net.peers[1].get("shine", -1)) == Atelier.shine_bit(SAPPHIRE)
			and int(Net.peers[Net.my_id()].get("shine", -1)) == _shine_of(String(ARTS[i]))
			and _shine_listed(client_uid(other)) == _shine_of(String(ARTS[other]))
			and _shiny(host_puppet, 11) == SAPPHIRE and _shiny(host_puppet, 7) == 0
			and _shiny(player if i == 0 else mate, 4) == RUBY,
			"хост %d, свой %d, товарищ %d" % [int(Net.peers[1].get("shine", -1)), int(Net.peers[Net.my_id()].get("shine", -1)),
			_shine_listed(client_uid(other))])
	# Работники: хозяина клиент узнаёт по метке otag из списка — uid чужих ему не приходят.
	var host_tag: int = int(Net.peers[1].get("otag", -1))
	ok("c%d: работники хоста — в сердечке, Ани — в звезде, Бориса — в простых фартуках" % i,
			Workers.crew_of({"owner_uid": host_tag}) == _crew_runs_of(HOST_ART)
			and Workers.crew_of({"owner_uid": Net.owner_tag(client_uid(0))}) == _crew_runs_of(String(ARTS[0]))
			and Workers.crew_of({"owner_uid": Net.owner_tag(client_uid(1))}).is_empty() and host_tag >= 0,
			"метка хоста %d" % host_tag)
	# Двойник в маске товарища: на клиенте хозяина маски находят по нику.
	var ph: Phantom = Phantom.new()
	ph.kind = "doppel"
	ph.net_apply_mask(String(NICKS[other]), mate.look if mate != null else 0)
	var same: bool = mate != null and ph._mask_stitch() == mate._chest_runs and not mate._chest_runs.is_empty()
	ok("c%d: двойник в маске «%s» носит рисунок товарища" % [i, NICKS[other]], same)
	if i == 1:
		np().set_show_patterns(false)
		ok("c1 скрыл чужие рисунки: марионетки без рисунков и шапок, свой на месте, на двойнике пусто",
				_bare(host_puppet) and _bare(mate) and _wears(player, String(ARTS[1])) and _hatted(host_puppet, "")
				and _hatted(mate, "") and (ph._mask_stitch() as Array).is_empty())
		np().set_show_patterns(true)
		ok("c1 вернул — рисунки на марионетках без перезахода", _wears(host_puppet, HOST_ART)
				and _wears(mate, String(ARTS[0])))
	else:
		ok("c0: у товарища рисунки скрыты, а у меня всё на месте", _wears(host_puppet, HOST_ART)
				and _wears(mate, String(ARTS[1])))
	ph.free()
	await barrier("seen", -1, 20.0)


func _client_off(i: int) -> void:
	ok("c%d: из приветствия — рисунки в этой игре выключены" % i, not Net.patterns_on()
			and Net.session.has("patterns") and not bool(Net.session["patterns"]))
	ok("c%d: свой рисунок ушёл хосту в приветствии, но в списке игроков его нет" % i,
			String(Net.local_profile.get("chest", "")) == String(ARTS[i])
			and String(Net.peers[Net.my_id()].get("chest", "?")) == ""
			and String(Net.peers[1].get("chest", "?")) == "")
	ok("c%d: блестящие нитки ушли хосту в приветствии, но в списке игроков их нет" % i,
			int(Net.local_profile.get("shine", -1)) == _shine_of(String(ARTS[i]))
			and int(Net.peers[Net.my_id()].get("shine", -1)) == 0 and int(Net.peers[1].get("shine", -1)) == 0)
	ok("c%d: марионетка хоста на месте" % i, await wait_until(func() -> bool: return np().heroes.has(1), WAIT))
	ok("c%d: свой герой и марионетка хоста — без рисунков и шапок; шапок в списке игроков нет" % i, _bare(player)
			and _bare(np().heroes.get(1) as Player) and _hatted(player, "") and _hatted(np().heroes.get(1) as Player, "")
			and String(Net.peers[1].get("hat", "?")) == "" and String(Net.peers[Net.my_id()].get("hat", "?")) == "")
	ok("c%d: сказано словами, что рисунки выключены" % i, np().said_patterns_off,
			"в ленте сейчас: %s" % str(note_has("рисунки")))
	await barrier("seen", -1, 20.0)
