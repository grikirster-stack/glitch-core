"""Режиссёр научно-популярных серий: «Физика с котиками Мурры» (docs/video_physics/) и
«Информатика с котиками Мурры» (docs/video_informatics/).

    python3 tools/video/physics_director.py t09 --mode fast --quick   # проверка действий
    python3 tools/video/physics_director.py t09 --mode movie --take a1
    python3 tools/video/physics_director.py recon                      # карта площадки

Тим (хост, пишет видео) и Кир (клиент) по сети ставят опыт; рассказчица — без облачка.
Сцены серий — в tools/video/physics_episodes.py (информатика — informatics_episodes.py). Запись:
videos/<серия>/<ролик>/raw/<дубль>.avi и <дубль>_marks.json (кадры сцен и начала реплик) — для
physics_edit.py. Папку серии называет поле SERIES у класса ролика (physics_env.video_dir).

После дубля и после репетиции режиссёр читает журналы игры (tim.log и kira.log в рабочей папке серии).
Есть в них ошибки скриптов — дубль не засчитан: игра с такими ошибками идёт дальше, но часть её не работает.
Так бывает после слияния main с новым классом (class_name), пока не выполнен импорт:
godot --headless --path . --import. Ключ --allow-script-errors снимает запрет. Чтобы импорт шёл секунды,
режиссёр кладёт в videos/ пустой .gdignore: кадры монтажа Godot не разбирает.
"""
import argparse
import json
from pathlib import Path
import itertools
import math
import re
import sys
import time

sys.path.insert(0, str(Path(__file__).resolve().parent))
import physics_env as ENV  # noqa: E402  (подменяет пути Godot и ffmpeg)
import coop_director as CD  # noqa: E402
import resort_director as RD  # noqa: E402

ROOT, I, T = RD.ROOT, RD.I, RD.T
TIM, KIR = "Тим", "Кир"      # Кир — мальчик: ник над котиком и облачка (папка клиента — kira)
SEED = 31337
FPS = 30                     # кадров в секунду у записи: в кадрах считаются метки, крючок и кадры превью
TYPE_CPS = 24.0              # знаков в секунду печатает облачко (film_fx.gd): допечатанное стоит ещё секунду
G = 41                       # ряд, по которому ходят котики справа от лагеря (пол — ряд 42)
TILE_NAME = {v: k for k, v in T.items()}


def split_points(text, count, least=8, most=38, inner=8):
    """Где разрезать реплику на части (не меньше count): после конца фразы, двоеточия, тире или запятой.
    Знаки препинания важнее ровных долей; часть длиннее most знаков — это четыре секунды неподвижного облачка.
    Часть короче least знаков не нужна, а не последняя — ещё и не короче inner: её сменит следующая, и короткую
    не успеть прочесть. Возвращает номера знаков, с которых начинаются части после первой; резать негде — []."""
    fines = {}
    for match in re.finditer(r"[.!?…]+ |[:;] | — |, | ", text):
        token = match.group(0)
        fines[match.end()] = 0 if token[0] in ".!?…" else 6 if token[0] in ":; " and token != " " else \
            10 if token[0] == "," else 30
    best = None
    for parts in (count, count + 1):
        even = len(text) / parts
        for cuts in itertools.combinations(sorted(fines), parts - 1):
            bounds = (0,) + cuts + (len(text),)
            sizes = [len(text[a:b].strip()) for a, b in zip(bounds, bounds[1:])]
            if min(sizes) < least or min(sizes[:-1]) < inner:
                continue
            cost = (sum(fines[cut] for cut in cuts) + 2 * sum(max(0, size - most) for size in sizes)
                    + 0.5 * sum(abs(size - even) for size in sizes) + 8 * (parts - count))
            if best is None or cost < best[0]:
                best = (cost, list(cuts))
    return best[1] if best else []


