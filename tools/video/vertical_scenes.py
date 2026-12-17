"""Сцены вертикальных историй KirBorgG (пилот 01): постановка и дубль. Режиссёр — vertical_director.py.

Каждая сцена — функция (take, kir, tim): ставит площадку режиссёрскими командами (декорации и начальные
предметы), а действие — нажатия в окне пульта, удар, гол — идёт в игре. Метки кадров и ответы игры
пишутся в take: по ним монтаж режет куски и сверяет надписи с состоянием игры.
"""
import physics_director as PD

KIR, TIM = "Кир", "Тим"
TILE = 16
STEP, KICK = 1, 16                     # ClockworkConsole.Cmd: шаг, пни


def prepare(kir, tim):
    """За кадром: день, часы стоят, без усталости, врагов, тумана, карточки задания, HUD и украшений."""
    kir.act([{"setup": {"time": 0.30, "freeze": True, "rested": True, "fog": False, "peace": True,
                        "clear_inv": True, "quiet_card": True, "decor": False}}, {"hud": False}])
    tim.act([{"setup": {"fog": False, "quiet_card": True}}, {"hud": False}])


def stand(x, ground):
    return [x * TILE + 8, ground * TILE - 11.5]


class Console:
    """Пульт заводного котика в руках Кира-хоста: окно, кнопки по экранным точкам из статуса игры."""

    def __init__(self, take, kir, cell):
        self.take, self.kir = take, kir
        self.x, self.y = cell
        self.pads = {}

    def state(self):
        ack = self.kir.act([{"setup": {"mprobe": [self.x, self.y, self.x, self.y]}, "dur": 0}, {"wait": 0.03}])
        return next((m for m in ack.get("mprobe") or [] if m.get("kind") == "Clockwork"), {})

    def open(self):
        """Кир у пульта жмёт E — окно пульта (в вертикальном кадре оно на весь экран)."""
        ack = self.kir.act([{"setup": {"clockwork_ui": {"dock": 0}}, "dur": 0}, {"face": -1},
                            {"use": [self.x, self.y], "key": 69}, {"wait": 0.35}])
        panel = ((ack.get("status") or {}).get("panel") or {}).get("clockwork") or {}
        if not panel:
            self.take.note("окно пульта открыл режиссёр (E не сработала)")
            ack = self.kir.act([{"setup": {"clockwork_ui": {"at": [self.x, self.y], "dock": 0}}}, {"wait": 0.3}])
            panel = ((ack.get("status") or {}).get("panel") or {}).get("clockwork") or {}
        self.pads = dict(panel.get("buttons") or {})
        return ack

    def tape(self):
        st = self.kir.status()
        panel = ((st.get("panel") or {}).get("clockwork")) or {}
        return panel.get("tape") if panel else self.state().get("tape")

    def click(self, name, gap=0.3, dx=0.0):
        """Щелчок мышью по кнопке окна (как игрок); нет точки — та же кнопка по имени."""
        if name in self.pads:
            point = [self.pads[name][0] + dx, self.pads[name][1]]
            return self.kir.act([{"click": point, "dur": gap}])
        self.take.note("кнопку окна нажал режиссёр по имени", name)
        return self.kir.act([{"setup": {"clockwork_press": name}, "dur": 0}, {"wait": gap}])

    def caret_start(self):
        """Курсор перед первой клеткой ленты: щелчок в левую половину клетки 0."""
        if "slot:0" in self.pads and "slot:1" in self.pads:
            pitch = abs(self.pads["slot:1"][0] - self.pads["slot:0"][0])
            return self.click("slot:0", 0.3, dx=-0.28 * pitch)
        self.take.note("нет клеток ленты в окне: курсор не поставлен")
        return None

    def close(self):
        self.kir.act([{"setup": {"clockwork_ui": False}, "dur": 0}, {"wait": 0.1}])


