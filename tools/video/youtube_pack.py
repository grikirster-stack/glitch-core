"""YouTube-версии роликов: крючок → заставка канала → ролик → концовка с призывом.

    python tools/video/youtube_pack.py ski-resort
    python tools/video/youtube_pack.py worm-hunt

Крючок — 3–4 с самого интересного места ролика (из склейки без голоса, tmp/joined.mp4)
с крупной подписью и короткой репликой (voice/yt_hook.mp3), чтобы зритель не ушёл в
первые секунды. Дальше — заставка канала KirBorgG (videos/brand/kirborgg_intro.mp4,
6 с; громкость приводится к ролику), сам ролик и концовка ~10 с: размытый последний
кадр, призыв (лайк, «ПОДПИСАТЬСЯ» с колокольчиком), котики прыгают, реплика
voice/yt_outro.mp3 под музыку ролика. 10 с — чтобы хватило места для конечной заставки
YouTube (5–20 с).

Пишет в videos/<ролик>/youtube/: <имя>_youtube.mp4 (1280×720), <имя>_shorts.mp4
(1080×1920; в самом конце 0,6 с обложки — её можно выбрать кадром-превью Shorts),
<имя>.ru.srt (субтитры по голосу), outro_card.png, timeline.json (главы и время).
Превью — tools/video/yt_art.py (thumbnail).
"""
import json
from pathlib import Path
import subprocess
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
import resort_edit as RE  # noqa: E402
import yt_art as YA  # noqa: E402

from PIL import Image  # noqa: E402

ROOT = RE.ROOT
FF = str(RE.FFMPEG)
FFPROBE = str(RE.FFMPEG.with_name("ffprobe.exe"))
BRAND = ROOT / "videos" / "brand"
INTRO = BRAND / "kirborgg_intro.mp4"
W, H, FPS = 1280, 720, 30
VCODEC = ["-c:v", "libx264", "-preset", "veryfast", "-crf", "19", "-pix_fmt", "yuv420p", "-r", str(FPS)]
ACODEC = ["-c:a", "aac", "-b:a", "192k", "-ar", "48000", "-ac", "2"]

