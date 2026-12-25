extends RefCounted
## Выгрузка для ревизии экономики (tools/economy_audit.py, docs/economy.md):
##   godot --headless --path . -- --economy-dump=.work/economy.json --seed=31337
## Строит мир каждого биома и пишет перепись: руды (сколько и на какой глубине),
## растения, задания и награды жителей в этом биоме, груз котолёта в следующий биом;
## плюс рецепты, предметы, тайники, мобы, рыбки и лавка.

static func run(args: PackedStringArray, seed_value: int) -> void:
	var out_path: String = ""
	for a in args:
		if a.begins_with("--economy-dump="):
			out_path = a.substr(15)
	var ik: Array = IDs.I.keys()
	var tk: Array = IDs.T.keys()
	var items: Dictionary = {}
	for id in DB.item_defs.keys():
		if int(id) == 0:
			continue
		var d: Dictionary = DB.item_def(int(id))
		items[ik[int(id)]] = {"name": d["name"], "stack": d["stack"], "place": d["place"], "legacy": d.get("legacy", false),
				"food": DB.item_food(int(id)), "fuel": float(Balance.FUEL.get(int(id), 0.0))}
	var tiles: Dictionary = {}
	for t in range(1, IDs.TILE_COUNT):
		var td: Dictionary = DB.tile_def(t)
		tiles[tk[t]] = {"name": td.get("name", ""), "hard": td.get("hard", 0.0), "solid": td.get("solid", false),
				"drop": ik[int(td.get("drop", 0))], "dig": td.get("dig", false)}
	var recipes: Array = []
	for r in DB.recipes:
		var ins: Dictionary = {}
		for k in r["in"].keys():
			ins[ik[int(k)]] = int(r["in"][k])
		recipes.append({"out": ik[int(r["out"])], "amount": int(r["amount"]), "in": ins,
				"blueprint": Game.blueprint_name(int(r["out"])) != "", "reveal": String(r.get("reveal", ""))})
	# Печка и печь пекарни Города котиков (Oven, HouseInterior.bake) — тоже рецепт: мука, яйцо,
	# плоды и уголь → пирог. Плод — вишня, а где сакуры не растут — местный (шишка, гриб:
	# Biomes.LOCAL_FRUIT), поэтому рецептов несколько: ревизия берёт тот, что собирается в краю.
	var pie_fruits: Array = [IDs.I.CHERRY]
	for fruit in Biomes.LOCAL_FRUIT.values():
		if not pie_fruits.has(int(fruit)):
			pie_fruits.append(int(fruit))
	for fruit in pie_fruits:
		recipes.append({"out": "PIE", "amount": 1, "in": {"FLOUR": Balance.PIE_FLOUR, "EGG": Balance.PIE_EGGS,
				ik[int(fruit)]: Balance.PIE_CHERRIES, "COAL": Balance.PIE_COAL},
				"blueprint": false, "reveal": "", "station": "oven"})
	# Остальная выпечка (#1203, Oven.BAKES): яблочный пирог, хлеб, печенье — их плоды местными
	# не заменить, рецепт у каждой один.
	for b in range(1, Oven.BAKES.size()):
		var ins: Dictionary = {}
		for part in Oven.recipe(b):
			ins[ik[int(part[0][0])]] = int(part[1])
		recipes.append({"out": ik[Oven.item_of(b)], "amount": Oven.out_of(b), "in": ins,
				"blueprint": false, "reveal": "", "station": "oven"})
	var plant_script: GDScript = load("res://scripts/entities/plant.gd")
	var plants: Dictionary = {}
	for k2 in plant_script.KINDS.keys():
		var pk: Dictionary = plant_script.KINDS[k2]
		plants[k2] = {"item": ik[int(pk["item"])], "max": pk["max"], "regrow": pk["regrow"], "seed": ik[int(pk["seed"])],
				"seed2": pk["seed2"], "logs": pk["logs"], "log_item": ik[int(pk.get("log_item", IDs.I.LOG))],
				"chop": pk["chop"], "grow": pk["grow"], "extra": _keys(pk.get("extra", []), ik),
				# pick — E забирает весь урожай разом (колоски, яйца из гнезда); fixed — не рубят.
				"pick": bool(pk.get("pick", false)), "fixed": bool(pk.get("fixed", false))}
	var loot: Dictionary = {"ruin": {}, "sky": {}, "terminal": []}
	for role in World.RUIN_LOOT.keys():
		var arr: Array = []
		for e in World.RUIN_LOOT[role]:
			arr.append([ik[int(e[0])], int(e[1]), int(e[2])])
		loot["ruin"][role] = arr
	for id2 in Balance.SKY_LOOT.keys():
		loot["sky"][ik[int(id2)]] = Balance.SKY_LOOT[id2]
	for e2 in Balance.TERMINAL_GIFT_POOL:
		loot["terminal"].append([ik[int(e2[0])], int(e2[1]), int(e2[2])])
	var biomes: Dictionary = {}
	var keep_biome: String = World.biome
	for b in Biomes.ORDER:
		World.biome = b
		if World.tilemap:
			World.tilemap.clear()
		World.generate(seed_value)
		biomes[b] = _census(b, ik, tk)
	World.biome = keep_biome
	if World.tilemap:
		World.tilemap.clear()
	World.generate(seed_value)
	# Груз — в мире, откуда летят (местные плоды вместо тех, что там не растут).
	var cargo: Dictionary = {}
	for bi in range(1, Biomes.ORDER.size()):
		var b2: String = Biomes.ORDER[bi]
		var cg: Dictionary = {}
		var full: Dictionary = Biomes.cargo(b2, false, Biomes.ORDER[bi - 1])
		for id3 in full.keys():
			cg[ik[int(id3)]] = int(full[id3])
		cargo[b2] = cg
	# Билет рейса между мирами созвездия (ADR-009 § 8): четверть того же списка, собирают его
	# в мире отлёта. Здесь — из мира-луга в мир каждого биома (и в такой же луг).
	var tickets: Dictionary = {}
	for dest in Biomes.ORDER:
		var bill: Dictionary = {}
		var quarter: Dictionary = Biomes.cargo(String(dest), true, Biomes.MEADOW)
		for item_id in quarter.keys():
			bill[ik[int(item_id)]] = int(quarter[item_id])
		tickets[String(dest)] = bill
	var ph: Dictionary = Balance.PHANTOMS.duplicate(true)
	for pk2 in ph.keys():
		ph[pk2]["fish"] = int(Balance.PHANTOM_FISH.get(pk2, 0))
	var mobs: Dictionary = {"phantoms": ph,
		"ninja": {"hp": Balance.NINJA_HP, "dmg": Balance.SHURIKEN_DMG, "gap": Balance.NINJA_THROW_GAP, "fish": Balance.NINJA_FISH,
				"from_night": Balance.NINJA_NIGHT_FROM, "chance": Balance.NINJA_NIGHT_CHANCE, "squad": Balance.NINJA_SQUAD},
		"giant": {"dmg": Balance.GIANT_PAW_DMG, "gap": Balance.GIANT_PAW_GAP, "heal": Balance.GIANT_PET_HEAL},
		"worm": {"hp": Balance.WORM_HP, "party": Balance.WORM_PARTY_HP, "dmg": Balance.WORM_BITE, "gap": Balance.WORM_BITE_GAP, "fish": Balance.WORM_FISH,
				"depth": Balance.WORM_DEPTH},
		"bird": {"hp": Balance.BIRD_HP, "elytra": Balance.BIRD_DROP_ELYTRA, "night_chance": Balance.BIRD_NIGHT_CHANCE, "fish": Game.FISH_BIRD,
				"feathers": Balance.BIRD_FEATHERS, "feather_s": Balance.FEATHER_TIME,   # перо ночной птицы (ADR-025)
				# Элитры из перьев (ADR-025, § 10): сколько перьев на рецепт и какой бывает стая.
				"elytra_feathers": Balance.ELYTRA_FEATHERS, "flock_min": Balance.BIRD_FLOCK_MIN,
				"flock_max": Balance.BIRD_FLOCK_MAX},
		"hero": {"hp": 100.0, "swing": 38.0, "fall_safe": Balance.FALL_SAFE_TILES, "fall_per_tile": Balance.FALL_DMG_PER_TILE},
		"drops": {"shade_coal": Balance.SHADE_DROP_COAL, "swarm_copper": Balance.SWARM_DROP_COPPER,
				"burrower_iron": Balance.BURROWER_DROP_IRON}}
	var skills: Dictionary = {}
	for s in Skills.LIST:
		skills[String(s["name"])] = s["prices"]
	var econ: Dictionary = {"quest_team": Game.FISH_QUEST_TEAM, "skills": skills,
			"fish": {"quest": Game.FISH_QUEST, "quest_lap": Game.FISH_QUEST_LAP, "dawn": Game.FISH_DAWN,
			"bird": Game.FISH_BIRD, "star": Game.FISH_STAR},
			"shop": Shop.PRICES, "day_length": Balance.PLAY_CYCLE, "day_dig": Balance.PLAY_DAY,
			"night_start": Balance.PLAY_LIGHT / Balance.PLAY_CYCLE,
			"night_end": 0.0, "tasks_to_open": Biomes.TASKS_TO_OPEN, "return_share": Biomes.RETURN_SHARE,
			"mp_budget_per_player": Balance.MP_BUDGET_PER_PLAYER, "elytra_ruin": Balance.ELYTRA_RUIN_CHANCE,
			"blueprints": Balance.BLUEPRINT_ORDER, "black_box_crystals": Balance.BLACK_BOX_CRYSTALS,
			"black_box_chance": Balance.BLACK_BOX_CHANCE, "hero_speed": Player.SPEED, "tile": World.TILE,
			# Песок у лагеря (#1615): сколько клеток мир держит в SAND_NEAR_COLS колонках (перепись
			# _census считает те же 200 колонок) и сколько из них под рукой, в SAND_CLOSE_COLS.
			"sand_near_min": World.SAND_NEAR_MIN, "sand_near_cols": World.SAND_NEAR_COLS,
			"sand_close_min": World.SAND_CLOSE_MIN, "sand_close_cols": World.SAND_CLOSE_COLS,
			"fatigue": {"max": Balance.FATIGUE_MAX, "base": Balance.FATIGUE_BASE * Balance.PLAY_FATIGUE_K, "move": Balance.FATIGUE_MOVE * Balance.PLAY_FATIGUE_K,
				"work": Balance.FATIGUE_WORK * Balance.PLAY_FATIGUE_K, "night_k": Balance.FATIGUE_NIGHT_K, "tired": Balance.FATIGUE_TIRED,
				"exhausted": Balance.FATIGUE_EXHAUSTED, "bed_rate": Balance.SLEEP_BED_RATE,
				"ground_rate": Balance.SLEEP_GROUND_RATE, "ground_wake": Balance.SLEEP_GROUND_WAKE},
			"fatigue_food": _keyed(Balance.FATIGUE_FOOD, ik),
			# Ручной червь (docs/worms.md): рейс, груз по образцу, лакомства.
			# Рейс по слоям, груз по уровням червя ([предмет, слой, штук на уровнях 1–3]),
			# рост, снаряжение, пирог, набеги и навык «Мастер червей».
			"worm_pet": {"trips": Balance.PET_TRIPS, "rest": Balance.PET_REST, "hearts": Balance.PET_HEARTS,
				"feeder": Balance.PET_FEEDER_CAP, "limits": Balance.PET_LIMITS, "cargo": _cargo(WormPets.CARGO, ik),
				"level_trips": Balance.PET_LEVEL_TRIPS, "master_trips": Balance.PET_MASTER_TRIPS,
				"master": String(Skills.info(Skills.WORMS)["name"]), "scale_every": Balance.PET_SCALE_EVERY,
				"gear": [String(ik[IDs.I.WORM_TOOTH]), String(ik[IDs.I.WORM_DRILL])], "gear_level": Balance.PET_GEAR_LEVEL,
				"scale": String(ik[IDs.I.WORM_SCALE]),
				"pie_k": Balance.PET_PIE_K, "pie_trips": Balance.PET_PIE_TRIPS, "raid_chance": Balance.PET_RAID_CHANCE,
				"favorites": _favorites(ik),
				"treats": WormPets.TREATS.map(func(t) -> String: return String(ik[int(t)]))},
			# Прилавок (docs/workers.md § 8): товары по краям ([предмет, сколько, цена, со звезды]),
			# заказы дня по звёздам, серия, сердечки до звёзд.
			"stall": {"goods": _stall_goods(ik), "plans": Farm.PLANS, "star_hearts": Farm.STAR_HEARTS,
				"seller_max": Farm.mult_halves(int(Balance.STALL_STREAK[1]), true) / 2.0,
				"streak": Balance.STALL_STREAK, "day": Balance.STALL_DAY, "patience": Balance.STALL_PATIENCE,
				"every": Balance.STALL_EVERY, "left_penalty": Balance.STALL_LEFT_PENALTY,
				"worker_stars": Farm.WORKER_STARS, "workers": Balance.WORKERS_PER_HERO},
			# Рыбалка (docs/workers.md § 4): закон роста рыбы, доля рыбака, пределы озера и пруда.
			"fishing": {"growth": Balance.FISH_GROWTH, "lake_cap": Balance.FISH_LAKE_CAP,
				"pond_cap": Balance.FISH_POND_CAP, "share": Balance.ROD_SHARE, "min": Balance.FISH_MIN,
				"start": Balance.FISH_LAKE_START, "cells_per": Balance.FISH_CELLS_PER,
				"pond_min": Balance.POND_MIN_CELLS, "pay": Balance.WORKER_PAY, "skill": Balance.WORKER_SKILL_PRICE, "feast": Balance.YARD_FEAST_PRICE,
				"workers_max": Balance.WORKERS_PER_HERO + Farm.WORKER_STARS.size(),
				"skill_speed": Balance.WORKER_SKILL_SPEED, "lakes": World.LAKES_MAX,
				"bite": Balance.ROD_BITE, "bite_k": Balance.ROD_BITE_K, "feed_k": Balance.POND_FEED_K,
				"barrel": Balance.BARREL_PER_SHIFT, "barrel_cap": Balance.BARREL_CAP},
			# Почтовая ракета (docs/workers.md § 5): что просят края в каждом мире-источнике
			# ([кому, предмет, сколько, рыбок]), топливо, спрос и доверие; что могут попросить
			# почтой настоящие миры созвездия ([предмет, сколько в заказе, рыбок], ADR-009 § 7);
			# обмен излишками — какую долю рыбок платят излишком и с какой точностью цены (#1078);
			# заказ зелья края (ADR-029 § 20): раз в сколько дней, сколько зелий и рыбок.
			"mail": {"goods": _mail_goods(ik), "orders": Balance.MAIL_ORDERS, "fuel": Balance.MAIL_FUEL,
				"fuel_item": String(ik[IDs.I.COAL]), "drop": Balance.MAIL_DEMAND_DROP, "rise": Balance.MAIL_DEMAND_RISE,
				"min": Balance.MAIL_DEMAND_MIN, "max": Balance.MAIL_DEMAND_MAX, "trust": Balance.MAIL_TRUST,
				"trust_k": Balance.MAIL_TRUST_K, "world_goods": _world_goods(ik),
				"barter_share": Mail.BARTER_SHARE, "barter_slack": Mail.BARTER_SLACK,
				"potion_order": {"every": Balance.MAIL_POTION_EVERY, "count": Balance.MAIL_POTION_COUNT,
					"fish": Balance.MAIL_POTION_FISH}},
			# Лавки Города котиков (docs/city.md, ADR-020): товары прилавков ([предмет, сколько,
			# рыбок]), редкости раз в rare_every смен (§ 6), во сколько раз лавка дороже труда и
			# дороже перепродажи.
			"city_shop": {"goods": _shop_goods(ik), "rare": _shop_rare(ik), "rare_every": CityShop.RARE_EVERY,
				"where": _shop_where(),
				"fish_seconds": CityShop.FISH_SECONDS, "labor_markup": CityShop.LABOR_MARKUP,
				"resale_markup": CityShop.RESALE_MARKUP},
			# Детали схемы за рыбки (docs/logic.md, «Детали за рыбки»; ADR-020 § 8): цена штуки и сколько
			# стоят детали каждой страницы тетради.
			"scheme_kit": {"prices": _kit_prices(ik), "pages": _kit_pages()},
			# Груз котолёта за рыбки (docs/rocket.md, «Докупить груз»; #1875): цена за десять штук.
			"cargo_buy": {"prices": _cargo_prices(ik), "cost_max": CargoBuy.COST_MAX},
			# Поручения города (docs/city.md, «Доска ратуши»; ADR-028): что ратуша просит и что
			# даёт взамен — [предмет, сколько, предмет, сколько] по кругу, одно на смену.
			"city_board": {"orders": _board_orders(ik)},
			# Котёл (ADR-029): кладовые краёв — из чего варят зелья, сколько даров в рецепте, сколько
			# варится; зелье как товар между мирами (этап К3) — его цена труда. items — все зелья
			# краёв: «Мышиное» и своё зелье Адского края — «Огненное» (Brew.potion_of, ADR-029 § 14).
			"potion": {"larders": _larders(ik), "parts": Brew.PARTS, "brew": Balance.BREW_TIME,
				"item": String(ik[IDs.I.MOUSE_POTION]), "items": _potions(ik), "flasks": _potion_flasks(ik)},
			# Верстак (docs/workers.md § 3): одна вещь за BENCH_EVERY секунд и секунду передышки.
			"bench": {"every": Balance.BENCH_EVERY, "rest": 1.0},
			# Пенёк лесоруба (docs/workers.md § 3): дерево за LUMBER_EVERY секунд и секунду передышки,
			# не дальше LUMBER_REACH клеток; деревья сажают не ближе трёх клеток друг к другу
			# (World.plant_denial). Волокно хозяйство растит само — грядка под белым лучом.
			"lumber": {"every": Balance.LUMBER_EVERY, "rest": 1.0, "reach": Balance.LUMBER_REACH, "gap": 3,
				"pay": Balance.WORKER_PAY, "fiber": String(ik[IDs.I.SPORE_FIBER])},
			# Пост сторожа (docs/workers.md § 3): звон раз в обход, тени бегут GUARD_FLEE секунд.
			"guard": {"every": Balance.GUARD_EVERY, "rest": 1.0, "flee": Balance.GUARD_FLEE,
				"radius": Balance.GUARD_RADIUS, "siren_radius": Balance.SIREN_RADIUS_TILES,
				"siren_time": Balance.SIREN_TIME, "pay": Balance.WORKER_PAY,
				# Ночью тень таскает рыбки из копилки: предел за ночь и сколько уносит одна.
				"night_loss": Balance.PAIL_NIGHT_LOSS, "carry": Balance.SHADE_FISH_CARRY,
				"shade_night": int(Balance.PHANTOMS["shade"]["from_night"])},
			# Налёт теней на базу (ADR-006 § 4): предупреждение, гудок и сколько тень грызёт постройку;
			# чем её отбивают — взмах героя (урон и пауза), красный маяк (урон и период), бег героя.
			"base_raid": {"fish": Balance.RAID_FISH, "scrap": Balance.RAID_SCRAP, "near": Balance.RAID_DEFENDER_R,
				"echo_fish": int(Balance.PHANTOM_FISH["echo"]), "warn": Balance.RAID_WARN_LEAD, "horn": Balance.VENT_TELEGRAPH, "gnaw": Balance.RAID_GNAW,
				"stall": Balance.RAID_STALL_GIVE_UP, "hp": float(Balance.PHANTOMS["echo"]["hp"]),
				"claw": Balance.CLAW_DMG, "claw_cd": Balance.CLAW_CD, "tower": Balance.PHAROS_RED_DAMAGE,
				"tower_cd": Balance.PHAROS_RED_PERIOD, "run": Player.SPEED / float(World.TILE)},
			# Ярмарка соседей (docs/adr/0034-neighbor-rivalry.md): потолок дела в зачёте, очки за рыбку,
			# бонус дела и с какой выручки он даётся, смен во вражде; налёт — сколько уносит и сколько
			# остаётся в копилках хозяина.
			"fair": {"income_cap": Game.NeighborFair.INCOME_CAP, "points_per_fish": Game.NeighborFair.POINTS_PER_FISH,
				"focus_min": Game.NeighborFair.FOCUS_MIN, "focus_points": Game.NeighborFair.FOCUS_POINTS,
				"light_points": Game.NeighborFair.LIGHT_POINTS, "light_need": Game.NeighborFair.LIGHT_NEED,
				"window": Game.NeighborFair.WINDOW, "raid_max": Game.NeighborFair.RAID_MAX,
				"raid_reserve": Game.NeighborFair.RAID_RESERVE, "pay": Balance.WORKER_PAY},
			# Кирка-коготь (docs/cats.md): во сколько раз быстрее копка по ступеням ([предмет,
			# множитель]), навык «Острые коготки» на последнем уровне и твёрдость камня.
			"picks": {"k": _picks(ik), "skill_max": Skills.dig_k({Skills.DIG: Skills.MAX_LEVEL}),
				"stone": DB.tile_hard(IDs.T.STONE)},
			# Ателье (docs/adr/0010-atelier.md): клеток на холсте, ниток в катушке и в подарок,
			# цены катушек по порядку (пока ниток меньше, чем клеток) и схемы — сколько ниток
			# просит каждая.
			"atelier": {"cells": Atelier.CELLS, "spool": Atelier.SPOOL, "gift": Atelier.GIFT,
				"prices": _spool_prices(), "guides": _guide_threads(),
				"outfits": Atelier.OUTFIT_PRICES, "wardrobe": _spool_prices(Atelier.OUTFITS),
				# Блестящие нитки (А3б, § 7б): цены по счёту купленных и цвета каждой нитки.
				"shine": _shine_prices(), "shine_names": _shine_names(),
				# Шапка (А4, § 7д): клеток на ней и цены катушек на её клетки — сразу после первого
				# наряда и после всех трёх (катушки дорожают по счёту купленных, какой холст ни шей).
				"hat_cells": Atelier.HAT_CELLS, "hat_first": _spool_range(Atelier.CELLS, Atelier.HAT_CELLS),
				"hat_last": _spool_range(Atelier.CELLS * Atelier.OUTFITS, Atelier.HAT_CELLS)},
			# Памятник самому себе (#1872): рыбок за бронзу, серебро, золото и радугу.
			"statue": Balance.STATUE_COST,
			# Шахты и гель соседа (ADR-009 § 21): клеток геля за ходку, секунд между ходками и до
			# всхода; как медленно он копает (с на единицу твёрдости), сколько несёт за ходку и
			# сколько клеток в шахте под постом и во всех его шахтах.
			"keeper_gel": {"trip": Balance.GEL_TRIP, "every": Balance.GEL_EVERY, "grow": Balance.GEL_GROW,
				"dig_slow": KeeperPost.DIG_SLOW, "carry": 8,
				"mine_cells": KeeperRules.MINE_W * KeeperRules.MINE_DEPTH, "mines": KeeperRules.MINES_MAX},
			# Взрывы (ADR-035): клеток в кругах динамита и бомбы и в кольце следа, сколько предметов
			# и находок самое большее, какие блоки взрыв берёт (и что с них падает).
			"blast": Blast.audit(),
			# Цветок света (ADR-018 § 4, docs/light-flower.md): секунд луча по числу основных
			# цветов в нём, лепестков с цветка, во сколько раз быстрее первый цветок мира,
			# лепестки по маскам цвета луча, радужный лепесток и цвет луча от топлива горелки.
			# Нитки света (§ 4.9): лепестков на нитку и на радужную.
			"light_bud": {"seconds": Balance.LIGHT_BUD_SECONDS, "petals": Balance.LIGHT_BUD_PETALS,
				"first_k": Balance.LIGHT_BUD_FIRST_K, "item": String(ik[IDs.I.LIGHT_BUD]),
				"petal_items": _petals(ik), "rainbow_petal": String(ik[IDs.I.PETAL_RAINBOW]),
				"fuel_color": _fuel_colors(ik),
				"thread_petals": Balance.LIGHT_THREAD_PETALS, "thread_rainbow": Balance.LIGHT_THREAD_RAINBOW}}
	var data: Dictionary = {"items": items, "tiles": tiles, "recipes": recipes, "plants": plants, "loot": loot,
			"biomes": biomes, "cargo": cargo, "tickets": tickets, "order": Biomes.ORDER, "mobs": mobs, "econ": econ}
	var f: FileAccess = FileAccess.open(out_path, FileAccess.WRITE)
	f.store_string(JSON.stringify(data, "  "))
	f.close()
	print("ECONOMY_DUMP %s" % out_path)