def v01(take, kir, tim):
    """Гол в две команды. Ворота слева открыты вправо; от их клетки вправо: мяч +4, котик +6, пульт +7.
    Котик смотрит влево. Кир у пульта справа, Тим за ним."""
    GX, ROW = 357, 41                     # клетка ворот; ряд, где стоят ворота, мяч и котик (пол — ряд 42)
    BALL = GX + 4
    CON = GX + 7
    KIR_X, TIM_X = CON + 1, GX + 13       # Тим за пультом, правее кадра: в узком кадре — ворота, мяч, котик и Кир
    CENTER, ZOOM = 361.75, 3.0            # середина кадра (столбцы) и зум: 48 px на клетку, пиксели ровные
    FLOOR = (ROW + 1) * TILE              # верх пола, px мира
    CAM_Y = FLOOR - 96.0 / ZOOM           # линия поля на 60 % высоты кадра (если зум — px экрана на px мира)
    RECT = [GX - 2, ROW - 4, GX + 14, ROW + 1]
    events = take.facts.setdefault("events", [])

    def probe(label=None):
        ack = kir.act([{"setup": {"vprobe": RECT, "mprobe": RECT}, "dur": 0}, {"wait": 0.03}])
        rows = ack.get("mprobe") or []
        balls = [r for r in rows if r.get("kind") == "Ball"]
        goal = next((r for r in rows if r.get("kind") == "GoalScore"), {})
        con = next((r for r in rows if r.get("kind") == "Clockwork"), {})
        notes = next((r.get("texts") for r in rows if r.get("kind") == "Notes"), [])
        row = {"frame": ack["start_frame"], "ball": balls[0]["at"] if balls else None,
               "ball_rest": balls[0]["rest"] if balls else None, "ball_by": balls[0]["by"] if balls else None,
               "balls": len(balls), "score": goal.get("score"), "flash": goal.get("flash"), "goal_open": goal.get("open"),
               "con_cell": con.get("cell"), "state": con.get("state"), "why": con.get("why"), "cur": con.get("cur"),
               "cat": con.get("cat"), "face": con.get("face"), "tape": con.get("tape"), "notes": notes[-3:],
               "cam": (ack.get("status") or {}).get("cam")}
        if label:
            row["label"] = label
            events.append(row)
        return row

    def watch(until, limit, label):
        """Опрос игры каждые 0,1 с, пока until(row) не скажет «да» или не выйдет limit секунд."""
        seen = []
        for _ in range(int(limit / 0.1) + 5):
            row = probe()
            seen.append(row)
            if until(row):
                break
            kir.act([{"wait": 0.07}])
        take.facts.setdefault("watch", {})[label] = [
            {k: r[k] for k in ("frame", "ball", "ball_by", "score", "flash", "state", "cur", "cat")} for r in seen]
        return seen

    def jump(cat, n=2):
        for _ in range(n):
            cat.act([{"keys": {"32": True}, "dur": 0.22}, {"wait": 0.38}])

    prepare(kir, tim)
    near = [n["idx"] for n in kir.status().get("npcs", []) if abs(n["cell"][0] - CENTER) < 45]
    # Декорации: яблоня и кусты у площадки рисуются поверх героев, лиана звездочёта висит через площадку —
    # у хоста (кадр) их нет; мир не меняется.
    kir.act([{"setup": {"hide": {"plants": [GX - 6, TIM_X + 6], "classes": ["LianaLayer"]}}, "dur": 0},
             {"setup": {"npc_hide": near}, "dur": 0}])
    kir.act([{"setup": {"build": [[GX, ROW, "Goal", 0], [CON, ROW, "Clockwork", 1]],
                        "teleport": [[KIR] + stand(KIR_X, ROW + 1), [TIM] + stand(TIM_X, ROW + 1)]}}, {"wait": 0.5},
             {"face": -1}])
    tim.soft([{"face": -1}])
    kir.act([{"setup": {"ball_clear": True}, "dur": 0}, {"wait": 0.1},
             {"setup": {"ball": [[BALL * TILE + 8, FLOOR - 5.5]]}, "dur": 0}, {"wait": 0.3}])
    kir.act([{"setup": {"cam": {"at": [CENTER * TILE, CAM_Y], "zoom": ZOOM, "smooth": 0, "now": True}}, "dur": 0},
             {"wait": 0.3}])
    pult = Console(take, kir, (CON, ROW))
    st0 = probe("площадка")
    take.note("площадка: ворота", [GX, ROW], "открыты (+1 — вправо)", st0.get("goal_open"),
              "котик", st0["cat"], "смотрит", st0["face"], "мяч", st0["ball"], "камера", st0["cam"])
    if st0["cat"] != [CON - 1, ROW] or st0["face"] != -1:
        take.note("КОТИК НЕ ТАМ: ждали", [CON - 1, ROW], -1)

    # Лента «пни» — Кир набирает её в окне сам (за кадром, до метки «старт»).
    pult.open()
    pult.click("cmd:%d" % KICK, 0.3)
    got = pult.tape()
    if got != "пни":
        take.note("ленту «пни» поставил режиссёр: в окне было", got)
        kir.act([{"setup": {"machine_set": [[CON, ROW, {"tape": [KICK]}]]}, "dur": 0}, {"wait": 0.2}])
    pult.close()
    kir.act([{"goto": [KIR_X, ROW], "max": 3}, {"face": -1}, {"wait": 0.4}])

    # 1. Общий план: ворота, мяч, зазор в клетку, котик, пульт, Кир и Тим.
    take.mark(kir, "старт")
    kir.act([{"wait": 4.0}])
    # 2. Пуск «пни»: Кир жмёт «пуск» в окне. Мяча перед котиком нет — отказ «нет мячика».
    ack = pult.open()
    take.mark(kir, "окно1", ack)
    pult.click("run", 0.25)
    take.mark(kir, "пуск1")
    pult.close()
    seen = watch(lambda r: r["state"] not in (None, 1) and r["state"] == 3, 4.0, "пуск1")
    fail = seen[-1]
    take.mark(kir, "отказ1")
    take.note("пуск «пни»: состояние", fail["state"], "причина", fail["why"], "мяч", fail["ball"], "бил", fail["ball_by"])
    take.facts["fail1"] = fail
    kir.act([{"wait": 5.0}])               # отказ в кадре; под ним — подсказка Тима (запас на Reel)
    take.mark(kir, "подсказка")
    kir.act([{"wait": 5.0}])
    # 3. Кир вставляет «шаг» в начало ленты и жмёт «пуск»: шаг, удар, гол.
    ack = pult.open()
    take.mark(kir, "окно2", ack)
    kir.act([{"wait": 0.5}])
    pult.caret_start()
    pult.click("cmd:%d" % STEP, 0.45)
    got = pult.tape()
    take.mark(kir, "шаг")
    if got != "шаг, пни":
        take.note("ленту «шаг, пни» поставил режиссёр: в окне было", got)
        kir.act([{"setup": {"machine_set": [[CON, ROW, {"tape": [STEP, KICK]}]]}, "dur": 0}, {"wait": 0.2}])
    kir.act([{"wait": 0.45}])
    pult.click("run", 0.25)
    take.mark(kir, "пуск2")
    pult.close()
    seen = watch(lambda r: (r["score"] or 0) >= 1, 6.0, "пуск2")
    goal = seen[-1]
    kick = next((r for r in seen if r["ball_by"] == "Clockwork"), None)
    take.facts["kick_frame"] = kick["frame"] if kick else None
    take.facts["goal"] = goal
    take.mark(kir, "гол")
    take.note("«шаг, пни»: счёт", goal["score"], "бил", goal["ball_by"], "заметки", goal["notes"], "лента", goal["tape"])
    jump(kir, 2)
    tim.soft([{"keys": {"32": True}, "dur": 0.2}, {"wait": 0.3}])
    seen = watch(lambda r: r["flash"] is False, 3.0, "гол")
    take.mark(kir, "счёт1")
    take.facts["after_goal"] = seen[-1]
    kir.act([{"wait": 3.0}])
    take.mark(kir, "конец1")

    # 4. Новая расстановка: пульт с котиком на клетку правее, мяч — в той же клетке, счёт ворот — снова 0.
    CON2 = CON + 1
    kir.act([{"setup": {"unbuild": [[CON, ROW]], "ball_clear": True}, "dur": 0}, {"wait": 0.2},
             {"setup": {"build": [[CON2, ROW, "Clockwork", 1]], "machine_set": [[GX, ROW, {"score": 0}]],
                        "ball": [[BALL * TILE + 8, FLOOR - 5.5]],
                        "teleport": [[KIR] + stand(CON2 + 1, ROW + 1)]}, "dur": 0}, {"wait": 0.3}, {"face": -1}])
    pult = Console(take, kir, (CON2, ROW))
    pult.open()
    pult.click("cmd:%d" % STEP, 0.3)
    pult.click("cmd:%d" % KICK, 0.3)
    got = pult.tape()
    if got != "шаг, пни":
        take.note("ленту «шаг, пни» на новом пульте поставил режиссёр: в окне было", got)
        kir.act([{"setup": {"machine_set": [[CON2, ROW, {"tape": [STEP, KICK]}]]}, "dur": 0}, {"wait": 0.2}])
    pult.close()
    kir.act([{"wait": 0.4}])
    st2 = probe("дальше")
    take.note("новая расстановка: котик", st2["cat"], "мяч", st2["ball"], "счёт", st2["score"], "лента", st2["tape"])
    take.mark(kir, "дальше")
    kir.act([{"wait": 3.0}])
    # 5. Та же лента «шаг, пни» с клетки дальше: котик шагает и снова встаёт — «нет мячика» (стык с началом).
    ack = pult.open()
    take.mark(kir, "окно3", ack)
    pult.click("run", 0.25)
    take.mark(kir, "пуск3")
    pult.close()
    seen = watch(lambda r: r["state"] == 3 or (r["state"] == 2 and (r["score"] or 0) > 0), 4.0, "пуск3")
    take.facts["fail3"] = seen[-1]
    take.mark(kir, "отказ3")
    take.note("«шаг, пни» с клетки дальше: состояние", seen[-1]["state"], "причина", seen[-1]["why"],
              "котик", seen[-1]["cat"])
    kir.act([{"wait": 3.5}])
    # 6. Запасной Short: котик на место (две пустые клетки), Кир вставляет второй «шаг» — «шаг, шаг, пни».
    pult.open()
    pult.click("home", 0.35)
    pult.close()
    kir.act([{"wait": 0.8}])
    st3 = probe("две клетки")
    take.mark(kir, "две клетки")
    take.note("на месте: котик", st3["cat"], "мяч", st3["ball"], "счёт", st3["score"])
    kir.act([{"wait": 3.6}])
    ack = pult.open()
    take.mark(kir, "окно4", ack)
    kir.act([{"wait": 0.4}])
    pult.caret_start()
    pult.click("cmd:%d" % STEP, 0.45)
    got = pult.tape()
    take.mark(kir, "шаг2")
    if got != "шаг, шаг, пни":
        take.note("ленту «шаг, шаг, пни» поставил режиссёр: в окне было", got)
        kir.act([{"setup": {"machine_set": [[CON2, ROW, {"tape": [STEP, STEP, KICK]}]]}, "dur": 0}, {"wait": 0.2}])
    kir.act([{"wait": 0.45}])
    pult.click("run", 0.25)
    take.mark(kir, "пуск4")
    pult.close()
    seen = watch(lambda r: (r["score"] or 0) >= 1, 7.0, "пуск4")
    take.facts["goal2"] = seen[-1]
    kick2 = next((r for r in seen if r["ball_by"] == "Clockwork"), None)
    take.facts["kick2_frame"] = kick2["frame"] if kick2 else None
    take.mark(kir, "гол2")
    take.note("«шаг, шаг, пни»: счёт", seen[-1]["score"], "бил", seen[-1]["ball_by"], "лента", seen[-1]["tape"])
    jump(kir, 2)
    seen = watch(lambda r: r["flash"] is False, 3.0, "гол2")
    take.mark(kir, "счёт2")
    kir.act([{"wait": 3.0}])
    take.mark(kir, "конец")
    ok1 = take.facts["fail1"].get("why") == "нет мячика" and take.facts["goal"].get("score") == 1
    ok2 = take.facts["goal2"].get("score") == 1
    take.note("ИТОГ ДУБЛЯ: «пни» — отказ «нет мячика», «шаг, пни» — гол 1;", ok1,
              "запасной «шаг, шаг, пни» — гол 1:", ok2)


