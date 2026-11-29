extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_dedicated: выделенный сервер (--server, docs/server.md). У хоста нет своего
## героя: его запись в списке игроков — «Сервер» с видом Net.SERVER_LOOK. Клиенты его
## марионетку не заводят, фантомы его не выбирают, место он не занимает; клиенты
## видят друг друга, как обычно.


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	ok("хост + %d клиента вошли" % clients, await wait_players(1 + clients, 45.0))
	ok("прокси обоих клиентов с вводом", await wait_proxies(clients, 10.0))
	var me: Dictionary = Net.peers.get(1, {})
	ok("в списке игроков хост — «Сервер» с особым видом", String(me.get("nick", "")) == Net.SERVER_NICK
			and int(me.get("look", 0)) == Net.SERVER_LOOK, str(me))
	ok("сервер место не занимает: мест на одно больше", Net.max_players == Balance.MP_MAX_PLAYERS + 1,
			"%d" % Net.max_players)
	var ghost: Player = scene.get("player") as Player
	await wait(0.3)
	ok("свой герой хоста — невидимый «сервер», не цель фантомам", ghost != null and ghost.server_ghost
			and not ghost.visible and not ghost.net_targetable())
	ok("фантом выбирает героя клиента, а не сервер", Threat.spawn_hero() != ghost and Threat.spawn_hero() != null)
	await barrier("in")
	await barrier("done")
	finish()


# ------------------------------------------------------------------ КЛИЕНТЫ

func run_client(i: int) -> void:
	await barrier("in")
	await wait(0.5)
	var np = scene.get("net_players")
	var heroes: Dictionary = np.get("heroes") if np != null else {}
	ok("c%d: марионетки сервера нет" % i, not heroes.has(1), str(heroes.keys()))
	ok("c%d: видит второго клиента" % i, heroes.size() == clients - 1, "%d" % heroes.size())
	ok("c%d: героев в игре — только клиенты" % i, Game.players.size() == clients, "%d" % Game.players.size())
	await barrier("done")
	finish()
