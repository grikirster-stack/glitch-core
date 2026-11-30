extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_skills: навыки котика по сети.
##
## Рыбки и навыки живут в профиле игрока (как окрасы). Клиент учит навык в паузе —
## у себя сразу, а хосту шлёт уровни командой InvOp.SKILLS: героя клиента на хосте
## ведёт прокси, и ходьба, копка, урон, удача и перезарядка Q считаются там.
## Уровни в рукопожатии (поле skills) проверяет net_test.

const PATH: String = "user://mp_skills_c%d.cfg"


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	ok("хост + %d клиент вошёл" % clients, await wait_players(1 + clients, 45.0))
	ok("прокси клиента с вводом", await wait_proxies(clients, 10.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	if p0 == null:
		finish()
		return
	ok("хост: у прокси навыков нет", p0.skills.is_empty() and absf(p0.emp_max - 8.0) < 0.01, str(p0.skills))
	await barrier("buy", -1, 12.0)
	ok("хост: InvOp.SKILLS — у прокси «Быстрые лапки» 1 и «Заряд Зелёнчика» 2",
			await wait_until(func() -> bool:
				return Skills.level(p0.skills, "run") == 1 and Skills.level(p0.skills, "pulse") == 2, 4.0),
			str(p0.skills))
	ok("хост: перезарядка Q прокси — 5,6 с", absf(p0.emp_max - 8.0 * 0.7) < 0.05, "%.2f" % p0.emp_max)
	await barrier("done")
	finish()


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(i: int) -> void:
	var path: String = PATH % i
	Skills.profile_path = path
	Profile.write_shop(100, PackedStringArray(), path)
	Profile.write_skills(0, path)
	await barrier("in")
	var pm: PauseMenu = UI.pause
	pm.buy_skill("run")
	pm.buy_skill("pulse")
	pm.buy_skill("pulse")
	ok("c%d: выучил у себя сразу, рыбки списаны (100 − 20 − 20 − 40)" % i,
			Skills.level(player.skills, "run") == 1 and Skills.level(player.skills, "pulse") == 2
			and Profile.read_fish(path) == 20, "рыбок %d, %s" % [Profile.read_fish(path), str(player.skills)])
	ok("c%d: уровни — в профиле для сети (переподключение, перелёт)" % i,
			int(Net.local_profile.get("skills", -1)) == Skills.pack(player.skills))
	await barrier("buy", -1, 12.0)
	await barrier("done")
	Skills.profile_path = ""
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	finish()