SCENES = {"v01": v01}


def v02(take, kir, tim, climb=2.4, drift=0.0, ledge_side=0):
    """Лифт без кнопки. Две резиновые стенки по 18 блоков (столбцы X и X+4), между ними три клетки, пол обычный,
    верх открыт; справа от верха — дощатая площадка (цель). Кир стартует посередине, без крыльев. Дубли: только D;
    затем дважды пробел и D (первый взлёт — для начала Reel, второй — основной). Тим стоит на земле левее трубы."""
    X, ROW, HEIGHT = 368, 41, 18
    TOP = ROW - HEIGHT + 1                # верхний блок стенок (ряд 24)
    MID, TIM_X = X + 2, X - 3
    LEDGE = list(range(X + 5, X + 9)) if ledge_side > 0 else list(range(X - 4, X)) if ledge_side < 0 else []
    CENTER, ZOOM = 371.0, 3.0             # кадр 1080×1920, 48 px на клетку: труба, площадка и Тим
    FLOOR = (ROW + 1) * TILE
    GROUND_Y = 1290                       # линия земли на холсте: реплики — на земле, ниже действия
    CAM_Y = FLOOR - (GROUND_Y - 960) / ZOOM
    RECT = [X - 6, TOP - 6, X + 10, ROW + 1]
    keys = take.facts.setdefault("keys", [])

    def probe(label=None):
        ack = kir.act([{"setup": {"vprobe": RECT}, "dur": 0}, {"wait": 0.03}])
        rows = ack.get("mprobe") or []
        hero = next((r for r in rows if r.get("kind") == "Hero"), {})
        track = next((r.get("rows") for r in rows if r.get("kind") == "Track"), [])
        row = {"frame": ack["start_frame"], "hero": hero, "cam": (ack.get("status") or {}).get("cam")}
        if label:
            row["label"] = label
            take.facts.setdefault("events", []).append(row)
        return row, track

    def press(label, steps, track_s):
        """Клавиши героя одним батчем: steps — [(коды, секунды)]. Кадры нажатий — в журнал клавиш (по ним монтаж
        зажигает подсветку). След героя пишется track_s секунд."""
        kir.act([{"setup": {"track": track_s}, "dur": 0}])
        acts = [{"keys": {str(c): True for c in codes}, "dur": sec} for codes, sec in steps]
        ack = kir.act(acts + [{"wait": max(0.05, track_s - sum(s for _, s in steps))}])
        at = ack["start_frame"]
        for codes, sec in steps:
            keys.append({"label": label, "keys": codes, "from": at, "to": at + round(sec * 30)})
            at += round(sec * 30)
        row, track = probe(label)
        take.facts.setdefault("tracks", {})[label] = track
        return row, track

    prepare(kir, tim)
    kir.act([{"setup": {"invuln": 1.0e9}, "dur": 0}])
    near = [n["idx"] for n in kir.status().get("npcs", []) if abs(n["cell"][0] - CENTER) < 45]
    walls = [[x, y, PD.T["RUBBER"]] for x in (X, X + 4) for y in range(TOP, ROW + 1)]
    ledge = [[x, TOP, PD.T["PLANKS"]] for x in LEDGE]
    air = [[x, y, PD.T["AIR"]] for x in range(X - 5, X + 11) for y in range(TOP - 12, ROW + 1)
           if not (x in (X, X + 4) and TOP <= y <= ROW) and not (x in LEDGE and y == TOP)]
    # Дом жителя Мурграда стоит за трубой и рисуется поверх неё — у хоста (кадр) его нет, мир не меняется.
    kir.act([{"setup": {"hide": {"plants": [X - 20, X + 16], "classes": ["LianaLayer", "VillageHouse"]}}, "dur": 0},
             {"setup": {"npc_hide": near}, "dur": 0},
             {"setup": {"set": air + walls + ledge}, "dur": 0}, {"wait": 0.3},
             {"setup": {"teleport": [[KIR] + stand(MID, ROW + 1), [TIM] + stand(TIM_X, ROW + 1)]}}, {"wait": 0.6},
             {"face": 1}])
    tim.soft([{"face": 1}])
    kir.act([{"setup": {"cam": {"at": [CENTER * TILE, CAM_Y], "zoom": ZOOM, "smooth": 0, "now": True}}, "dur": 0},
             {"wait": 0.6}])
    st, _ = probe("площадка")
    take.facts["layout"] = {"X": X, "ROW": ROW, "TOP": TOP, "MID": MID, "LEDGE": LEDGE, "TIM_X": TIM_X,
                            "center": CENTER, "zoom": ZOOM, "cam_y": CAM_Y, "ground_y": GROUND_Y}
    take.note("площадка: стенки", [X, X + 4], "ряды", [TOP, ROW], "площадка", LEDGE, "Кир", st["hero"], "камера", st["cam"])

    take.mark(kir, "старт")
    kir.act([{"wait": 2.0}])
    # 1. Только D: Кир упирается в резиновую стенку справа — его отбрасывает, он остаётся внизу.
    take.mark(kir, "только D")
    before, _ = probe()
    after, track = press("только D", [((68,), 1.4)], 1.9)
    hb, ha = before["hero"], after["hero"]
    take.facts["d_only"] = {"wall_bounces": ha.get("wall_bounces", 0) - hb.get("wall_bounces", 0),
                            "rise_px": round(hb["at"][1] - min(r[2] for r in track), 1) if track else None,
                            "end": ha.get("at")}
    take.note("только D: отскоков от стен", take.facts["d_only"]["wall_bounces"], "подъём, px",
              take.facts["d_only"]["rise_px"], "Кир в конце", ha.get("at"))
    kir.act([{"wait": 0.8}, {"goto": [MID, ROW], "max": 3}, {"face": 1}, {"wait": 1.6}])
    # 2. Пробел и D — дважды из той же точки: стенки подкидывают Кира зигзагом, наверху он уходит вправо на площадку.
    for n in (1, 2):
        label = f"взлёт{n}"
        take.mark(kir, f"старт{n}")
        before, _ = probe()
        steps = [((32, 68), climb)] + ([((68,), drift)] if drift > 0 else [])
        after, track = press(label, steps, climb + drift + 1.2)
        hb, ha = before["hero"], after["hero"]
        top_y = min(r[2] for r in track) if track else None
        wb = [r for k, r in enumerate(track) if k and r[3] != track[k - 1][3]]
        out = next((r for r in track if r[2] + 11.0 < TOP * TILE), None)
        land = next((r for r in track if out and r[0] > out[0] and r[4]), None)
        take.facts[label] = {"wall_bounces": ha.get("wall_bounces", 0) - hb.get("wall_bounces", 0),
                             "rise_cells": round((hb["at"][1] - top_y) / TILE, 1) if top_y is not None else None,
                             "bounce_frames": [r[0] for r in wb], "out_frame": out[0] if out else None,
                             "land_frame": land[0] if land else None, "land_at": land[1:3] if land else None,
                             "end": ha.get("at"), "ground": ha.get("ground")}
        take.note(label, "отскоков от стен", take.facts[label]["wall_bounces"], "подъём, клеток",
                  take.facts[label]["rise_cells"], "над стенками с кадра", take.facts[label]["out_frame"],
                  "приземлился", take.facts[label]["land_at"], "в конце", ha.get("at"))
        take.mark(kir, f"наверху{n}")
        kir.act([{"wait": 2.2 if n == 1 else 3.0}])
        if n == 1:
            kir.act([{"setup": {"teleport": [[KIR] + stand(MID, ROW + 1)]}, "dur": 0}, {"wait": 0.5}, {"face": 1},
                     {"wait": 1.8}])
    take.mark(kir, "конец")
    ok = all((take.facts[f"взлёт{n}"]["rise_cells"] or 0) >= 16 and take.facts[f"взлёт{n}"]["wall_bounces"] >= 6
             for n in (1, 2))
    take.note("ИТОГ ДУБЛЯ: только D — подъёма нет:", (take.facts["d_only"]["rise_px"] or 0) < 8,
              "; пробел и D — не меньше 16 клеток и 6 отскоков:", ok)