VIDEOS = {
    "ski-resort": {
        "name": "ski_resort",
        "main": "ski_resort.mp4",
        "game": "tmp/joined.mp4",
        "hook": (60.4, 64.2),
        "hook_crop": (640, 360, 1.12),   # центр и увеличение: без полос HUD по краям
        "hook_text": ["ТРАМПЛИН…", "И БУМ!"],
        "music": "voice/music.wav",
        "music_from": 70.0,
        "outro_title": "КИР ТЕБЯ НАСМЕШИЛ?",
        "outro_big": "СТАВЬ ЛАЙК!",
        "cats": ("tim_snow", "kira_snow"),
        "vertical": ("Горнолыжный курорт котиков", "Мур-Глитч · строим вдвоём по сети"),
        "cover": "youtube/thumb_shorts.jpg",
        # Голос ролика: [файл, с от начала ролика, текст] (resort_edit.py, take7 + take8).
        "voices": [
            ["n01_intro", 0.6, "Снежный край планеты Мурра. Котики Тим и Кира строят здесь горнолыжный курорт — вдвоём, по сети!"],
            ["n02_dig", 7.0, "Кира роет котлован: сюда будут приземляться прыгуны. А Тим ставит опоры — столбиком, прямо из-под лап."],
            ["n03_slope", 14.6, "Стартовая башня, площадка, а дальше склон из снега: шейпер превращает снежный блок в горку. Внизу — выкат и трамплин."],
            ["n04_lift", 27.8, "Кира строит башню лифта. Опоры, трос — и канат натягивается прямо над трамплином! Вешаем гондолу. Готово!"],
            ["n05_rent", 40.2, "Курорт открыт! На входе прокат: санки — три рыбки, лыжи — пять, сноуборд — шесть."],
            ["n06_up", 48.2, "Гондола везёт наверх и сама останавливается у площадки старта."],
            ["n07_lever", 56.4, "Тим включает рычаг — и гондола теперь ходит сама. Автоматика!"],
            ["n08_kira", 60.8, "Кира на санках! Трамплин... Но здоровье не прокачано, а внизу ровная площадка. Ой! Могилка. Табло пишет: БУМ!"],
            ["n09_tim", 77.0, "Теперь Тим, на лыжах. У него здоровье прокачано на три звезды. Полёт — тридцать шесть метров! Жёсткая посадка, но Тим цел. Новый рекорд курорта!"],
            ["n10_back", 93.0, "Кир вернулся! Теперь у него сноуборд, элитры и фейерверк."],
            ["n11_fly", 98.6, "Сальто, крылья, ракета — выше башни лифта! Разворот — и мягкая посадка."],
            ["n12_outro", 106.0, "Курорт готов! Эту карту можно загрузить на свой сервер — и кататься всем вместе."],
        ],
        "hook_say": "Ой-ой-ой! Кира, тормози-и!",
        "outro_say": "Если Кир тебя насмешил — ставь лайк! Подписывайся на канал Кирборг и жми колокольчик — в следующий раз прыгнем ещё дальше!",
        # Главы: [с от начала ролика, название] (каждая ≥ 10 с — правило YouTube).
        "chapters": [
            [6.2, "Стройка курорта вдвоём (ускорено ×6)"],
            [36.0, "Курорт готов: прокат и гондола"],
            [56.3, "Рычаг-автоматика и Кира на санках — БУМ!"],
            [76.4, "Тим на лыжах: рекорд 36 метров"],
            [92.4, "Сноуборд, элитры и фейерверк"],
            [105.2, "Финал: карта для своего сервера"],
        ],
    },
    "worm-hunt": {
        "name": "worm_hunt",
        "main": "worm_hunt.mp4",
        "game": "tmp/joined.mp4",
        "hook": (28.0, 32.0),
        "hook_crop": (600, 340, 1.8),    # крупно: червь кусает Киру, Тим бьёт
        "hook_text": ["ЧЕРВЬ", "АТАКУЕТ!"],
        "music": "voice/music.wav",
        "music_from": 60.0,
        "outro_title": "ЧЕРВЬ УПОЛЗ…",
        "outro_big": "А ТЫ НЕ УПОЛЗАЙ!",
        "cats": ("tim_work", "kira_stand"),
        "vertical": ("Охота на Большого червя", "Мур-Глитч · Тим и Кира по сети"),
        "cover": "youtube/thumb_shorts.jpg",
        # Голос ролика (worm_edit.py w4, реплики разведены — без наездов).
        "voices": [
            ["w01_intro", 0.5, "Под Мурградом шуршит Большой червь. Тим и Кира идут на охоту!"],
            ["w02_facts", 5.4, "Червь слепой, но слышит шум: копку и бег. Света боится, а камень не грызёт. Он живёт глубже двадцати пяти клеток — копаем шахту!"],
            ["w03_dig", 14.3, "Копаем вдвоём, каждый свою половину. Глубже, ещё глубже..."],
            ["w04_rustle", 19.4, "Шуршит справа! Он ползёт по пласту глины прямо на шум."],
            ["w05_bite", 24.2, "Вот он: розовый, со светящимися пятнышками и большим ртом. Ам! Укусил Киру!"],
            ["w06_fight", 30.9, "Тим, на помощь! После трёх ударов червь огрызается — отскакиваем!"],
            ["w07_win", 37.2, "Победа! Червь уполз в глубину и оставил рудный клубок: уголь, медь и даже кристалл. И четыре рыбки охотнику!"],
            ["w08_out", 47.7, "А теперь домой — столбиком наверх. Червь вернётся завтра, а его тоннели останутся. Охота удалась!"],
        ],
        "hook_say": "А-а-а! Червяк атакует!",
        "outro_say": "Червь уполз, а ты не уползай! Ставь лайк, подписывайся на канал Кирборг и жми колокольчик — Тим и Кира копают ещё глубже!",
        "chapters": [
            [8.7, "Копаем шахту вдвоём"],
            [23.8, "Червь ползёт на шум — бой!"],
            [37.1, "Победа: рудный клубок и домой"],
        ],
    },
    "star-seed": {
        "name": "star_seed",
        "main": "star_seed.mp4",
        "game": "tmp/joined.mp4",
        # Крючок, голоса и главы — из монтажа (star_edit.py пишет edit.json): кадры сцен
        # меняются от дубля к дублю.
        "edit": "edit.json",
        "hook_crop": (640, 330, 1.25),   # пробуждение Мурлита крупно
        "hook_text": ["ПРОСНИСЬ,", "МУРЛИТ!"],
        "music": "voice/fly.wav",
        "music_from": 20.0,
        "outro_title": "ЗЕЛЁНЧИК ДОЛЕТЕЛ ДОМОЙ!",
        "outro_big": "СТАВЬ ЛАЙК!",
        "cats": ("zel_stand", "kira_stand"),
        "vertical": ("Звёздное зёрнышко", "Мур-Глитч · сказка про Зелёнчика"),
        "cover": "youtube/thumb_shorts.jpg",
        "hook_say": "Проснись, Мурлит!",
        "outro_say": "Понравилась сказка про Зелёнчика? Ставь лайк и подписывайся на канал Кирборг — "
                     "впереди новые приключения котиков Мурры!",
    },
    "lets-play": {
        "name": "lets_play",
        "main": "lets_play.mp4",
        "game": "tmp/joined.mp4",
        "edit": "edit.json",             # крючок, голоса и главы — из coop_edit.py
        "hook_crop": (640, 380, 1.3),
        "hook_text": ["ПЕРВАЯ НОЧЬ…", "ФАНТОМЫ!"],
        "music": "voice/fly.wav",
        "music_from": 30.0,
        "outro_title": "СЕРИЯ 2 УЖЕ СКОРО!",
        "outro_big": "ПОДПИШИСЬ!",
        "cats": ("tim_stand", "kira_stand"),
        "vertical": ("Первый раз в Мур-Глитч!", "Тим и Кира · вдвоём по сети"),
        # Ролик длиннее 3 минут — в Shorts только лучшее (секунды lets_play.mp4):
        # знакомство, деревня, доска с грузом, добыча ×3, ночь с фантомом, утро.
        "shorts_cut": [(2.5, 12.0), (65.4, 81.0), (100.5, 122.5), (132.7, 152.5), (198.0, 236.0),
                       (238.8, 256.0)],
        "cover": "youtube/thumb_shorts.jpg",
        "hook_say": "Вон он! Летит на нас!",
        "outro_say": "Понравилось? Ставь лайк и подписывайся на канал Кирборг — в следующей серии строим котолёт!",
    },
    "perceptron": {
        "name": "perceptron",
        "main": "perceptron.mp4",
        "game": "tmp/joined.mp4",
        "edit": "edit.json",             # крючок, голоса и главы — из neuron_edit.py
        "hook_crop": (560, 380, 1.4),
        "hook_text": ["ДВЕРЬ НАУЧИЛАСЬ", "САМА!"],
        "music": "voice/fly.wav",
        "music_from": 20.0,
        "outro_title": "НЕЙРОСЕТЬ ИЗ ЛУЧЕЙ!",
        "outro_big": "ПОДПИШИСЬ!",
        "cats": ("tim_stand", "kira_stand"),
        "vertical": ("Перцептрон Розенблатта", "Тим и Кир · нейросеть из лучей"),
        # Ролик длиннее 3 минут — в Shorts только лучшее (секунды perceptron.mp4): Розенблатт,
        # стройка и веса, уроки двери, ночь, чип не может, второй слой, финал.
        "shorts_cut": [(2.5, 12.6), (39.5, 66.4), (72.0, 130.5), (143.5, 152.0), (186.5, 215.5), (242.8, 257.0),
                       (269.0, 273.0)],
        "cover": "youtube/thumb_shorts.jpg",
        "hook_say": "Фантом прилетел — а дверь заперта, хоть звони!",
        "outro_say": "Понравилось, как котики собрали нейросеть из лучей? Ставь лайк и подписывайся на канал "
                     "Кирборг — дальше соберём что-нибудь ещё умнее!",
    },
    "dawn-guard": {
        "name": "dawn_guard",
        "main": "dawn_guard.mp4",
        "game": "tmp/joined.mp4",
        "edit": "edit.json",             # крючок, голоса и главы — из dawn_edit.py
        "hook_crop": (720, 400, 1.3),    # ореол Стража загорается, дверь открывается
        "hook_text": ["СТРАЖ", "ПРОСНУЛСЯ!"],
        "music": "voice/fly.wav",
        "music_from": 20.0,
        "outro_title": "ЧТО У КРАСНОГО СОЛНЦА?",
        "outro_big": "ПОДПИШИСЬ!",
        "cats": ("tim_stand", "kira_stand"),
        "vertical": ("Страж рассвета", "Мур-Глитч · робот-будильник из лучей"),
        # Ролик длиннее 3 минут — в Shorts только лучшее (секунды dawn_guard.mp4): задумка и
        # стройка, из чего Страж, нейрон, дверь, сон, рассвет, гондола, остров, телескоп и нырок.
        "shorts_cut": [(2.5, 27.6), (28.6, 41.0), (41.8, 55.0), (63.8, 75.4), (86.4, 100.2), (103.0, 129.5),
                       (136.4, 141.6), (145.6, 160.4), (161.2, 193.9)],
        "cover": "youtube/thumb_shorts.jpg",
        "hook_say": "Рассвет. Доброе утро, Тим.",
        "outro_say": "Понравился Страж рассвета? Ставь лайк и подписывайся на канал Кирборг — "
                     "скоро узнаем, что ждёт котиков у красного солнца!",
    },
    "kosmosklon": {
        "name": "kosmosklon",
        "main": "kosmosklon.mp4",
        "game": "tmp/joined.mp4",
        "edit": "edit.json",             # крючок, голоса и главы — из kosmo_edit.py
        "hook_crop": (640, 360, 1.25),   # первый спуск Кира: «Где тут тормоза?!»
        "hook_text": ["ГДЕ ТУТ", "ТОРМОЗА?!"],
        "music": "voice/fly.wav",
        "music_from": 30.0,
        "outro_title": "ЗАВТРА — СНОВА НА СКЛОН!",
        "outro_big": "ПОДПИШИСЬ!",
        "cats": ("tim_snow", "kira_snow"),
        "vertical": ("24 часа на Космосклоне", "влог с горнолыжного курорта · Мур-Глитч"),
        # Ролик длиннее 3 минут — в Shorts главное (секунды kosmosklon.mp4): приезд и прокат, первый
        # спуск, гондола, трамплины, обед, гонка до лавы, вечеринка, отбой.
        "shorts_cut": [(2.5, 29.5), (34.0, 39.5), (48.6, 61.5), (69.0, 86.3), (96.4, 107.0), (111.0, 121.0),
                       (123.2, 136.5), (138.9, 152.0), (164.0, 183.0), (184.4, 203.5), (207.8, 222.1)],
        "cover": "youtube/thumb_shorts.jpg",
        "hook_say": "Ой-ой-ой! Где тут тормоза?!",
        "outro_say": "Понравились наши каникулы? Ставь лайк и подписывайся на канал Кирборг — "
                     "завтра прыгнем ещё дальше!",
    },
}


