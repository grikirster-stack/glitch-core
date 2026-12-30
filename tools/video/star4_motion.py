"""Монтаж «Звёздного зёрнышка 4» (docs/video_star_seed_4.md): заголовки, подписи, звук и готовые файлы.

    python3 tools/video/star4_motion.py wide plan               # что за чем идёт
    python3 tools/video/star4_motion.py wide stills 10.5 34 …   # кадры для проверки: motion/stills/
    python3 tools/video/star4_motion.py wide audio
    python3 tools/video/star4_motion.py wide video --part 1/4   # …2/4, 3/4, 4/4 — параллельно
    python3 tools/video/star4_motion.py wide join               # куски и звук → mp4
    python3 tools/video/star4_motion.py wide srt                # русские субтитры и главы
    python3 tools/video/star4_motion.py wide cover

wide — YouTube: крючок, заставка канала, фильм, концовка. tall — Instagram: тот же фильм, снятый под вертикаль,
реплики — подписями; без заставки и призыва. Надписи, сборка файлов и движок — из третьей части (star3_motion.py);
сам фильм (raw/film_*.mov) собирает star4_film.py, дорожки звука — star4_score.py.
"""
from pathlib import Path
import sys

import numpy as np
from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent))
import kosmo_motion as E  # noqa: E402
import physics_env as ENV  # noqa: E402
import star2_score as SC2  # noqa: E402
import star3_motion as M3  # noqa: E402
import star3_score as SC3  # noqa: E402
import star4_director as D4  # noqa: E402
import star4_film as F4  # noqa: E402
import star4_score as SC4  # noqa: E402
from star4_lines import CHOIR_WORDS, LINES, ROLES  # noqa: E402
import yt_art as ART  # noqa: E402

FPS = D4.D3.FPS
OUT = D4.VID / "motion"
NAMES = {"wide": "star_seed_4_motion", "tall": "star_seed_4_instagram"}


def tint(speaker):
    """Цвет имени из субтитров — для плашек."""
    return tuple(int(ROLES[speaker][1][k:k + 2], 16) for k in (1, 3, 5))


# Заголовки глав: план, секунда плана, заголовок, строчка под ним.
TITLES = (
    ("луг", 0.3, "ТРИ ГОЛОСА", "глубоко под лугом, в Подлужье"),
    ("туннель", 0.1, "ЗАТОПЛЕННЫЕ ХОДЫ", "вплавь, пока хватает дыхания"),
    ("холм", 0.1, "БАШНЯ С ГЛАЗОМ", "она видит всех, кто идёт наверх"),
    ("сад", 0.0, "ВЕЧНЫЕ НОРЫ", "дом Тима и Кира"),
)
SHARP = {"ВЕЧНЫЕ НОРЫ": 0.25, "БАШНЯ С ГЛАЗОМ": 0.3}      # под этими заголовками фон почти резкий: на него и смотрят
# Кто на экране: план, секунда плана, сколько секунд, подпись, цвет, строка снизу (−1 — справа: слева стоит Бриндл).
CALLOUTS = (
    ("раскройтесь", 0.35, 2.6, "ГОЛОВА ПОДЛУЖЬЯ", tint("h"), 0),
    ("бриндл", 0.35, 2.4, "БРИНДЛ", tint("b"), 0),
    ("услышаны", 0.35, 2.6, "МОРСКОЙ КОТ", tint("s"), 0),
    ("повторю", 0.35, 2.6, "МНОГОУСТЫЙ", tint("y"), -1),
    ("странник", 0.2, 1.9, "ТИМ И КИР", tint("k"), 0),
    ("прощание", 0.35, 3.2, "ЗЕЛЁНЧИК", tint("z"), 1),
    ("прощание", 0.6, 2.95, "ИЗ ПЕРВОЙ СКАЗКИ", (246, 235, 216), 0),
    ("дымок", 1.95, 1.7, "А ЭТО КТО?..", tint("h"), 0),
)

# Крючок: план «крючок», в фильм он не входит. Его кадры движок просит под номерами после HOOK_FROM.
HOOK_FROM = 100000
HOOK_VOICE, HOOK_AGAIN = 0.05, 1.97      # с какой секунды крючка запись голоса; когда в ней звучит «а я повторю»
SHOUT = ["СКАЖИ ОДИН РАЗ —", "Я ПОВТОРЮ ТЫСЯЧУ!"]
OUTRO = 11.25                            # концовка, с: место под конечную заставку YouTube
OUTRO_VOICE = 0.45
OUTRO_TIMES = (3.8, 4.25, 5.05)          # «лайк», «подписывайся», «Кирборг» — на этих словах
CALM = "дымок", 3.2                      # отсюда размытый фон концовки: последний кадр фильма — белая вспышка
TAIL = 2.0                               # вертикаль: сколько секунд после фильма звучит последний аккорд
NIGHT = (18, 20, 46)