v02.RES = "1080x1920"
SCENES["v02"] = v02


def v03_recon(take, kir, tim):
    """Разведка Ёлочного леса: ели с белкой у лагеря, рельеф, растения."""
    prepare(kir, tim)
    st = kir.status()
    me = (st.get("player") or {})
    ack = kir.act([{"setup": {"sqprobe": [0, 0, 100000, 0]}, "dur": 0}, {"wait": 0.05}])
    trees = [m for m in ack.get("mprobe") or [] if m.get("kind") == "SquirrelTree"]
    take.facts["player"] = me
    take.facts["trees"] = trees
    take.note("герой", me.get("cell"), me.get("pos"), "елей с белкой", len(trees))
    cx = int((me.get("cell") or [0, 0])[0])
    near = sorted(trees, key=lambda t: abs(t["cell"][0] - cx))[:8]
    for t in near:
        x = t["cell"][0]
        rows = PD.probe(kir, [x - 12, t["cell"][1] - 16, x + 12, t["cell"][1] + 3])
        t["probe"] = rows
        take.note("ель", t["index"], "клетка", t["cell"], "белка", t["sq"], "вариант", t["variant"])
    take.facts["near"] = near
    plants = ((st.get("diag") or {}).get("tiles") or {}).get("plants") or []
    take.facts["plants"] = [p for p in plants if abs(p["cell"][0] - cx) < 120]


v03_recon.BIOME = "forest"
SCENES["v03_recon"] = v03_recon