def cfg_of(key):
    """Конфиг ролика; поля из edit.json монтажа (крючок, голоса, главы) — поверх."""
    cfg = dict(VIDEOS[key])
    if "edit" in cfg:
        cfg.update(json.loads((ROOT / "videos" / key / cfg["edit"]).read_text(encoding="utf-8")))
    return cfg


def run(cmd):
    subprocess.run([str(c) for c in cmd], check=True)


def duration(path):
    out = subprocess.run([FFPROBE, "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", str(path)],
                         capture_output=True, text=True, check=True).stdout
    return float(out.strip())


def frame_at(src, t, out_png):
    run([FF, "-y", "-v", "error", "-ss", f"{t:.3f}", "-i", src, "-frames:v", "1", out_png])
    return Image.open(out_png).convert("RGB")


def caption_png(lines, out_png, top=0.15):
    """Подпись крючка: строки крупно сверху, как на превью (прозрачный слой 1280×720).
    top — верх первой строки долей высоты кадра: подпись в одну строку у самого края не закрывает
    табло под ней (cfg["hook_text_y"])."""
    img = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    from PIL import ImageDraw
    d = ImageDraw.Draw(img)
    y = H * top
    floor = 0.0
    for i, line in enumerate(lines):
        s = YA.fit_size(line, W - 120, 104, stroke=10)
        if i == 0:
            y = max(y, s * 0.45 + 16.0)      # крупная строка у самого верха не срезается краем кадра
        else:
            y = YA.line_below(d, (W / 2, y), line, s, floor, stroke=10)   # и не наезжает на мелкую над ней
        box = YA.text_outlined(d, (W / 2, y), line, s, fill=YA.YELLOW if i == len(lines) - 1 else YA.WHITE,
                               stroke=10, shadow=7)
        floor = box[3]
        y = floor + s * 0.42
    img.save(out_png)
    return out_png