class Shoot:
    """Один дубль: метки, реплики, журнал."""

    SPLIT_FROM = 4.0     # реплика котика от четырёх секунд показывается по частям: иначе кадр под ней стоит
    PART = 3.6           # часть облачка — в среднем не дольше 3,6 с голоса: печатается она полторы секунды
    GAP = 0.3            # на столько облачко исчезает перед новым: смену текста на месте в кадре почти не видно
    KEEP = 3.6           # заметка держится не дольше: она уже прочитана, а её уход — тоже движение в кадре

    def __init__(self, ep, quick):
        self.ep = ep
        self.vid = ENV.video_dir(ep)
        self.raw = self.vid / "raw"
        self.base = ENV.work_dir(ep)
        self.marks, self.vo, self.log, self.dur = [], [], [], {}
        self.quick = quick
        self.lines, self.speaker = {}, {}
        self.beats = None
        self.bubbles = []        # облачка дубля: [кадр, чьё, текст, срок в секундах, вид] — см. track

    def load_lines(self, lines, dur=None):
        """lines: {ключ: (кто, текст)}; кто — "n" (рассказчица), "t" (Тим), "k" (Кир). dur — длины реплик
        готового дубля: с ними файлы озвучки не читаются (preview_check.py)."""
        who = {"n": "", "t": TIM, "k": KIR}
        for key, (speaker, text) in lines.items():
            self.lines[key] = text
            self.speaker[key] = who[speaker]
            if dur is not None:
                self.dur[key] = dur.get(key, 0.0)
                continue
            path = self.vid / "voice" / f"{key}.mp3"
            self.dur[key] = 0.3 if self.quick else ENV.duration(path)

    def load_beats(self, beats):
        """Поле серии BEATS — {ключ реплики: правило}: что меняется в кадре под длинной репликой, чтобы он не
        стоял. Серия с этим полем показывает длинные реплики котиков по частям (границы режиссёр находит сам).
        Правило — список: строка — слова реплики, с которых начинается новая часть облачка (свои границы);
        (когда, текст[, кто]) — заметка слушателя: когда — секунда реплики или её слова, текст — что в облачке
        ("" — убрать прежнюю), кто — "t" или "k" (по умолчанию Тим) либо точка кадра (столбец, ряд): там заметка
        встаёт подписью, когда облачко котика закрыло бы стенд; пара точек — для широкого и вертикального кадра.
        False — реплику не делить."""
        self.beats = beats
        for key, rows in (beats or {}).items():
            if key not in self.lines:
                sys.exit(f"BEATS: в серии нет реплики {key}")
            for row in rows or []:
                phrase = row if isinstance(row, str) else row[0]
                if isinstance(phrase, str) and phrase not in self.lines[key]:
                    sys.exit(f"BEATS: в реплике {key} нет слов «{phrase}»")
                if isinstance(row, str):
                    continue
                who = row[2] if len(row) > 2 else "t"
                if isinstance(who, str):
                    if who not in ("t", "k"):
                        sys.exit(f"BEATS: в реплике {key} заметку показывает «t», «k» или точка кадра, а не «{who}»")
                    if {"t": TIM, "k": KIR}[who] == self.speaker[key]:
                        sys.exit(f"BEATS: в реплике {key} заметка стоит у самого говорящего")
                else:
                    points = who if isinstance(who[0], (tuple, list)) else [who]
                    if not all(len(point) == 2 for point in points) or len(points) > 2:
                        sys.exit(f"BEATS: в реплике {key} точка подписи — (столбец, ряд) или пара таких точек")

    @staticmethod
    def note_owner(who, portrait):
        """Чьё облачко у заметки: «t» и «k» — котики, точка (столбец, ряд) — подпись на этом месте кадра."""
        if isinstance(who, str):
            return {"t": TIM, "k": KIR}[who]
        point = who[-1 if portrait else 0] if isinstance(who[0], (tuple, list)) else who
        return f"@at:{point[0]:g},{point[1]:g}"

    def parts(self, key):
        """Части облачка реплики котика: [(секунда, текст), …]; короткая реплика — одна часть."""
        text, d = self.lines[key], self.dur[key]
        rule = (self.beats or {}).get(key, [])
        named = [row for row in rule or [] if isinstance(row, str)]
        if named:
            cuts = sorted(text.index(phrase) for phrase in named)
        elif rule is False or d < self.SPLIT_FROM:
            return [(0.0, text)]
        else:
            # Не последняя часть звучит не меньше 1,4 с: иначе её не успеть прочесть.
            cuts = split_points(text, math.ceil(d / self.PART), inner=math.ceil(1.4 * len(text) / d))
        bounds = [0] + cuts + [len(text)]
        return [(d * a / len(text), text[a:b].strip()) for a, b in zip(bounds, bounds[1:])]

    def beat_plan(self, key, portrait=False):
        """Что показать под репликой key: текст первого облачка говорящего, его срок и очередь облачков по
        часам игры (say_plan) — следующие части реплики и заметки слушателя из BEATS. Заметка в кадре одна:
        она уходит за треть секунды до следующей, через KEEP секунд или с концом реплики."""
        d, who, text = self.dur[key], self.speaker[key], self.lines[key]
        if self.beats is None or self.quick:
            return text, d + 0.8, []
        plan, life = [], d + 0.8
        if who:
            parts = self.parts(key)
            starts = [max(0.6, at - 0.15) for at, _ in parts[1:]] + [d]
            if len(parts) > 1:
                text, life = parts[0][1], starts[0] + 1.0
            for index, (_, part) in enumerate(parts[1:]):
                begin = starts[index]
                plan.append({"in": round(begin - self.GAP, 2), "who": who, "text": ""})
                plan.append({"in": round(begin, 2), "who": who, "text": part,
                             "t": round(starts[index + 1] - begin + 0.8, 2)})
        rows = []
        for row in self.beats.get(key) or []:
            if isinstance(row, str):
                continue
            when = row[0]
            if isinstance(when, str):
                when = max(0.0, d * self.lines[key].index(when) / len(self.lines[key]) - 0.2)
            rows.append((when, row[1], self.note_owner(row[2] if len(row) > 2 else "t", portrait)))
        rows.sort(key=lambda row: row[0])
        for index, (when, note, name) in enumerate(rows):
            if not note:
                continue
            until = d - 0.1
            if index + 1 < len(rows):
                until = min(until, rows[index + 1][0] - (self.GAP if rows[index + 1][1] else 0.0))
            until = max(when + 0.5, min(until, when + self.KEEP))
            plan.append({"in": round(when, 2), "who": name, "text": note, "t": 8.0})
            plan.append({"in": round(until, 2), "who": name, "text": ""})
        return text, life, sorted(plan, key=lambda entry: entry["in"])

    def mark(self, tim, label, ack=None):
        fr = ack["start_frame"] if ack else (tim.status().get("diag") or {}).get("frame")
        self.marks.append([label, fr, time.time()])
        print(f"[mark] {label} frame={fr}", flush=True)

    def say(self, tim, key, pause=0.4, block=True, mid=()):
        """Реплика: облачко над говорящим (у рассказчицы — без облачка) и пауза на длину голоса.
        У серии с полем BEATS длинная реплика котика идёт по частям, а под рассказом сменяются заметки слушателя
        (см. load_beats): их показывает сама игра по своим часам, и шаги mid от этого не съезжают.
        mid — [(секунда от начала реплики, setup), …]: что сделать, пока звучит голос. Шаг без длительности
        занимает полсекунды игры, и следующие шаги съезжают; (секунда, setup, 0) — мгновенный шаг."""
        d = self.dur[key]
        acts = []
        text, life, plan = self.beat_plan(key, tim.portrait_center is not None)
        if self.speaker[key]:
            first = {"say": {"who": self.speaker[key], "text": text, "t": life}}
            acts.append({"setup": dict(first, say_plan=plan) if plan else first})
        elif plan:
            acts.append({"setup": {"say_plan": plan}, "dur": 0})
        if not block:
            acts.append({"wait": 0.05})
        else:
            at = 0.0
            for step in sorted(mid, key=lambda m: m[0]):
                t, s = step[0], step[1]
                if t > at:
                    acts.append({"wait": t - at})
                    at = t
                if len(step) > 2:
                    acts.append({"setup": s, "dur": step[2]})
                    at += step[2]
                else:
                    acts.append({"setup": s})
            acts.append({"wait": max(0.05, d + pause - at)})
        ack = tim.act(acts)
        self.vo.append([key, ack["start_frame"]])
        self.track(key, ack["start_frame"], text, life, plan, mid if block else ())
        print(f"[vo] {key} frame={ack['start_frame']} {d:.1f} с", flush=True)
        return ack

    def track(self, key, frame, text, life, plan, mid):
        """Запомнить облачка реплики key: что и с какого кадра встаёт в кадр. Облачко говорящего, его части
        и заметки слушателя из BEATS идут по очереди plan, заметки помощника notes — по секундам шагов mid."""
        who = self.speaker[key]
        rows = [(0.0, who, text, life)] if who else []
        rows += [(entry["in"], entry["who"], entry["text"], entry.get("t", 8.0)) for entry in plan]
        for step in mid:
            say = step[1].get("say") if isinstance(step[1], dict) else None
            if say:
                rows.append((step[0], say.get("who", ""), say.get("text", ""), say.get("t", 4.0)))
        for second, name, words, seconds in rows:
            kind = "реплика" if name == who else "подпись" if name.startswith("@at") else "заметка"
            self.bubbles.append([frame + round(second * FPS), name, words.strip(), seconds, kind])

    def bubble_spans(self):
        """Облачка дубля отрезками кадров: [(с какого, по какой, чьё, текст, вид)]. Облачко стоит свой срок,
        но не меньше, чем печатается, и ещё секунду (так считает игра), или до следующего облачка того же
        хозяина; пустой текст убирает его сразу."""
        rows = sorted(self.bubbles, key=lambda row: row[0])
        spans = []
        for index, (frame, name, words, seconds, kind) in enumerate(rows):
            if not words:
                continue
            until = frame + round(max(seconds, len(words) / TYPE_CPS + 1.0) * FPS)
            for later in rows[index + 1:]:
                if later[1] == name:
                    until = min(until, later[0])
                    break
            spans.append((frame, until, name, words, kind))
        return spans

    def frame_notes(self, ep, portrait):
        """Что лишнего попадёт из дубля в кадр превью и в крючок: [строка замечания]. Кадр превью, взятый
        по метке (PACK["thumb_a_at"]), автор выбирал сам — облачку в нём не место: оно закрывает опыт и спорит
        с заголовком, а в первую и последнюю четверть секунды полупрозрачное и выглядит пятном (запас — три
        кадра с обеих сторон). Кадр без метки берётся из крючка, это часть сцены: реплика котика в нём — обычное
        дело, лишняя только заметка слушателя или подпись. Им не место и в самом крючке: он идёт под своим
        заголовком и своим голосом. Обрезку превью режиссёр не знает: облачко могло остаться за её краем.
        Кадры считаются так же, как в пакете (physics_pack.still_at) и в монтаже (HOOK), — в расчёте на то,
        что от метки до кадра монтаж идёт без склеек и ускорения; облачка — те, что прошли через say.
        Широкий дубль отвечает за превью A и B, вертикальный — за обложку Shorts."""
        pack = getattr(ep, "PACK", None) or {}
        marks = {label: frame for label, frame, *_ in self.marks if frame is not None}
        hook = getattr(ep, "HOOK", None)
        hook_from = marks[hook[0]] + hook[1] if hook and hook[0] in marks else None
        if portrait:
            stills = [("обложка Shorts", "thumb_shorts" if "thumb_shorts_at" in pack else "thumb_a", 2.6)]
        else:
            stills = [("превью A", "thumb_a", 2.6)] + ([] if "thumb_b_card" in pack else [("превью B", "thumb_b", 0.5)])
        spans, found = self.bubble_spans(), []
        for title, name, shift in stills:
            at = pack.get(name + "_at")
            if at:
                frame = marks[at[0]] + at[1] * FPS if at[0] in marks else None
            else:
                frame = None if hook_from is None else hook_from + pack.get(name + "_shift", shift) * FPS
            for first, last, _, words, kind in spans:
                if frame is not None and first - 3 <= frame <= last + 3 and (at or kind != "реплика"):
                    found.append(f"{title}: в миг кадра на экране {kind} «{words}» — с {(first - frame) / FPS:+.1f} "
                                 f"по {(last - frame) / FPS:+.1f} с от него")
        if hook_from is not None:
            for first, last, _, words, kind in spans:
                if kind != "реплика" and first < hook_from + hook[2] and last > hook_from:
                    found.append(f"крючок: в нём {kind} «{words}»")
        return found

    def note(self, *row):
        self.log.append(list(row))
        print("[log]", *row, flush=True)