def v03(take, kir, tim, hud=False):
    """Белка даёт сдачу. Ёлочный лес, ель с белкой у лагеря (растение 73, клетка 344, стоит на ряду 40); справа —
    ступенька (ряд 39): Кир на ней — его мордочка на высоте белки на нижней лапе. Кир входит в кадр с пустой лапой
    (белка удирает на макушку), берёт шишку (белка спускается), дважды жмёт E с промежутком. E достаётся ближайшему
    растению — колосок и гнездо у ног убраны с площадки. HUD у хоста скрыт: подсказку и сообщения игры монтаж берёт
    из ответов игры. Тим — за кадром."""
    TREE_X, BASE = 359, 41                # ель 21 с белкой: справа от неё других растений нет
    STOP, FROM, TIM_X = 361, 366, 370
    PAD = list(range(STOP, FROM + 2))     # ровный пол справа от ели на уровне её корней (E достаёт до ели с 361)
    CENTER, ZOOM = 361.2, 4.0             # кадр 540×960 ×2: 128 px на клетку, котик 176 px, белка ~80 px
    LINE_Y = 600                          # основание ели в кадре записи (на холсте — 1200); реплики ниже рамки цели E
    CAM_Y = BASE * TILE - (LINE_Y - 480) / ZOOM
    CONE, MUSH = PD.I["SEED_SPRUCE"], PD.I["MUSHROOM"]
    aim = [TREE_X * TILE + 8.5, BASE * TILE - 10.0]      # Plant.reach_point() ели

    def inv():
        slots = (kir.status().get("inv") or {}).get("slots") or []
        return {"cones": sum(s["n"] for s in slots if s["item"] == CONE),
                "mush": sum(s["n"] for s in slots if s["item"] == MUSH)}

    def probe(label=None):
        ack = kir.act([{"setup": {"vprobe": [TREE_X - 8, BASE - 12, TREE_X + 12, BASE + 2],
                                  "sqprobe": [TREE_X - 1, 0, TREE_X + 1, 0]}, "dur": 0}, {"wait": 0.03}])
        rows = ack.get("mprobe") or []
        tree = next((r for r in rows if r.get("kind") == "SquirrelTree"), {})
        notes = next((r for r in rows if r.get("kind") == "Notes"), {})
        hero = next((r for r in rows if r.get("kind") == "Hero"), {})
        st = ack.get("status") or {}
        row = {"frame": ack["start_frame"], "sq": tree.get("sq"), "tree": tree.get("index"), "hint": notes.get("hint"),
               "notes": (notes.get("texts") or [])[-3:], "hero": hero.get("at"), "selected": (st.get("inv") or {}).get("selected"),
               "cam": st.get("cam"), "tree_at": tree.get("at")}
        row.update(inv())
        if label:
            row["label"] = label
            take.facts.setdefault("events", []).append(row)
        return row

    def watch(label, seconds):
        seen = []
        for _ in range(int(seconds / 0.2)):
            seen.append(probe())
            kir.act([{"wait": 0.15}])
        take.facts.setdefault("watch", {})[label] = [{k: r[k] for k in ("frame", "sq", "hint", "cones", "mush")} for r in seen]
        return seen

    kir.act([{"setup": {"time": 0.30, "freeze": True, "rested": True, "fog": False, "peace": True, "clear_inv": True,
                        "quiet_card": True, "decor": False, "invuln": 1.0e9}}]
            + ([] if hud else [{"setup": {"hud_ghost": True}, "dur": 0}]))
    tim.act([{"setup": {"fog": False, "quiet_card": True}}, {"hud": False}])
    near = [n["idx"] for n in kir.status().get("npcs", []) if abs(n["cell"][0] - CENTER) < 45]
    # Корова и соседние растения у края кадра — у хоста их нет. Ровный пол справа — декорация (блоки земли).
    pad = [[x, BASE, PD.T["GRASS"]] for x in PAD] + [[x, y, PD.T["DIRT"]] for x in PAD for y in range(BASE + 1, BASE + 5)]
    pad += [[x, y, PD.T["AIR"]] for x in PAD for y in range(BASE - 10, BASE)]
    off = kir.act([{"setup": {"hide": {"plants": [TREE_X - 12, TREE_X - 2], "classes": ["LianaLayer"]}}, "dur": 0},
                   {"setup": {"plants_off": {"cols": [TREE_X - 3, TREE_X + 12], "keep": [21]}}, "dur": 0}, {"wait": 0.05}])
    take.note("растения убраны с площадки:", next((m.get("gone") for m in off.get("mprobe") or [] if m.get("kind") == "PlantsOff"), []))
    kir.act([{"setup": {"npc_hide": near}, "dur": 0},
             {"setup": {"set": pad}, "dur": 0}, {"wait": 0.2},
             {"setup": {"give": [[KIR, CONE, 2]],
                        "teleport": [[KIR] + stand(FROM, BASE), [TIM] + stand(TIM_X, BASE)]}}, {"wait": 0.5},
             {"keys": {"50": True}, "dur": 0.1}, {"wait": 0.2}, {"face": -1}])
    tim.soft([{"face": -1}])
    kir.act([{"setup": {"cam": {"at": [CENTER * TILE, CAM_Y], "zoom": ZOOM, "smooth": 0, "now": True}}, "dur": 0},
             {"wait": 1.0}])
    st0 = probe("площадка")
    if st0.get("tree_at"):
        aim[0], aim[1] = st0["tree_at"][0], st0["tree_at"][1] - 10.0
    take.facts["layout"] = {"tree_x": TREE_X, "base": BASE, "stop": STOP, "from": FROM, "center": CENTER, "zoom": ZOOM,
                            "cam_y": CAM_Y, "line_y": LINE_Y}
    take.note("ель", st0["tree"], "белка", st0["sq"], "шишек", st0["cones"], "грибов", st0["mush"], "в лапе слот",
              st0["selected"], "подсказка", st0["hint"], "камера", st0["cam"])

    take.mark(kir, "старт")
    kir.act([{"wait": 1.5}])
    # 1. С пустой лапой к ели — белка удирает на макушку.
    take.mark(kir, "подход")
    kir.act([{"goto": [STOP, BASE - 1], "max": 4}, {"face": -1}])
    take.mark(kir, "у ели")
    kir.act([{"wait": 0.2}])
    seen = watch("удирает", 2.6)
    take.facts["flee"] = seen[-1]
    take.note("пустая лапа у ели: белка", seen[-1]["sq"], "подсказка", seen[-1]["hint"])
    # 2. Шишка в лапу — белка спускается на нижнюю лапу и смотрит на Кира, подсказка «угостить».
    ack = kir.act([{"select": CONE}, {"wait": 0.1}])
    take.mark(kir, "шишка", ack)
    seen = watch("спускается", 3.0)
    take.facts["down"] = seen[-1]
    take.note("шишка в лапе: белка", seen[-1]["sq"], "подсказка", seen[-1]["hint"])
    # 3. Первое E — белка берёт шишку и сбрасывает гриб.
    before = probe()
    ack = kir.act([{"keys": {"69": True}, "dur": 0.12}, {"wait": 0.3}])
    take.mark(kir, "E1", ack)
    after = probe("E1")
    take.facts["feed1"] = {"before": {k: before[k] for k in ("cones", "mush")}, "after": {k: after[k] for k in ("cones", "mush")},
                           "notes": after["notes"], "hint": after["hint"]}
    take.note("первое E: шишек", before["cones"], "→", after["cones"], "грибов", before["mush"], "→", after["mush"], after["notes"])
    kir.act([{"wait": 2.4}])
    # 4. Второе E сразу — «ещё грызёт», запас прежний.
    before = probe()
    ack = kir.act([{"keys": {"69": True}, "dur": 0.12}, {"wait": 0.3}])
    take.mark(kir, "E2", ack)
    after = probe("E2")
    take.facts["feed2"] = {"before": {k: before[k] for k in ("cones", "mush")}, "after": {k: after[k] for k in ("cones", "mush")},
                           "notes": after["notes"], "hint": after["hint"]}
    take.note("второе E: шишек", before["cones"], "→", after["cones"], "грибов", before["mush"], "→", after["mush"], after["notes"])
    kir.act([{"wait": 5.6}])            # хвост: крупный план белки после отказа
    take.mark(kir, "конец")
    f1, f2 = take.facts["feed1"], take.facts["feed2"]
    ok1 = f1["after"]["cones"] == f1["before"]["cones"] - 1 and f1["after"]["mush"] == f1["before"]["mush"] + 1
    ok2 = f2["after"] == f2["before"]
    take.note("ИТОГ ДУБЛЯ: первая сделка −1 шишка +1 гриб:", ok1, "; вторая сразу — запас прежний:", ok2)


v03.RES = "540x960"
v03.BIOME = "forest"
SCENES["v03"] = v03