## Цены катушек ателье по порядку покупки: до тех пор, пока ниток не хватит на весь холст —
## или на холсты стольких нарядов (наряды про запас, #1335: нитки у них общие).
static func _spool_prices(outfits: int = 1) -> Array:
	var out: Array = []
	var n: int = 0
	while Atelier.threads_for(n) < Atelier.CELLS * outfits and n < 64:
		out.append(Atelier.price_for(n))
		n += 1
	return out


## Цены катушек, что покрывают ещё more клеток, когда ниток уже хватает на have клеток (шапка ателье:
## её катушки — следующие по счёту, их цена растёт дальше).
static func _spool_range(have: int, more: int) -> Array:
	var out: Array = []
	var n: int = 0
	while Atelier.threads_for(n) < have and n < 64:
		n += 1
	while Atelier.threads_for(n) < have + more and n < 64:
		out.append(Atelier.price_for(n))
		n += 1
	return out


## Блестящие нитки ателье: цена каждой следующей по порядку покупки (в любом порядке ниток).
static func _shine_prices() -> Array:
	var out: Array = []
	for n in Atelier.SHINE_KINDS:
		out.append(Atelier.shine_price_for(n))
	return out


## Блестящие нитки: [имя, цвета словами] — по номеру нитки.
static func _shine_names() -> Array:
	var out: Array = []
	for kind in range(1, Atelier.SHINE_KINDS + 1):
		out.append([String(Atelier.SHINE_NAMES[kind]), Atelier.shine_colors_text(kind)])
	return out