# ------------------------------------------------------------------ СЛОВА
def said(cue, limit):
    """Всё, что говорят в фильме: [(начало, конец, кто, цвет, текст)], с фильма."""
    rows = []
    for key, at in cue.voice.items():
        name, color = ROLES[key[0]]
        rows += [(at + a, at + b, name, color, text) for a, b, text in M3.spoken(key, limit)]
    choir = cue.within("луминара", "mouths")[0]
    rows.append((choir + 0.1, choir + 1.9, *ROLES["y"], CHOIR_WORDS["luminara"].replace("...", "…")))
    return sorted(rows)


# ------------------------------------------------------------------ YOUTUBE: ТАЙМЛАЙН
def timeline(cue):
    """Ролик для движка: крючок, заставка, фильм план за планом, концовка."""
    frame = lambda sec: round(sec * FPS)
    hook = F4.F3.Take("tower", "wide").marks["крючок"]["frames"]
    parts = [("hook", HOOK_FROM, HOOK_FROM + hook), ("intro", 0, frame(ENV.duration(E.BRAND / "kirborgg_intro.mp4")))]
    starts = [frame(at) for at in cue.shot.values()] + [frame(cue.total)]
    parts += list(zip(cue.shot, starts, starts[1:]))
    parts.append(("outro", 0, frame(OUTRO)))
    E.HOOK = {"a": HOOK_FROM, "b": HOOK_FROM + hook}

    segs, at = [], 0
    for number, (name, a, b) in enumerate(parts):
        seg = E.Seg(name if name in ("intro", "outro") else "raw", b - a, part=name, i0=at, t0=at / FPS)
        seg.whip = np.zeros(seg.n)
        if seg.kind == "raw":                    # наезды сняты камерой игры: кадр остаётся как есть
            clip = {"cam": [E.K(edge, M3.STILL, E.SW / 2, E.SH / 2) for edge in (a, b)]}
            seg.src = np.arange(a, b, dtype=float)
            seg.cx, seg.cy, seg.z = E.camera_arrays(clip, seg.src, 100 + number, 16 / 9)
        segs.append(seg)
        at += seg.n
    names = [seg.part for seg in segs]
    for name in ("intro", "луг", "outro"):       # хлыст — только между частями ролика
        k = names.index(name)
        segs[k - 1].whip[-16:] = np.linspace(0, 1, 16) ** 3
        segs[k].whip[:16] = -np.linspace(1, 0, 16) ** 3

    film = segs[2].t0
    shot = {name: film + sec for name, sec in cue.shot.items()}
    events = [(shot[name] + sec, shot[name] + sec + 2.3, "title", {"title": title, "sub": sub, "dof": SHARP.get(title, 0.75)})
              for name, sec, title, sub in TITLES]
    events += [(shot[name] + sec, shot[name] + sec + length, "callout", {"text": text, "color": color, "row": row, "icon": None})
               for name, sec, length, text, color, row in CALLOUTS]
    first = HOOK_VOICE + M3.spoken("yt_hook", 90)[0][0]
    events.append((first, segs[1].t0, "shout", {"lines": SHOUT, "y": 0.81, "line_delay": HOOK_VOICE + HOOK_AGAIN - first - 0.05}))
    calm = frame(cue.shot[CALM[0]] + CALM[1])
    flash = cue.within("вспышка", "burrows")[0]
    return {"mode": "youtube", "segs": segs, "total_n": at, "events": sorted(events, key=lambda one: one[0]), "chapter_t": [],
            "film": film, "shot": shot, "calm": calm, "white": (film + flash, film + cue.total)}


class Source:
    """Кадры ролика: фильм, а под номерами после HOOK_FROM — план «крючок» прямо из дубля."""

    def __init__(self, film):
        self.film = film
        self.hook = F4.F3.Take("tower", "wide")

    def get(self, number):
        number = int(number)
        if number >= HOOK_FROM:
            return np.asarray(self.hook.picture("крючок", number - HOOK_FROM))
        return self.film.get(number)