def build_hook(cfg, vid, tmp):
    a, b = cfg["hook"]
    d = b - a
    cap = caption_png(cfg["hook_text"], tmp / "hook_caption.png", cfg.get("hook_text_y", 0.15))
    out = tmp / "yt_hook.mp4"
    say = vid / "voice" / "yt_hook.mp3"
    cx, cy, z = cfg.get("hook_crop", (W / 2, H / 2, 1.0))
    cw, ch = int(W / z) // 2 * 2, int(H / z) // 2 * 2
    x0 = int(min(max(cx - cw / 2, 0), W - cw))
    y0 = int(min(max(cy - ch / 2, 0), H - ch))
    vf = (f"[0:v]fps={FPS},crop={cw}:{ch}:{x0}:{y0},scale={W}:{H}:flags=neighbor,setsar=1[v0];"
          f"[1:v]format=rgba,fade=t=in:st=0.15:d=0.25:alpha=1[cap];"
          f"[v0][cap]overlay=0:0,fade=t=out:st={d - 0.25:.2f}:d=0.25[v]")
    af = (f"[0:a]asetpts=PTS-STARTPTS,volume=0.85,aresample=48000[g];"
          f"[2:a]aresample=48000,aformat=channel_layouts=stereo,adelay=250|250,volume=1.9[s];"
          f"[g][s]amix=inputs=2:normalize=0:duration=first,afade=t=out:st={d - 0.3:.2f}:d=0.3,{RE.LIMITER}[a]")
    run([FF, "-y", "-v", "error", "-ss", f"{a:.3f}", "-t", f"{d:.3f}", "-i", vid / cfg["game"],
         "-loop", "1", "-t", f"{d:.3f}", "-i", cap, "-i", say,
         "-filter_complex", vf + ";" + af, "-map", "[v]", "-map", "[a]", "-t", f"{d:.3f}", *VCODEC, *ACODEC, out])
    return out, d