## Схемы для вышивки: [имя, ниток].
static func _guide_threads() -> Array:
	var out: Array = []
	for k in Atelier.guide_count():
		out.append([Atelier.guide_name(k), Atelier.used(Atelier.guide_cells(k))])
	return out


## Лепестки цветка света по маске цвета луча: [маска, предмет].
static func _petals(ik: Array) -> Array:
	var out: Array = []
	for mask in range(1, 8):
		out.append([mask, String(ik[LightBud.petal_of(mask)])])
	return out


## Цвет луча горелки от топлива: предмет → маска цвета.
static func _fuel_colors(ik: Array) -> Dictionary:
	var out: Dictionary = {}
	for id in Balance.FUEL.keys():
		out[String(ik[int(id)])] = Burner.color_of(int(id))
	return out


static func _keyed(d: Dictionary, ik: Array) -> Dictionary:
	var out: Dictionary = {}
	for k in d.keys():
		out[ik[int(k)]] = d[k]
	return out


## Кирки-когти по ступеням: [предмет, во сколько раз быстрее копка].
static func _picks(ik: Array) -> Array:
	var out: Array = []
	for id in Balance.CLAW_PICKS:
		out.append([ik[int(id)], float(Balance.CLAW_PICKS[id])])
	return out


static func _keys(pairs: Array, ik: Array) -> Array:
	var out: Array = []
	for e in pairs:
		out.append([ik[int(e[0])], int(e[1])])
	return out


