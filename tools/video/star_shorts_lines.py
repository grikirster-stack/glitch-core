"""Шортсы «Звёздное зёрнышко»: реплики и голоса коротких вертикальных историй по всем трём частям.

Голоса героев — те же, что в «Звёздном зёрнышке 3» (star3_lines.py). Новые — только у тех, кто в третьей
части молчал: хозяин лапы из воды, выросшее зёрнышко, одно подозрительное лицо на стене.
Ролики по первой и второй частям говорят голосами тех частей (star2_director.py: «как в первой части»).
"""
from star3_lines import VOICES as STAR3

VOICES = {
    **{name: STAR3[name] for name in ("guest", "sage", "face_man", "face_lady", "face_girl", "face_boy", "face_queen")},
    # Зелёнчик — как в первых двух частях (star2_director.py).
    "zel": {"voice_id": "Russian_ReliableMan", "speed": 1.0, "pitch": 2},
    # Хозяин лапы: очень низкий и спокойный; ещё ниже его опускает сведение.
    "deep": {"mix": [("Russian_AttractiveGuy", 70), ("Ukrainian_WiseScholar", 30)], "speed": 0.8, "pitch": -9},
    # Зёрнышко, когда выросло: большое, тёплое и сонное.
    "star": {"voice_id": "Russian_AmbitiousWoman", "speed": 0.82, "pitch": -6},
    # Лицо, которое не кот.
    "odd": {"voice_id": "Russian_Bad-temperedBoy", "speed": 1.0, "pitch": -5},
    # Стражи нор Тим и Кир — голоса первой части (из них же во второй сложен хор колеса).
    "tim": {"voice_id": "Russian_Bad-temperedBoy", "speed": 1.05, "pitch": 1},
    "kir": {"voice_id": "Spanish_EnergeticBoy", "speed": 1.0, "pitch": 0},
    # Радужный кот: им говорит и Мурлит, из которого он выходит, и медный Смотритель (эхо — в сведении).
    "murlit": {"voice_id": "Russian_AttractiveGuy", "speed": 0.85, "pitch": -2},
    "watch": {"voice_id": "Russian_AttractiveGuy", "speed": 0.85, "pitch": -2},
    # Пыхтуны.
    "pyh": {"voice_id": "Russian_Bad-temperedBoy", "speed": 1.15, "pitch": 8},
    "puh": {"voice_id": "Spanish_EnergeticBoy", "speed": 1.1, "pitch": 7},
    # Старший белый котик на колесе: тембр его же хора.
    "boss": {"voice_id": "Russian_Bad-temperedBoy", "speed": 0.95, "pitch": 5},
}

CHANT = "Крути колесо — дари воду!"     # песня колеса из второй части