def build_intro(tmp):
    out = tmp / "yt_intro.mp4"
    d = duration(INTRO)
    vf = (f"[0:v]split[a][b];[a]scale={W}:{H}:force_original_aspect_ratio=increase,crop={W}:{H},boxblur=20:2,"
          f"eq=brightness=-0.18[bg];[b]scale=-2:{H}[fg];[bg][fg]overlay=(W-w)/2:0,fps={FPS},setsar=1,"
          f"fade=t=in:st=0:d=0.2[v]")
    af = "[0:a]aresample=48000,aformat=channel_layouts=stereo,loudnorm=I=-16:TP=-1.5:LRA=11,aresample=48000[a]"
    run([FF, "-y", "-v", "error", "-i", INTRO, "-filter_complex", vf + ";" + af, "-map", "[v]", "-map", "[a]",
         "-t", f"{d:.3f}", *VCODEC, *ACODEC, out])
    return out, d


def build_outro(cfg, vid, tmp, main):
    say = vid / "voice" / "yt_outro.mp3"
    d = max(10.0, duration(say) + 2.6)
    bg_frame = frame_at(main, duration(main) - 2.2, str(tmp / "last_frame.png"))
    card = YA.outro_card(bg_frame, cfg["outro_title"], cfg["outro_big"], str(vid / "youtube" / "outro_card.png"))
    left = YA.cat(cfg["cats"][0], 300)
    right = YA.cat(cfg["cats"][1], 300)
    left.save(tmp / "cat_l.png")
    right.save(tmp / "cat_r.png")
    out = tmp / "yt_outro.mp4"
    music = vid / cfg["music"]
    # Котики подпрыгивают по очереди: |sin| — от пола вверх и обратно.
    vf = (f"[0:v]fps={FPS},scale={W}:{H},setsar=1[bg];[1:v]format=rgba[l];[2:v]format=rgba[r];"
          f"[bg][l]overlay=x=70:y='H-h-36-abs(sin(2*PI*1.1*t))*26'[t1];"
          f"[t1][r]overlay=x='W-w-70':y='H-h-36-abs(cos(2*PI*1.1*t))*26',"
          f"fade=t=in:st=0:d=0.35,fade=t=out:st={d - 0.9:.2f}:d=0.9[v]")
    # sidechain берёт ключ из второго входа; голос нужен и в смеси — отдельная копия.
    af = (f"[3:a]aresample=48000,aformat=channel_layouts=stereo,adelay=450|450,volume=1.9,asplit[s1][key];"
          f"[4:a]aresample=48000,aformat=channel_layouts=stereo,atrim=start={cfg['music_from']:.1f},"
          f"asetpts=PTS-STARTPTS,volume=0.22,afade=t=in:st=0:d=0.6,afade=t=out:st={d - 1.6:.2f}:d=1.6[m];"
          f"[m][key]sidechaincompress=threshold=0.03:ratio=4:attack=30:release=500[md];"
          f"[md][s1]amix=inputs=2:normalize=0:duration=longest,apad,atrim=0:{d:.3f},{RE.LIMITER}[a]")
    run([FF, "-y", "-v", "error", "-loop", "1", "-t", f"{d:.3f}", "-i", card,
         "-loop", "1", "-t", f"{d:.3f}", "-i", tmp / "cat_l.png", "-loop", "1", "-t", f"{d:.3f}", "-i", tmp / "cat_r.png",
         "-i", say, "-i", music, "-filter_complex", vf + ";" + af, "-map", "[v]", "-map", "[a]", "-t", f"{d:.3f}",
         *VCODEC, *ACODEC, out])
    return out, d