## Груз ручного червя: [предмет, слой, штук на первом, втором, третьем уровне].
static func _cargo(rows: Array, ik: Array) -> Array:
	var out: Array = []
	for e in rows:
		out.append([ik[int(e[0])], int(e[1]), int(e[2]), int(e[3]), int(e[4])])
	return out


## Заказы почтовой ракеты в мире каждого края: [кому, предмет (местный плод), сколько, рыбок].
static func _mail_goods(ik: Array) -> Dictionary:
	var out: Dictionary = {}
	for here in Biomes.ORDER:
		var rows: Array = []
		for to in Biomes.ORDER:
			if to == here:
				continue
			for g in Mail.GOODS[to]:
				rows.append([to, String(ik[Biomes.local_item(here, int(g[0]))]), int(g[1]), int(g[2])])
		out[here] = rows
	return out


## Кладовые котла по краям (Brew.larder): край → [дар, …].
static func _larders(ik: Array) -> Dictionary:
	var out: Dictionary = {}
	for b in Biomes.ORDER:
		var row: Array = []
		for id in Brew.larder(String(b)):
			row.append(String(ik[int(id)]))
		out[String(b)] = row
	return out


## Зелья краёв (Brew.potion_of): у каждого края своё — без повторов, по порядку краёв.
static func _potions(ik: Array) -> Array:
	var out: Array = []
	for b in Biomes.ORDER:
		var item: String = String(ik[Brew.potion_of(String(b))])
		if not out.has(item):
			out.append(item)
	return out