def v04(take, kir, tim, worm_x=355.0, burrow_x=366):
    """Два яблока, три сердца. Мурград (луг), день. Дикий червь без сердечек (поставлен режиссёром, как в
    сценарии worm_pet), у Кира своя пустая нора (ставит её сам, ПКМ) и два яблока — любимое лакомство края.
    Яблоко в лапе — червь подползает; E — два сердечка; дожевал — второе E — три; червь уходит в нору."""
    ROW = 41
    KIR_X, TIM_X = 362, 373
    CENTER, ZOOM = 361.2, 4.0             # кадр 1080×1920: 64 px на клетку, червь, Кир и нора в одном плане
    FLOOR = (ROW + 1) * TILE
    GROUND_Y = 1190                       # линия поля на холсте; реплики — ниже, на земле
    CAM_Y = FLOOR - (GROUND_Y - 960) / ZOOM
    APPLE, BURROW = PD.I["APPLE"], PD.I["WORM_BURROW"]
    RECT = [KIR_X - 14, ROW - 6, KIR_X + 12, ROW + 2]

    def probe(label=None):
        ack = kir.act([{"setup": {"vprobe": RECT}, "dur": 0}, {"wait": 0.03}])
        rows = ack.get("mprobe") or []
        worm = next((r for r in rows if r.get("kind") == "Worm"), {})
        hole = next((r for r in rows if r.get("kind") == "Burrow"), {})
        notes = next((r for r in rows if r.get("kind") == "Notes"), {})
        hero = next((r for r in rows if r.get("kind") == "Hero"), {})
        slots = ((ack.get("status") or {}).get("inv") or {}).get("slots") or []
        row = {"frame": ack["start_frame"], "worm": worm.get("at"), "hearts": worm.get("hearts"), "wstate": worm.get("state"),
               "walive": worm.get("alive"), "burrow": hole, "notes": (notes.get("texts") or [])[-3:], "hero": hero.get("at"),
               "apples": sum(s["n"] for s in slots if s["item"] == APPLE)}
        if label:
            row["label"] = label
            take.facts.setdefault("events", []).append(row)
        return row

    def watch(label, seconds, until=None):
        seen = []
        for _ in range(int(seconds / 0.15)):
            r = probe()
            seen.append(r)
            if until and until(r):
                break
            kir.act([{"wait": 0.1}])
        take.facts.setdefault("watch", {})[label] = [{k: r[k] for k in ("frame", "worm", "hearts", "wstate", "apples")}
                                                     for r in seen]
        return seen

    kir.act([{"setup": {"time": 0.30, "freeze": True, "rested": True, "fog": False, "peace": True, "clear_inv": True,
                        "quiet_card": True, "decor": False, "invuln": 1.0e9}}, {"hud": False}])
    tim.act([{"setup": {"fog": False, "quiet_card": True}}, {"hud": False}])
    near = [n["idx"] for n in kir.status().get("npcs", []) if abs(n["cell"][0] - CENTER) < 45]
    kir.act([{"setup": {"hide": {"plants": [KIR_X - 14, KIR_X + 14], "classes": ["LianaLayer", "VillageHouse"]}}, "dur": 0},
             {"setup": {"npc_hide": near}, "dur": 0},
             {"setup": {"give": [[KIR, BURROW, 1], [KIR, APPLE, 2]],
                        "teleport": [[KIR] + stand(KIR_X, ROW + 1), [TIM] + stand(TIM_X, ROW + 1)]}}, {"wait": 0.5}])
    tim.soft([{"face": -1}])
    # Своя нора: Кир ставит её сам, ПКМ (нора помнит хозяина).
    ack = kir.act([{"place": [[burrow_x, ROW]], "item": BURROW}, {"wait": 0.3}])
    fails = [f for m_ in ack.get("macro", []) for f in m_.get("fail", [])]
    if fails:
        take.note("нору поставил режиссёр:", fails)
        kir.act([{"setup": {"build": [[burrow_x, ROW, "WormBurrow", 0]]}, "dur": 0}, {"wait": 0.2}])
    kir.act([{"select": APPLE}, {"wait": 0.2}, {"face": -1}])
    kir.act([{"setup": {"cam": {"at": [CENTER * TILE, CAM_Y], "zoom": ZOOM, "smooth": 0, "now": True}}, "dur": 0},
             {"wait": 0.4}])
    kir.act([{"setup": {"worm_spawn": {"at": [worm_x * TILE + 8, FLOOR - 8], "seed": 11}}, "dur": 0}, {"wait": 0.3}])
    st0 = probe("площадка")
    take.facts["layout"] = {"kir_x": KIR_X, "burrow_x": burrow_x, "row": ROW, "center": CENTER, "zoom": ZOOM,
                            "cam_y": CAM_Y, "ground_y": GROUND_Y}
    take.note("червь", st0["worm"], "сердечек", st0["hearts"], "нора", st0["burrow"], "яблок", st0["apples"])
    take.mark(kir, "старт")
    # 1. Яблоко в лапе — червь чует его и подползает; не кусает.
    seen = watch("подползает", 9.0, until=lambda r: r["worm"] and r["hero"] and abs(r["worm"][0] - r["hero"][0]) < 30)
    take.mark(kir, "рядом")
    take.note("червь рядом:", seen[-1]["worm"], "Кир", seen[-1]["hero"], "состояние", seen[-1]["wstate"])
    kir.act([{"wait": 3.0}])               # встреча: червь ждёт угощения (обижается только через 10 с)
    # 2. Первое E — два сердечка (любимое лакомство края).
    ack = kir.act([{"keys": {"69": True}, "dur": 0.15}, {"wait": 0.25}])
    take.mark(kir, "E1", ack)
    r1 = probe("E1")
    take.note("первое E: сердечек", r1["hearts"], "яблок", r1["apples"], r1["notes"])
    seen = watch("жуёт1", 3.2, until=lambda r: r["wstate"] != 5)
    take.mark(kir, "дожевал")
    kir.act([{"wait": 1.2}])
    # 3. Второе E — три сердечка; дожевал — уходит в нору.
    ack = kir.act([{"keys": {"69": True}, "dur": 0.15}, {"wait": 0.25}])
    take.mark(kir, "E2", ack)
    r2 = probe("E2")
    take.note("второе E: сердечек", r2["hearts"], "яблок", r2["apples"], r2["notes"])
    seen = watch("в нору", 5.0, until=lambda r: (r["burrow"] or {}).get("has_worm"))
    take.mark(kir, "дома")
    r3 = probe("дома")
    take.note("нора после:", r3["burrow"], "дикий червь жив:", r3["walive"], r3["notes"])
    kir.act([{"wait": 5.0}])
    take.mark(kir, "конец")
    ok = r1["hearts"] == 2 and r2["hearts"] == 3 and (r3["burrow"] or {}).get("has_worm") and r3["apples"] == 0
    take.facts["result"] = {"hearts1": r1["hearts"], "hearts2": r2["hearts"], "burrow_before": st0["burrow"],
                            "burrow_after": r3["burrow"], "apples_left": r3["apples"], "notes": r3["notes"]}
    take.note("ИТОГ ДУБЛЯ: одно яблоко — 2 сердечка, второе — 3, червь дома с именем:", ok)


v04.RES = "1080x1920"
SCENES["v04"] = v04