# ключ → (голос, что читает голос, подпись)
LINES = {
    # 1. «Дай лапу!»
    "paw_z1": ("zel", "Дай лапу!", "Дай лапу!"),
    "paw_z2": ("zel", "Другую!", "Другую!"),
    "paw_z3": ("zel", "Хороший котик!", "Хороший котик!"),
    "paw_g1": ("deep", "А теперь ты.", "А теперь ты."),
    "paw_g2": ("deep", "Другую.", "Другую."),
    "paw_g3": ("deep", "Хороший котик.", "Хороший котик."),
    # 2. «Один из них не кот»
    "odd_man": ("face_man", "Мяу!", "Мяу"),
    "odd_lady": ("face_lady", "Мяу!", "Мяу"),
    "odd_girl": ("face_girl", "Мяу!", "Мяу"),
    "odd_boy": ("face_boy", "Мяу!", "Мяу"),
    "odd_queen": ("face_queen", "Мяу!", "Мяу"),
    "odd_woof": ("odd", "Гав!", "Гав!"),
    "odd_meow": ("odd", "Мяу?", "…Мяу?"),
    # 3. «Мудрец занят»
    "sage_z1": ("zel", "О, мудрец!", "О мудрец!"),
    "sage_z2": ("zel", "В чём смысл жизни?", "В чём смысл жизни?"),
    "sage_f1": ("face_lady", "Смысл...", "Смысл…"),
    "sage_f2": ("face_man", "Смысл...", "Смысл…"),
    "sage_f3": ("face_girl", "Смысл...", "Смысл…"),
    "sage_m1": ("sage", "Стучаться надо.", "Стучаться надо."),
    "sage_f4": ("face_lady", "Стучаться...", "Стучаться…"),
    "sage_f5": ("face_boy", "Стучаться...", "Стучаться…"),
    "sage_m2": ("sage", "Занято!", "Занято!"),
    # 4. «Гонка кресел»
    "race_31": ("face_man", "Три!", "Три!"),
    "race_32": ("face_lady", "Три!", "Три!"),
    "race_33": ("face_boy", "Три!", "Три!"),
    "race_21": ("face_man", "Два!", "Два!"),
    "race_22": ("face_lady", "Два!", "Два!"),
    "race_23": ("face_boy", "Два!", "Два!"),
    "race_g1": ("guest", "Догоняй!", "Догоняй!"),
    "race_m1": ("sage", "Турбо.", "Турбо."),
    "race_p1": ("star", "Тс-с. Я сплю.", "Тс-с. Я сплю."),
    "race_g2": ("guest", "Ничья?", "Ничья?"),
    "race_m2": ("sage", "Ничья.", "Ничья."),
    # 5. «Дай имя»
    "name_g1": ("guest", "Ты — дерево.", "Ты — дерево."),
    "name_g2": ("guest", "Ты — дом.", "Ты — дом."),
    "name_g3": ("guest", "Ты — фонарь.", "Ты — фонарь."),
    "name_g4": ("guest", "А ты кто?", "А ты кто?"),
    "name_g5": ("guest", "А ты?", "А ты?"),
    # 6. «Посадил звезду»
    "seed_z1": ("zel", "Расти!", "Расти!"),
    "seed_z2": ("zel", "Не растёт...", "Не растёт…"),
    "seed_p1": ("star", "Мур.", "Мур."),
    "seed_z3": ("zel", "Выросло.", "…Выросло."),
    # 7. «Ещё пять минуточек» (первая часть: норы, каменный Мурлит)
    "wake_z1": ("zel", "Проснись, Мурлит!", "Проснись, Мурлит!"),
    "wake_c1": ("murlit", "Ещё пять минуточек...", "Ещё пять минуточек…"),
    "wake_t1": ("tim", "Подъём!", "Подъём!"),
    "wake_k1": ("kir", "Кис-кис-кис... Рыбка!", "Кис-кис-кис… Рыбка!"),
    "wake_c2": ("murlit", "Ням.", "Ням."),
    "wake_z2": ("zel", "Коты — они и в камне коты.", "Коты — они и в камне коты."),
    # 8. «Красная точка» (первая часть)
    "dot_t1": ("tim", "Зёрнышко — в нишу!", "Зёрнышко — в нишу!"),
    "dot_z1": ("zel", "Не сейчас.", "Не сейчас."),
    "dot_z2": ("zel", "Эй!", "…Эй!"),
    "dot_k1": ("kir", "Работает каждый раз.", "Работает каждый раз."),
    # 9. «Без рыбки не крутим» (вторая часть: колесо воды). Заготовки хора — голосами Тима и Кира.
    "wheel_t": ("tim", CHANT, CHANT),
    "wheel_k": ("kir", CHANT, CHANT),
    "wheel_nt": ("tim", "Не крутим!", "Не крутим!"),
    "wheel_nk": ("kir", "Не крутим!", "Не крутим!"),
    "wheel_w1": ("choir", CHANT, CHANT),
    "wheel_b1": ("boss", "Без рыбки не крутим.", "Без рыбки не крутим."),
    "wheel_w2": ("choir", "Не крутим!", "Не крутим!"),
    "wheel_b2": ("boss", "Другое дело!", "Другое дело!"),
    "wheel_w3": ("choir", CHANT, CHANT),
    # 10. «Подзорная труба» (вторая часть: башня Смотрителя)
    "scope_c1": ("watch", "Добрые пыхтуны! Где же вы?", "Добрые пыхтуны! Где же вы?"),
    "scope_p1": ("pyh", "Мы тут!", "Мы тут!"),
    "scope_u1": ("puh", "И я!", "И я!"),
    "scope_c2": ("watch", "Вижу.", "…Вижу."),
}