## Склянки зелий для розыгрыша (ADR-029 § 19): зелье края, перелитое в склянку.
static func _potion_flasks(ik: Array) -> Array:
	var out: Array = []
	for potion in Brew.FLASK_POTIONS:
		out.append(String(ik[Brew.flask_of(int(potion))]))
	return out


## Что могут попросить почтой настоящие миры созвездия: [[предмет, сколько в заказе, рыбок], …].
static func _world_goods(ik: Array) -> Array:
	var out: Array = []
	for id in Mail.WORLD_GOODS:
		out.append([String(ik[int(id)]), int(Mail.WORLD_GOODS[id][0]), int(Mail.WORLD_GOODS[id][1])])
	return out


## Товары лавок Города котиков: вещь-прилавок → [[предмет, сколько, цена в рыбках], …].
static func _shop_goods(ik: Array) -> Dictionary:
	var out: Dictionary = {}
	for kind in CityShop.GOODS:
		var rows: Array = []
		for g in CityShop.GOODS[kind]:
			rows.append([String(ik[int(g[0])]), int(g[1]), int(g[2])])
		out[String(kind)] = rows
	return out


## Край каждой лавки, где считать труд товара: вещь-прилавок → биом (CityShop.KIND_BIOME; нет —
## Город). Лавка курорта у кузнеца — Снег (#1328).
static func _shop_where() -> Dictionary:
	var out: Dictionary = {}
	for kind in CityShop.GOODS:
		out[String(kind)] = String(CityShop.KIND_BIOME.get(kind, Biomes.CITY))
	return out