class Cat(CD.Cat):
    """Ждём ответа не дольше пяти минут: клиент изредка замирает на файле часов записи."""

    lost = False
    portrait_center = None   # столбец центра площадки в вертикальном дубле
    # В записи игра не ждёт режиссёра: пока он читает ответ и пишет следующую команду, идут кадры простоя.
    # Вертикальный дубль рисуется быстрее широкого, и при опросе раз в 0,2 с он выходил длиннее на 7–14 с.
    POLL = 0.05

    def act(self, actions, timeout=300, **extra):
        return super().act(actions, timeout=timeout, **extra)

    def soft(self, actions, timeout=40):
        """Необязательное действие (ходьба клиента): не ответил — сцена идёт дальше без него."""
        if self.lost:
            return None
        try:
            return super().act(actions, timeout=timeout)
        except RuntimeError as e:
            self.lost = True
            print(f"[!] {self.nick} не ответил ({e}) — дальше без его действий", flush=True)
            return None


def stand(x, ground=G + 1):
    return [x * 16 + 8, ground * 16 - 11.5]


def cam(tim, at=None, zoom=None, follow=None, smooth=4):
    c = {"smooth": smooth}
    if tim.portrait_center is not None and at is not None:
        # Узкий кадр: площадка по центру, облачка не режутся краем; горизонт ниже середины.
        x = at[0] if (zoom or 0) >= 4.0 else min(max(at[0], tim.portrait_center - 0.6), tim.portrait_center + 0.6)
        at = (x, at[1] - 2.0)
    if tim.portrait_center is not None and zoom is not None and zoom < 4.0:
        zoom = 3.0
    if at is not None:
        c["at"] = [at[0] * 16, at[1] * 16]
    if follow is not None:
        c["follow"] = follow
    if zoom is not None:
        c["zoom"] = zoom
    tim.act([{"setup": {"cam": c}}])