class Wide(E.Renderer):
    """Движок с поправками: крючок снят отдельно; на белой вспышке нет пылинок, а под концовкой — кадр до неё."""

    def __init__(self, line):
        super().__init__(line)
        self.reader = Source(self.reader)

    def draw_flakes(self, frame, t, cx, cy, z, alpha=1.0):
        a, b = self.tl["white"]                  # у заставки и концовки свои часы, они сюда не попадают
        super().draw_flakes(frame, t, cx, cy, z, alpha * (1 - E.ease_in((t - a) / 0.5) if a <= t < b else 1.0))

    def outro(self, j, t, size):
        if not hasattr(self, "_outro_bg"):
            self.last_main = Image.fromarray(self.reader.get(self.tl["calm"]))
        return super().outro(j, t, size)

    def ev_callout(self, img, lt, dur, p, cam, rect):
        if p["row"] >= 0:
            super().ev_callout(img, lt, dur, p, cam, rect)
            return
        plate = E.pill(p["text"], "black", 44, E.INK, p["color"], padx=22, pady=10)
        out = E.ease_in((lt - (dur - 0.3)) / 0.3)
        slide = (plate.width + 60) * (1 - E.ease_out_back(lt / 0.35, 1.8)) + 400 * out
        E.place(img, plate, self.W - 40 - plate.width / 2 + slide, self.H - 206, alpha=1 - out)


# ------------------------------------------------------------------ INSTAGRAM: КАДР
class Tall(M3.Tall):
    """Вертикаль: фильм кадр в кадр, реплики — подписями, после вспышки — «продолжение следует»."""

    def __init__(self, cue):
        super().__init__(cue)
        self.total = self.film + round(TAIL * FPS)

    def frame(self, i):
        img = Image.fromarray(self.reader.get(min(i, self.film - 1))).copy()
        t = i / FPS
        self.name(img, t)
        self.caption(img, t)
        past = t - self.film / FPS + 0.25
        if past > 0:
            img = Image.blend(img, Image.new("RGB", img.size, NIGHT), min(1.0, past / 0.6))
            shown = E.ease_out((past - 0.35) / 0.4)
            E.place(img, E.text_img("ПРОДОЛЖЕНИЕ СЛЕДУЕТ…", "black", 64, E.SNOWC, stroke=8, shadow=5),
                    img.width / 2, img.height * 0.45 + 24 * (1 - shown), alpha=shown)
        return img

    def name(self, img, t):
        """Название сказки — в первые секунды."""
        shown = min(E.ease_out((t - 0.2) / 0.4), 1 - E.ease_in((t - 2.7) / 0.4))
        for k, (text, size, color) in enumerate((("ЗВЁЗДНОЕ ЗЁРНЫШКО 4", 68, E.SNOWC), ("МНОГОУСТЫЙ", 44, E.LILAC))):
            E.place(img, E.text_img(text, "black" if k == 0 else "bahn", size, color, stroke=8 - 3 * k, shadow=5),
                    img.width / 2, 300 + 84 * k - 20 * (1 - shown), alpha=shown)


# ------------------------------------------------------------------ ЗВУК
LIFT = {"wide": 0.6, "tall": 0.3}         # дБ: громкость серии — как у прошлых, около −14,5 LUFS
PEAK = {"wide": -1.7, "tall": -2.2}       # дБ: потолок истинного пика до сжатия; у wide при сборке уходит ещё 0,5 дБ


def limit(sig, view):
    """Громкость серии и потолок по истинному пику: AAC добавляет к нему почти децибел, а готовый файл должен уложиться в −1 dBTP."""
    from scipy.ndimage import gaussian_filter1d, minimum_filter1d
    from scipy.signal import resample_poly
    sig = sig * 10 ** (LIFT[view] / 20)
    peak = np.max([np.abs(resample_poly(side, 4, 1)).reshape(-1, 4).max(axis=1) for side in sig.T], axis=0)
    calm = minimum_filter1d(np.minimum(1, 10 ** (PEAK[view] / 20) / np.maximum(peak, 1e-9)), 961)
    return sig * gaussian_filter1d(calm, 160, truncate=3)[:, None]