## Редкости лавок: вещь-прилавок → [предмет, сколько, цена в рыбках] (CityShop.RARE).
static func _shop_rare(ik: Array) -> Dictionary:
	var out: Dictionary = {}
	for kind in CityShop.RARE:
		var r: Array = CityShop.RARE[kind]
		out[String(kind)] = [String(ik[int(r[0])]), int(r[1]), int(r[2])]
	return out


## Детали схем за рыбки (SchemeKit.PRICES): предмет → цена штуки.
static func _kit_prices(ik: Array) -> Dictionary:
	var out: Dictionary = {}
	for id in SchemeKit.PRICES:
		out[String(ik[int(id)])] = int(SchemeKit.PRICES[id])
	return out


## Груз котолёта за рыбки (CargoBuy.PRICES): предмет → рыбок за десять штук.
static func _cargo_prices(ik: Array) -> Dictionary:
	var out: Dictionary = {}
	for id in CargoBuy.PRICES:
		out[String(ik[int(id)])] = int(CargoBuy.PRICES[id])
	return out


## Страницы тетради: название → сколько рыбок стоят все детали, которые шлёт кузнец.
static func _kit_pages() -> Dictionary:
	var out: Dictionary = {}
	for s in SchemeBook.PAGES:
		out[String(s["title"])] = SchemeKit.price(SchemeKit.parts_of(SchemeBook.need_of(s)))
	return out