def concat(parts, out):
    cmd = [FF, "-y", "-v", "error"]
    for p in parts:
        cmd += ["-i", p]
    n = len(parts)
    norm = "".join(f"[{i}:v]fps={FPS},scale={W}:{H},setsar=1,format=yuv420p[v{i}];"
                   f"[{i}:a]aresample=48000,aformat=sample_fmts=fltp:channel_layouts=stereo[a{i}];" for i in range(n))
    chain = "".join(f"[v{i}][a{i}]" for i in range(n)) + f"concat=n={n}:v=1:a=1[v][a]"
    cmd += ["-filter_complex", norm + chain, "-map", "[v]", "-map", "[a]", *VCODEC, *ACODEC,
            "-movflags", "+faststart", out]
    run(cmd)


def shorts_cut(final, cfg, tl, out):
    """Shorts не длиннее 3 минут: крючок + куски основного ролика (shorts_cut, секунды
    main-файла) + концовка. На стыках — короткое затухание звука, чтобы не щёлкало."""
    parts = [(0.0, tl["hook"])]
    parts += [(tl["main_at"] + a, tl["main_at"] + b) for a, b in cfg["shorts_cut"]]
    parts.append((tl["outro_at"], tl["total"]))
    chains, labels = [], ""
    for i, (a, b) in enumerate(parts):
        d = b - a
        chains.append(f"[0:v]trim=start={a:.3f}:end={b:.3f},setpts=PTS-STARTPTS[v{i}]")
        chains.append(f"[0:a]atrim=start={a:.3f}:end={b:.3f},asetpts=PTS-STARTPTS,"
                      f"afade=t=in:d=0.08,afade=t=out:st={max(0.0, d - 0.08):.3f}:d=0.08[a{i}]")
        labels += f"[v{i}][a{i}]"
    graph = ";".join(chains) + f";{labels}concat=n={len(parts)}:v=1:a=1[v][a]"
    run([FF, "-y", "-v", "error", "-i", final, "-filter_complex", graph, "-map", "[v]", "-map", "[a]",
         *VCODEC, *ACODEC, out])
    return sum(b - a for a, b in parts)