def soundtrack(view, cue):
    """Звук ролика целиком. Музыка, голоса и шумы фильма — дорожками, чтобы сводить их вместе с крючком и концовкой."""
    _cue, film = SC4.stems(view, tail=TAIL)
    fade = lambda sig, sec: sig * np.clip((len(sig) - np.arange(len(sig))) / (sec * SC3.SR), 0, 1)[:, None]
    if view == "tall":
        return limit(fade(SC3.mix(film, sorted((at, name) for name, at in cue.chapter.items())), 1.2), view)
    line = timeline(cue)
    hook, intro, *_film, outro = line["segs"]
    size = round(line["total_n"] / FPS * SC3.SR)
    parts = {name: np.zeros((size, 2)) for name in film}
    for name, sig in film.items():
        SC3.put(parts[name], fade(sig, 1.8), line["film"])
    # Крючок: обещание, и на «а я повторю» один за другим открываются рты.
    SC3.put(parts["voice"], SC4.speech("yt_hook"), HOOK_VOICE)
    SC3.put(parts["music"], SC2.section("hook", hook.n / FPS), 0)
    SC3.put(parts["fx"], SC4.crickets(hook.n / FPS, 501), 0, 0.8)
    for k in range(7):
        SC3.put(parts["fx"], SC3.pan(SC2.sfx_pop(0.12, 420 + 80 * k), -0.75 + 0.25 * k), HOOK_VOICE + HOOK_AGAIN - 0.35 + 0.14 * k)
    brand = E.load_audio(E.BRAND / "kirborgg_intro.mp4", sr=SC3.SR, t=intro.n / FPS)
    SC3.put(parts["fx"], brand.astype(float), intro.t0, 0.48)
    SC3.put(parts["music"], SC3.edges(SC2.section("outro", OUTRO), 0.02, 0.9), outro.t0)
    SC3.put(parts["voice"], SC4.speech("yt_outro"), outro.t0 + OUTRO_VOICE)
    for at, up in ((intro.t0, False), (line["film"], True), (outro.t0, False)):
        SC3.put(parts["fx"], SC2.sfx_whoosh(0.55, up=up, vol=0.45), at - 0.3)
    for start, _stop, kind, _about in line["events"]:
        if kind == "title":
            SC3.put(parts["fx"], SC2.sfx_pop(0.32, 820), start + 0.02)
    marks = [(0.0, "крючок"), (intro.t0, "заставка")] + [(line["film"] + at, name) for name, at in cue.chapter.items()]
    return limit(SC3.mix(parts, marks + [(outro.t0, "концовка")]), view)


# ------------------------------------------------------------------ СУБТИТРЫ И ОБЛОЖКА
CHAPTERS = {"under": "Три голоса", "sea": "Затопленные ходы", "tower": "Башня с глазом", "mouths": "Многоустый", "burrows": "Вечные норы"}


def subtitles(cue):
    """Русские субтитры YouTube: реплики и хор — ровно по голосу. Печатает главы для описания."""
    line = timeline(cue)
    outro = line["segs"][-1].t0
    rows = [(HOOK_VOICE + a, HOOK_VOICE + b, *ROLES["y"], text) for a, b, text in M3.spoken("yt_hook", 90)]
    rows += [(line["film"] + a, line["film"] + b, *rest) for a, b, *rest in said(cue, 90)]
    rows += [(outro + OUTRO_VOICE + a, outro + OUTRO_VOICE + b, "", "", text) for a, b, text in M3.spoken("yt_outro", 90)]
    clock = lambda sec: f"{int(sec // 3600):02d}:{int(sec % 3600 // 60):02d}:{int(sec % 60):02d},{int(sec % 1 * 1000):03d}"
    out = []
    for k, (a, b, who, _color, text) in enumerate(rows):
        room = rows[k + 1][0] - 0.04 if k + 1 < len(rows) else line["total_n"] / FPS
        stop = min(max(b + 0.35, a + 1.0), room)
        out.append(f"{k + 1}\n{clock(a)} --> {clock(stop)}\n{who}{': ' if who else ''}{text}\n")
    path = OUT / f"{NAMES['wide']}.ru.srt"
    path.write_text("\n".join(out), encoding="utf-8")
    print(path)
    for at, name in [(0.0, "Скажи один раз")] + [(line["film"] + cue.chapter[key], name) for key, name in CHAPTERS.items()]:
        print(f"{int(at // 60)}:{int(at % 60):02d} {name}")


def cover():
    """Обложка: Многоустый говорит всеми ртами, рядом Бриндл (план «крючок»)."""
    path = OUT / "star_seed_4_cover.jpg"
    ART.thumbnail(F4.F3.Take("tower", "wide").picture("крючок", 225), (880, 548), 0.80, SHOUT, str(path), lines_y=0.74, line_size=86)
    print(path)


# ------------------------------------------------------------------ НАСТРОЙКА
def configure():
    """Общему монтажу третьей части — имена, реплики и дорожки четвёртой."""
    M3.OUT, M3.NAMES, M3.LINES, M3.ROLES, M3.__doc__ = OUT, NAMES, LINES, ROLES, __doc__
    M3.OUTRO = OUTRO
    M3.SHORT |= {"с", "со", "у", "за", "от"}
    M3.said, M3.timeline, M3.soundtrack, M3.subtitles, M3.cover, M3.Tall = said, timeline, soundtrack, subtitles, cover, Tall
    SC3.Cue, SC3.stems, SC3.speech = SC4.Cue, SC4.stems, SC4.speech
    prepare = M3.setup

    def setup():
        prepare()
        E.OUTRO_TIMES = OUTRO_TIMES
        E.Renderer = Wide

    M3.setup = setup


configure()

if __name__ == "__main__":
    M3.main(*sys.argv[1:])