def v05(take, kir, tim, x=360, control_x=384):
    """Как вырастить радугу. Один новый росток на траве (Кир сажает сам, ПКМ), над ним свободная клетка; горелка
    в трёх клетках левее светит в него вправо. Кир заправляет её углём (красный), на 33 % роста меняет топливо на
    медную руду (зелёный), на 66 % — на кристалл (синий), до раскрытия. Границы — по накопленному росту из игры.
    Контроль: правее, вне кадра, такой же росток под одним синим лучом (горелку заправил режиссёр)."""
    ROW = 41
    BURNER, BUD, KIR_X = x, x + 3, x - 1
    CENTER, ZOOM = x + 1.6, 4.0           # кадр 540×960 ×2: 128 px на клетку
    FLOOR = (ROW + 1) * TILE
    LINE_Y = 620                          # линия поля в кадре записи (на холсте 1240)
    CAM_Y = FLOOR - (LINE_Y - 480) / ZOOM
    I_ = PD.I
    RECT = [x - 4, ROW - 6, control_x + 6, ROW + 1]

    def probe(label=None):
        ack = kir.act([{"setup": {"vprobe": RECT}, "dur": 0}, {"wait": 0.03}])
        rows = ack.get("mprobe") or []
        buds = {tuple(r["cell"]): r for r in rows if r.get("kind") == "Bud"}
        burners = {tuple(r["cell"]): r for r in rows if r.get("kind") == "Burner"}
        notes = next((r for r in rows if r.get("kind") == "Notes"), {})
        row = {"frame": ack["start_frame"], "bud": buds.get((BUD, ROW), {}), "burner": burners.get((BURNER, ROW), {}),
               "control": buds.get((control_x + 3, ROW), {}), "notes": (notes.get("texts") or [])[-2:]}
        if label:
            row["label"] = label
            take.facts.setdefault("events", []).append(row)
        return row

    growth = take.facts.setdefault("growth", [])

    def grow_until(target, limit):
        """Ждать, пока рост ростка не дойдёт до target (доля): шаг опроса меньше у границы."""
        last = probe()
        t_spent = 0.0
        while (last["bud"].get("grow") or 0.0) < target and (last["bud"].get("bloom") or 0) == 0 and t_spent < limit:
            g = last["bud"].get("grow") or 0.0
            step = 1.0 if target - g > 0.02 else 0.12
            kir.act([{"wait": step}])
            t_spent += step
            last = probe()
            b = last["bud"]
            growth.append([last["frame"], b.get("grow"), b.get("share"), b.get("lit"), b.get("bloom")])
        return last

    def fuel(item, label):
        ack = kir.act([{"select": item}, {"wait": 0.05}, {"keys": {"69": True}, "dur": 0.12}, {"wait": 0.25}])
        take.mark(kir, label, ack)
        r = probe(label)
        take.note(label, "горелка", r["burner"], "росток", r["bud"].get("grow"), r["bud"].get("share"), r["notes"][-1:])
        return r

    kir.act([{"setup": {"time": 0.30, "freeze": True, "rested": True, "fog": False, "peace": True, "clear_inv": True,
                        "quiet_card": True, "decor": False, "invuln": 1.0e9}}, {"hud": False}])
    tim.act([{"setup": {"fog": False, "quiet_card": True}}, {"hud": False}])
    near = [n["idx"] for n in kir.status().get("npcs", []) if abs(n["cell"][0] - CENTER) < 60]
    flat = [[c, ROW + 1, PD.T["GRASS"]] for c in range(x - 6, control_x + 8)]
    flat += [[c, y, PD.T["DIRT"]] for c in range(x - 6, control_x + 8) for y in range(ROW + 2, ROW + 4)]
    flat += [[c, y, PD.T["AIR"]] for c in range(x - 6, control_x + 8) for y in range(ROW - 8, ROW + 1)]
    kir.act([{"setup": {"hide": {"plants": [x - 12, control_x + 12], "classes": ["LianaLayer", "VillageHouse"]}}, "dur": 0},
             {"setup": {"plants_off": {"cols": [x - 6, control_x + 8]}}, "dur": 0},
             {"setup": {"npc_hide": near}, "dur": 0},
             {"setup": {"set": flat}, "dur": 0}, {"wait": 0.2},
             {"setup": {"give": [[KIR, I_["LIGHT_BUD"], 1], [KIR, I_["COAL"], 8], [KIR, I_["COPPER_ORE"], 8],
                                 [KIR, I_["CRYSTAL"], 4]],
                        "teleport": [[KIR] + stand(KIR_X, ROW + 1), [TIM] + stand(control_x - 3, ROW + 1)]}},
             {"wait": 0.5},
             {"setup": {"build": [[BURNER, ROW, "Burner", 0], [control_x, ROW, "Burner", 0]]}, "dur": 0}, {"wait": 0.2}])
    tim.soft([{"face": 1}])
    # Росток: Кир сажает сам (ПКМ) — росток его; контрольный — режиссёр, вне кадра.
    ack = kir.act([{"place": [[BUD, ROW]], "item": I_["LIGHT_BUD"]}, {"wait": 0.3}])
    fails = [f for m_ in ack.get("macro", []) for f in m_.get("fail", [])]
    if fails:
        take.note("росток поставил режиссёр:", fails)
        kir.act([{"setup": {"build": [[BUD, ROW, "LightBud", 0]]}, "dur": 0}, {"wait": 0.2}])
    kir.act([{"setup": {"build": [[control_x + 3, ROW, "LightBud", 0]]}, "dur": 0}, {"wait": 0.2},
             {"face": 1}])
    kir.act([{"setup": {"cam": {"at": [CENTER * TILE, CAM_Y], "zoom": ZOOM, "smooth": 0, "now": True}}, "dur": 0},
             {"wait": 0.5}])
    st0 = probe("площадка")
    take.facts["layout"] = {"burner": BURNER, "bud": BUD, "kir": KIR_X, "row": ROW, "center": CENTER, "zoom": ZOOM,
                            "cam_y": CAM_Y, "line_y": LINE_Y, "control": control_x}
    take.note("росток", st0["bud"], "горелка", st0["burner"], "контроль", st0["control"])
    take.mark(kir, "старт")
    kir.act([{"wait": 2.0}])
    # Контроль: синий луч с самого начала (кристаллы в топку — режиссёр).
    kir.act([{"setup": {"machine_set": [[control_x, ROW, {"fuel": [[I_["CRYSTAL"], 4]]}]]}, "dur": 0}, {"wait": 0.1}])
    # 1. Уголь — красный луч до трети роста.
    fuel(I_["COAL"], "уголь")
    r = grow_until(1.0 / 3.0 + 0.003, 200.0)
    take.facts["at_red_end"] = r["bud"]
    kir.act([{"wait": 0.05}])
    # 2. Медная руда — зелёный до двух третей.
    fuel(I_["COPPER_ORE"], "руда")
    r = grow_until(2.0 / 3.0 + 0.003, 200.0)
    take.facts["at_green_end"] = r["bud"]
    # 3. Кристалл — синий до раскрытия.
    fuel(I_["CRYSTAL"], "кристалл")
    r = grow_until(0.985, 200.0)
    take.facts["before_bloom"] = r["bud"]
    take.mark(kir, "перед раскрытием")
    take.note("перед раскрытием: радужный ли", r["bud"].get("rainbow_ready"), "доли", r["bud"].get("share"))
    seen = []
    for _ in range(60):
        r = probe()
        seen.append(r)
        if (r["bud"].get("bloom") or 0) != 0:
            break
        kir.act([{"wait": 0.1}])
    take.mark(kir, "раскрылся")
    r = probe("раскрылся")
    take.facts["bloom"] = r["bud"]
    take.note("раскрылся: цветок", r["bud"].get("bloom"), "(8 — радужный), доли", r["bud"].get("share"), r["notes"])
    kir.act([{"wait": 8.5}])               # перелив лепестков в реальном времени — с запасом на Reel
    take.mark(kir, "переливается")
    # Контроль: камера — к одноцветному ростку (отдельный план).
    for _ in range(40):
        c = probe()["control"]
        if (c.get("bloom") or 0) != 0:
            break
        kir.act([{"wait": 0.5}])
    kir.act([{"setup": {"cam": {"at": [(control_x + 1.6) * TILE, CAM_Y], "zoom": ZOOM, "smooth": 0, "now": True}},
              "dur": 0}, {"wait": 0.3}])
    take.mark(kir, "контроль")
    c = probe("контроль")["control"]
    take.facts["control"] = c
    take.note("контрольный росток под синим:", c)
    kir.act([{"wait": 3.0}])
    take.mark(kir, "конец")
    b = take.facts["bloom"]
    ok = b.get("bloom") == 8 and min(b.get("share") or [0]) >= 0.25 and (c.get("bloom") == 4)
    take.note("ИТОГ ДУБЛЯ: радужный цветок, каждой доли ≥ 25 %, контроль — синий:", ok)


v05.RES = "540x960"
SCENES["v05"] = v05