def shorts(final, cfg, vid, out, tl=None):
    """Вертикальная версия: кадр по центру на размытом фоне, заголовок сверху; в конце —
    0,6 с обложки (её выбирают кадром-превью Shorts). Длинный ролик (shorts_cut в
    настройках) сначала сокращается до самых интересных кусков."""
    tmp = vid / "youtube" / "tmp"
    vert = tmp / "vert.mp4"
    if cfg.get("shorts_cut"):
        cut = tmp / "shorts_cut.mp4"
        shorts_cut(final, cfg, tl, cut)
        final = cut
    RE.vertical(final, vert, *cfg["vertical"])
    cover = vid / cfg["cover"]
    run([FF, "-y", "-v", "error", "-i", vert, "-loop", "1", "-t", "0.6", "-i", cover,
         "-f", "lavfi", "-t", "0.6", "-i", "anullsrc=r=48000:cl=stereo",
         "-filter_complex", "[0:v]fps=30,setsar=1,format=yuv420p[v0];[1:v]scale=1080:1920,fps=30,setsar=1,format=yuv420p[v1];"
         "[0:a]aresample=48000,aformat=sample_fmts=fltp:channel_layouts=stereo[a0];"
         "[2:a]aformat=sample_fmts=fltp:channel_layouts=stereo[a1];[v0][a0][v1][a1]concat=n=2:v=1:a=1[v][a]",
         "-map", "[v]", "-map", "[a]", "-c:v", "libx264", "-preset", "veryfast", "-crf", "21", "-pix_fmt", "yuv420p",
         *ACODEC, "-movflags", "+faststart", out])