def probe(tim, rect):
    """Карта тайлов прямоугольника [x0, y0, x1, y1]: строки id."""
    ack = tim.act([{"setup": {"probe": list(rect)}}])
    return (ack.get("probe") or {}).get("rows") or []


def launch(base, movie=None, fps=30, port=24910, res="1280x720", biome="meadow"):
    tim = Cat("tim", TIM, base / "tim", "host")
    kir = Cat("kira", KIR, base / "kira", "client")
    clock = base / "clock.txt"
    base.mkdir(parents=True, exist_ok=True)
    if clock.exists():
        clock.unlink()
    tim.start([f"--port={port}", "--look=73", f"--seed={SEED}", f"--biome={biome}", "--real-files"],
              {"APPDATA": str(base / "app_tim"), "XDG_DATA_HOME": str(base / "app_tim")},
              movie=movie, fps=fps, res=res, clock_out=clock if movie else None)
    t0 = time.time()
    while time.time() - t0 < 120 and not (tim.io / "lobby.json").exists():
        time.sleep(0.5)
    for attempt in range(5):
        if kir.proc is not None and kir.proc.poll() is None:
            kir.proc.kill()
            time.sleep(1.0)
        kir.start([f"--port={port}", "--look=67", "--real-files"],
                  {"APPDATA": str(base / "app_kira"), "XDG_DATA_HOME": str(base / "app_kira")},
                  fps=fps, clock_in=clock if movie else None)
        try:
            kir.wait_ready(300)
            tim.wait_ready(300)
            ok = False
            for _ in range(40):
                time.sleep(0.5)
                hs, ks = tim.status(), kir.status()
                if len((hs.get("diag") or {}).get("players", [])) >= 2 and (ks.get("game") or {}).get("time", 0) > 0:
                    ok = True
                    break
                if kir.proc.poll() is not None:
                    break
            if ok:
                break
            raise RuntimeError("Кир не в мире")
        except RuntimeError:
            if attempt == 4:
                raise
            time.sleep(2.0)
    return tim, kir