def v06(take, kir, tim):
    """Робот накормил пустой стол — стенд R04 заново (архивный дубль весь под репликами). Ряд: огонёк 352, мигалка
    353 (потом — нажимная плитка), пульт 354, котик 355, склад 356 (12 яблок), стол 358; лента «возьми, шаг, шаг,
    положи, кругом, шаг, шаг, кругом». Опыт 1 — пускает мигалка: три рейса при нуле гостей и отказ у пустого склада.
    Между опытами режиссёр останавливает пульт и возвращает яблоки на склад; мигалку Кир снимает сам (X) и сам кладёт
    коврик (ПКМ). Опыт 2 — никого, котик ждёт; Кир наступает на коврик — один рейс."""
    G = 41
    EMB, SLOT, CON, STORE, TABLE = 352, 353, 354, 356, 358
    TIM_X, KIR_X = 350, 351
    CENTER, ZOOM = 354.6, 3.0
    FLOOR = (G + 1) * TILE
    CAM_Y = FLOOR - 96.0 / ZOOM
    APPLE, PLATE = PD.I["APPLE"], PD.I["PLATE"]
    TAPE = [6, 1, 1, 7, 2, 1, 1, 2]                    # возьми, шаг, шаг, положи, кругом, шаг, шаг, кругом
    log = take.facts.setdefault("log", [])

    def read(label=None):
        ack = kir.act([{"setup": {"mprobe": [EMB, G, TABLE, G]}, "dur": 0}, {"wait": 0.05}])
        found = {tuple(m["cell"]): m for m in ack.get("mprobe") or []}
        pult, slot = found.get((CON, G)) or {}, found.get((SLOT, G)) or {}

        def apples(x):
            return int(((found.get((x, G)) or {}).get("items") or {}).get(str(APPLE), 0))

        row = {"frame": ack["start_frame"], "runs": int(pult.get("runs", 0)), "beam_runs": int(pult.get("beam_runs", 0)),
               "state": int(pult.get("state", 0)), "why": pult.get("why"), "cat": pult.get("cat"), "slot": slot.get("kind"),
               "pressed": slot.get("kind") == "Plate" and bool(slot.get("on")), "store": apples(STORE), "table": apples(TABLE)}
        if label:
            row["label"] = label
            take.facts.setdefault("events", []).append(row)
        return row

    def watch(until, limit):
        last = read()
        t = 0.0
        while not until(last) and t < limit:
            kir.act([{"wait": 0.1}])
            t += 0.15
            last = read()
            log.append([last[k] for k in ("frame", "runs", "beam_runs", "state", "store", "table", "pressed")])
        return last

    kir.act([{"setup": {"time": 0.30, "freeze": True, "rested": True, "fog": False, "peace": True, "clear_inv": True,
                        "quiet_card": True, "decor": False, "invuln": 1.0e9}}, {"hud": False}])
    tim.act([{"setup": {"fog": False, "quiet_card": True}}, {"hud": False}])
    near = [n["idx"] for n in kir.status().get("npcs", []) if abs(n["cell"][0] - CENTER) < 45]
    kir.act([{"setup": {"hide": {"plants": [TIM_X - 8, TABLE + 10], "classes": ["LianaLayer"]}}, "dur": 0},
             {"setup": {"npc_hide": near}, "dur": 0},
             {"setup": {"teleport": [[TIM] + stand(TIM_X, G + 1), [KIR] + stand(KIR_X, G + 1)], "give": [[KIR, PLATE, 1]],
                        "build": [[EMB, G, "Ember", 0], [SLOT, G, "Blinker", 2], [CON, G, "Clockwork", 0],
                                  [STORE, G, "Chest"], [TABLE, G, "Chest"]]}}, {"wait": 0.3},
             {"setup": {"machine_set": [[CON, G, {"tape": TAPE}]], "stock": [[STORE, G, APPLE, 12]]}}, {"wait": 0.5},
             {"face": 1}])
    tim.soft([{"face": 1}])
    kir.act([{"setup": {"cam": {"at": [CENTER * TILE, CAM_Y], "zoom": ZOOM, "smooth": 0, "now": True}}, "dur": 0},
             {"wait": 0.3}])
    first = read("стенд")
    take.note("стенд: котик", first["cat"], "склад", first["store"], "стол", first["table"], "перед пультом", first["slot"])
    take.facts["layout"] = {"emb": EMB, "slot": SLOT, "con": CON, "store": STORE, "table": TABLE, "center": CENTER,
                            "zoom": ZOOM, "cam_y": CAM_Y}
    take.mark(kir, "старт")
    kir.act([{"wait": 0.6}])
    # 1. По часам: огонёк получает уголь, мигалка пускает котика снова и снова.
    kir.act([{"setup": {"machine_set": [[EMB, G, {"coal": 8}]]}, "dur": 0}])
    take.mark(kir, "уголь")
    empty = watch(lambda r: r["state"] == 3 and r["store"] == 0, 45.0)
    take.mark(kir, "пусто")
    take.facts["clock"] = empty
    take.note("по часам: пусков", empty["runs"], "по лучу", empty["beam_runs"], "на столе", empty["table"], "на складе",
              empty["store"], "отказ", empty["why"])
    kir.act([{"wait": 2.5}])
    # 2. Между опытами. Сначала Кир снимает мигалку (X): луч огонька в пульте горит ровно — нового пуска нет.
    # Потом режиссёр: «стоп» на пульте (гаснет старый отказ) и яблоки — обратно на склад. Коврик Кир кладёт сам.
    ack = kir.act([{"goto": [KIR_X, G], "max": 3}, {"face": 1}, {"use": [SLOT, G], "key": 88}, {"wait": 0.4}])
    take.mark(kir, "снял мигалку", ack)
    gone = read()["slot"]
    if gone is not None:
        take.note("мигалку снял режиссёр, у Кира вышло:", gone)
        kir.act([{"setup": {"unbuild": [[SLOT, G]]}, "dur": 0}, {"wait": 0.2}])
    kir.act([{"wait": 0.4}, {"setup": {"machine_set": [[CON, G, {"run": False}]], "unstock": [[TABLE, G, APPLE, 0]],
                                       "stock": [[STORE, G, APPLE, 12]]}, "dur": 0}, {"wait": 0.3}])
    take.mark(kir, "вернул")
    ack = kir.act([{"place": [[SLOT, G]], "item": PLATE}, {"wait": 0.3}])
    fails = [f for m_ in ack.get("macro", []) for f in m_.get("fail", [])]
    if read()["slot"] != "Plate":
        take.note("коврик положил режиссёр:", fails)
        kir.act([{"setup": {"build": [[SLOT, G, "Plate"]]}, "dur": 0}, {"wait": 0.2}])
    kir.act([{"face": 1}])
    ready = read("коврик")
    take.mark(kir, "коврик")
    take.note("коврик на месте:", ready["slot"], "склад", ready["store"], "стол", ready["table"], "отказ", ready["why"])
    # 3. Никого на коврике — котик ждёт.
    calm0 = read()
    kir.act([{"wait": 3.2}])
    calm1 = read()
    take.facts["wait"] = {"runs_before": calm0["runs"], "runs_after": calm1["runs"], "table": calm1["table"]}
    take.mark(kir, "ждёт")
    # 4. Кир наступает на коврик — сигнал, один рейс.
    ack = kir.act([{"goto": [SLOT, G], "max": 4}, {"face": 1}])
    take.mark(kir, "наступил", ack)
    served = watch(lambda r: r["table"] >= 4 and r["state"] != 1, 15.0)
    take.mark(kir, "привёз")
    take.facts["guest"] = served
    take.note("гость: коврик нажат", served["pressed"], "на столе", served["table"], "пусков после коврика",
              served["runs"] - calm1["runs"])
    kir.act([{"wait": 2.5}])
    take.mark(kir, "конец")
    ok = (empty["table"] == 12 and empty["store"] == 0 and "пуст" in str(empty["why"])
          and calm1["runs"] == calm0["runs"] and served["table"] == 4)
    take.note("ИТОГ ДУБЛЯ: мигалка — 3 рейса при нуле гостей и отказ; коврик — ждёт, после шага — 1 рейс:", ok)


SCENES["v06"] = v06