def _ts(t):
    ms = int(round(t * 1000))
    return "%02d:%02d:%02d,%03d" % (ms // 3600000, ms // 60000 % 60, ms // 1000 % 60, ms % 1000)


def _chunks(text, limit=84):
    """Фраза → куски не длиннее limit: сначала по предложениям (короткие склеиваются),
    длинное предложение — по запятой или тире ближе к середине, потом по словам."""
    import re
    sents = [x for x in re.split(r"(?<=[.!?…])\s+", text.strip()) if x]
    pieces = []
    for sn in sents:
        while len(sn) > limit:
            cut = -1
            for m in re.finditer(r"(, | — )", sn):
                if m.end() <= limit and (cut < 0 or abs(m.end() - len(sn) / 2) < abs(cut - len(sn) / 2)):
                    cut = m.end()
            if cut < 0:
                cut = sn.rfind(" ", 0, limit) + 1 or limit
            pieces.append(sn[:cut].strip())
            sn = sn[cut:].strip()
        if sn:
            pieces.append(sn)
    out, cur = [], ""
    for p in pieces:
        if cur and len(cur) + 1 + len(p) > limit:
            out.append(cur)
            cur = p
        else:
            cur = f"{cur} {p}".strip()
    if cur:
        out.append(cur)
    return out


def _two_lines(s, width=42):
    if len(s) <= width:
        return s
    words = s.split()
    best = s
    best_d = 10 ** 9
    for i in range(1, len(words)):
        a, b = " ".join(words[:i]), " ".join(words[i:])
        d = abs(len(a) - len(b))
        if max(len(a), len(b)) <= width + 6 and d < best_d:
            best, best_d = f"{a}\n{b}", d
    return best


def srt(cues, out):
    lines = []
    n = 1
    for start, dur, text in cues:
        parts = _chunks(text)
        total = sum(len(p) for p in parts)
        t = start
        for p in parts:
            d = dur * len(p) / total
            lines.append(f"{n}\n{_ts(t)} --> {_ts(t + d - 0.05)}\n{_two_lines(p)}\n")
            n += 1
            t += d
    Path(out).write_text("\n".join(lines), encoding="utf-8")


def make_srt(key, t0, dm):
    """Субтитры по голосу: реплика крючка, голос ролика со сдвигом t0, реплика концовки."""
    cfg = cfg_of(key)
    vid = ROOT / "videos" / key
    cues = [(0.25, duration(vid / "voice" / "yt_hook.mp3"), cfg["hook_say"])]
    for name, t, text in cfg["voices"]:
        cues.append((t0 + t, duration(vid / "voice" / f"{name}.mp3"), text))
    cues.append((t0 + dm + 0.45, duration(vid / "voice" / "yt_outro.mp3"), cfg["outro_say"]))
    srt(cues, vid / "youtube" / f"{cfg['name']}.ru.srt")


def chapter_marks(chapters):
    """Главы для описания: YouTube требует от 0:00 и не короче 10 с каждую — метка
    сдвигается вперёд до 10 с после предыдущей (крючок с заставкой длятся около 9,8 с)."""
    out, prev = [], None
    for t, name in chapters:
        s = int(t)
        if prev is not None:
            s = max(s, prev + 10)
        out.append(["%d:%02d" % (s // 60, s % 60), name])
        prev = s
    return out


def main(key):
    cfg = cfg_of(key)
    vid = ROOT / "videos" / key
    yt = vid / "youtube"
    tmp = yt / "tmp"
    tmp.mkdir(parents=True, exist_ok=True)
    main_mp4 = vid / cfg["main"]
    hook, dh = build_hook(cfg, vid, tmp)
    intro, di = build_intro(tmp)
    outro, do = build_outro(cfg, vid, tmp, main_mp4)
    dm = duration(main_mp4)
    final = yt / f"{cfg['name']}_youtube.mp4"
    concat([hook, intro, main_mp4, outro], final)
    t0 = dh + di
    make_srt(key, t0, dm)
    chapters = [[0.0, "Самый весёлый момент и заставка"]] + [[t0 + t, n] for t, n in cfg["chapters"]]
    total = duration(final)
    tl = {"hook": dh, "intro": di, "main": dm, "outro": do, "total": total, "main_at": t0, "outro_at": t0 + dm,
          "chapters": chapter_marks(chapters)}
    (yt / "timeline.json").write_text(json.dumps(tl, ensure_ascii=False, indent=1), encoding="utf-8")
    shorts(final, cfg, vid, yt / f"{cfg['name']}_shorts.mp4", tl)
    print(json.dumps(tl, ensure_ascii=False, indent=1))


if __name__ == "__main__":
    args = sys.argv[1:]
    if args and args[0] == "--shorts":   # только Shorts по готовому ролику и timeline.json
        for k in (args[1:] or list(VIDEOS)):
            c = cfg_of(k)
            v = ROOT / "videos" / k
            tl = json.loads((v / "youtube" / "timeline.json").read_text(encoding="utf-8"))
            shorts(v / "youtube" / f"{c['name']}_youtube.mp4", c, v, v / "youtube" / f"{c['name']}_shorts.mp4", tl)
    elif args and args[0] == "--srt":   # только субтитры по готовому timeline.json
        for k in (args[1:] or list(VIDEOS)):
            tl = json.loads((ROOT / "videos" / k / "youtube" / "timeline.json").read_text(encoding="utf-8"))
            make_srt(k, tl["main_at"], tl["main"])
    else:
        for k in (args or list(VIDEOS)):
            main(k)