## Поручения города: [[что просят, сколько, что дают, сколько], …] — по кругу.
static func _board_orders(ik: Array) -> Array:
	var out: Array = []
	for o in CityBoard.ORDERS:
		out.append([String(ik[int(o["ask"][0])]), int(o["ask"][1]), String(ik[int(o["give"][0])]), int(o["give"][1])])
	return out


## Товары прилавка каждого края: [предмет, сколько, цена в рыбках, с какой звезды].
static func _stall_goods(ik: Array) -> Dictionary:
	var out: Dictionary = {}
	for b in Biomes.ORDER:
		var rows: Array = []
		for g in Farm.goods(b, Farm.STARS_MAX):
			rows.append([String(ik[int(g[0])]), int(g[1]), int(g[2]), int(g[3])])
		out[b] = rows
	return out


## Любимое лакомство червя каждого края.
static func _favorites(ik: Array) -> Dictionary:
	var out: Dictionary = {}
	for b in Biomes.ORDER:
		out[b] = String(ik[WormPets.favorite(BiomeStyle.worm(b))])
	return out


static func _census(b: String, ik: Array, tk: Array) -> Dictionary:
	var counts: Dictionary = {}
	var depths: Dictionary = {}
	var cx: int = World.W / 2
	for x in range(maxi(0, cx - 200), mini(World.W, cx + 200)):
		var top: int = World.surface[x]
		for y in range(0, World.H):
			var t: int = World.get_tile(x, y)
			if t == IDs.T.AIR:
				continue
			var key: String = tk[t]
			counts[key] = int(counts.get(key, 0)) + 1
			if not depths.has(key):
				depths[key] = []
			if (depths[key] as Array).size() < 4000:
				depths[key].append(y - top)
	var med: Dictionary = {}
	for k in depths.keys():
		var arr: Array = depths[k]
		arr.sort()
		med[k] = arr[arr.size() / 4] if not arr.is_empty() else 0   # нижний квартиль: ближайшие к поверхности
	# Ближайшая руда у лагеря: глубина 20-й клетки каждого вида в ±80 колонках (шахта
	# до неё — цена спуска).
	var near20: Dictionary = {}
	for ore in ["COAL_ORE", "COPPER_ORE", "IRON_ORE", "CRYSTAL_ORE", "SCRAP_ORE", "SAND", "LIGHT_CRYSTAL", "ICE",
			"SULFUR_ORE", "FOSSIL", "OBSIDIAN"]:
		var ds: Array = []
		for x2 in range(cx - 80, cx + 80):
			var top2: int = World.surface[x2]
			for y2 in range(maxi(0, top2 - 3), World.H):
				if tk[World.get_tile(x2, y2)] == ore:
					ds.append(maxi(0, y2 - top2))
		ds.sort()
		near20[ore] = ds[mini(19, ds.size() - 1)] if not ds.is_empty() else -1
	# Песок и лёд — на поверхности (берега, озёра): сколько колонок идти от лагеря до
	# 20-й клетки (цена — дорога туда и обратно, а не шахта).
	var walk20: Dictionary = {}
	for surf in ["SAND", "ICE"]:
		var dxs: Array = []
		for x3 in range(0, World.W):
			var top3: int = World.surface[x3]
			for y3 in range(maxi(0, top3 - 3), mini(World.H, top3 + 6)):
				if tk[World.get_tile(x3, y3)] == surf:
					dxs.append(absi(x3 - cx))
		dxs.sort()
		walk20[surf] = dxs[mini(19, dxs.size() - 1)] if not dxs.is_empty() else -1
	var plants: Dictionary = {}
	for p in World.plants:
		plants[String(p.kind)] = int(plants.get(String(p.kind), 0)) + 1
	var quests: Array = []
	for i in Village.count():
		var qs: Array = []
		for lvl in 4:
			var q: Dictionary = Village.quest(i, lvl)
			var rw: Dictionary = Village.reward(i, lvl)
			qs.append({"item": ik[int(q["item"])], "need": int(q["need"]),
					"reward": ik[int(rw.get("item", 0))] if not rw.is_empty() else "", "rcount": int(rw.get("count", 0))})
		quests.append({"name": Village.npc_name(i), "quests": qs})
	return {"counts": counts, "depth_q1": med, "near20": near20, "walk20": walk20, "plants": plants,
			"quests": quests, "village_dx": absi(World.village_cell.x - cx) if World.village_cell.x >= 0 else -1,
			"sand_close": World.sand_near_camp(World.SAND_CLOSE_COLS)}