# Хор белых котиков колеса (как CHOIR второй части): ключ → слои [заготовка, полутона, задержка мс,
# громкость] и темп всего хора (больше 1 — быстрее и выше).
CHOIR = {
    "wheel_w1": ([("wheel_t", 4, 0, 0.7), ("wheel_k", 5, 40, 0.65), ("wheel_t", 7, 85, 0.5), ("wheel_k", 2, 20, 0.5),
                  ("wheel_t", 9, 120, 0.4), ("wheel_k", 8, 65, 0.4)], 1.0),
    "wheel_w2": ([("wheel_nt", 4, 0, 0.75), ("wheel_nk", 5, 30, 0.7), ("wheel_nt", 7, 70, 0.55), ("wheel_nk", 2, 15, 0.55),
                  ("wheel_nt", 9, 95, 0.45), ("wheel_nk", 8, 50, 0.45)], 1.0),
    "wheel_w3": ([("wheel_t", 4, 0, 0.7), ("wheel_k", 5, 30, 0.65), ("wheel_t", 7, 60, 0.5), ("wheel_k", 2, 15, 0.5),
                  ("wheel_t", 9, 90, 0.4), ("wheel_k", 8, 45, 0.4)], 1.45),
}

# Реплики со своим темпом и чувством: ключ → поправка к голосу.
MANNER = {
    "paw_z1": {"speed": 1.05, "emotion": "happy"},
    "paw_z2": {"speed": 1.05, "emotion": "happy"},
    "paw_z3": {"speed": 1.05, "emotion": "happy"},
    "sage_z1": {"speed": 1.05},
    "sage_z2": {"speed": 1.08},
    "seed_z2": {"emotion": "sad", "speed": 0.95},
    "seed_z3": {"emotion": "fearful", "speed": 0.9},
    "odd_woof": {"speed": 1.1, "emotion": "happy"},
    "race_m1": {"speed": 0.95},
    "wake_z1": {"speed": 1.05},
    "wake_c1": {"speed": 0.74, "emotion": "sad"},
    "wake_t1": {"speed": 1.1, "emotion": "angry"},
    "wake_k1": {"speed": 1.05, "emotion": "happy"},
    "wake_c2": {"speed": 0.8},
    "wake_z2": {"speed": 0.95},
    "dot_t1": {"emotion": "angry"},
    "dot_z1": {"speed": 0.95},
    "dot_z2": {"emotion": "surprised"},
    "dot_k1": {"emotion": "happy"},
    "wheel_b1": {"speed": 0.9},
    "wheel_b2": {"emotion": "happy"},
    "scope_c1": {"speed": 0.9},
    "scope_p1": {"emotion": "happy"},
    "scope_u1": {"emotion": "happy"},
    "scope_c2": {"speed": 0.85},
}

# Кто говорит: имя и цвет таблички.
GREEN, BLUE, CREAM, CORAL, GOLD, MINT = "#B5E61D", "#7FB8FF", "#F6EBD8", "#FF8E7A", "#FFE7A0", "#7FE6D2"
WHO = {
    "zel": ("Зелёнчик", GREEN), "guest": ("Гость", CREAM), "sage": ("Мудрец", CORAL), "deep": ("Лапа", GOLD),
    "star": ("Зёрнышко", GOLD), "odd": ("Не кот", BLUE), "face": ("Синие лица", BLUE),
    "tim": ("Тим", "#B49CFF"), "kir": ("Кир", "#F2D24A"), "murlit": ("Мурлит", "#6FF5E0"),
    "watch": ("Смотритель", "#F08A5A"), "pyh": ("Пых", "#F4F0EA"), "puh": ("Пух", "#C9A8E8"),
    "boss": ("Работник", "#DCCBE8"), "choir": ("Работники", "#DCCBE8"),
}


def who(key):
    """Имя и цвет говорящего."""
    voice = LINES[key][0]
    return WHO["face" if voice.startswith("face") else voice]