def script_errors(base):
    """Ошибки скриптов в журналах игры: {имя журнала: (сколько ошибок, первая из них)}."""
    found = {}
    for name in ("tim", "kira"):
        path = base / f"{name}.log"
        if not path.is_file():
            continue
        lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
        hits = [number for number, line in enumerate(lines) if "SCRIPT ERROR" in line]
        if hits:
            first = " ".join(part.strip() for part in lines[hits[0]:hits[0] + 2])
            found[name] = (len(hits), first)
    return found


def recon(tim, kir, rect=(330, 26, 384, 46)):
    """Карта площадки у лагеря: тайлы, постройки, герои — в .work/physics/recon.json."""
    rows = probe(tim, rect)
    st = tim.status()
    out = {"rect": list(rect), "rows": rows, "names": TILE_NAME,
           "players": (st.get("diag") or {}).get("players"), "machines": st.get("machines"),
           "npcs": st.get("npcs"), "game": st.get("game"), "plants": (st.get("diag") or {}).get("tiles", {}).get("plants")}
    path = ROOT / ".work" / "physics" / "recon.json"
    path.write_text(json.dumps(out, ensure_ascii=False), encoding="utf-8")
    print("[recon]", path, len(rows), "строк", flush=True)


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("episode")
    ap.add_argument("--mode", choices=["fast", "movie"], default="fast")
    ap.add_argument("--take")
    ap.add_argument("--quick", action="store_true", help="реплики по 0,3 с — проверить действия")
    ap.add_argument("--portrait", action="store_true", help="вертикальный дубль 540×960 для Shorts")
    ap.add_argument("--allow-script-errors", action="store_true",
                    help="засчитать дубль, даже если в журнале игры есть ошибки скриптов")
    a = ap.parse_args()
    if a.take is None:
        a.take = "a1_portrait" if a.portrait else "a1"
    ENV.hide_videos_from_godot()
    if a.episode == "recon":
        base = ROOT / ".work" / "physics" / "run" / "recon"
        tim, kir = launch(base)
        try:
            recon(tim, kir)
        finally:
            for c in (kir, tim):
                c.quit()
        return
    import physics_episodes as EP
    ep = EP.EPISODES[a.episode]
    if a.episode and a.mode == "movie" or not a.quick:
        import physics_tts as TTS
        voice = ENV.video_dir(a.episode) / "voice"
        voice.mkdir(parents=True, exist_ok=True)
        names = {"n": "narrator", "t": "tim", "k": "kir"}
        spoken = getattr(ep, "TTS_TEXT", {})
        (voice / "lines.json").write_text(json.dumps(
            {k: {"voice": names[w], "text": spoken.get(k, text)} for k, (w, text) in ep.LINES.items()},
            ensure_ascii=False, indent=1), encoding="utf-8")
        TTS.main(voice, voice / "lines.json")
    shoot = Shoot(a.episode, a.quick)
    shoot.load_lines(ep.LINES)
    shoot.load_beats(getattr(ep, "BEATS", None))
    shoot.raw.mkdir(parents=True, exist_ok=True)
    movie = shoot.raw / f"{a.take}.avi" if a.mode == "movie" else None
    if movie is not None and movie.exists():
        movie.unlink()
    # Мир серии: по умолчанию луг; серия может назвать свой биом полем BIOME (T14 — снег).
    tim, kir = launch(shoot.base, movie=movie, res="540x960" if a.portrait else "1280x720",
                      biome=getattr(ep, "BIOME", "meadow"))
    state = {"take": a.take, "episode": a.episode, "portrait": a.portrait}
    try:
        if a.portrait:
            tim.portrait_center = ep.CENTER
            tim.act([{"setup": {"say_style": {"cols": 18, "clamp": [0, 1]}}, "dur": 0}])
        ep.run(shoot, tim, kir)
        state["ok"] = True
    finally:
        for c in (kir, tim):
            c.quit()
        state.update({"marks": shoot.marks, "vo": shoot.vo, "dur": shoot.dur, "log": shoot.log,
                      "bubbles": shoot.bubbles})
        (shoot.raw / f"{a.take}_marks.json").write_text(
            json.dumps(state, ensure_ascii=False, indent=1, default=str), encoding="utf-8")
    if not a.quick:      # в репетиции реплики по 0,3 с и заметок нет
        for line in shoot.frame_notes(ep, a.portrait):
            print(f"[!] {line}", flush=True)
    errors = script_errors(shoot.base)
    for name, (count, first) in errors.items():
        print(f"[!] {name}.log: ошибок скриптов — {count}; первая: {first}", flush=True)
    if errors and not a.allow_script_errors:
        sys.exit("дубль не засчитан: в журнале игры ошибки скриптов. После свежего main нужен импорт: "
                 "godot --headless --path . --import")


if __name__ == "__main__":
    main()
