"""Шортсы «Звёздное зёрнышко»: реплики и голоса шести коротких вертикальных историй.

Голоса героев — те же, что в «Звёздном зёрнышке 3» (star3_lines.py). Новые — только у тех, кто в третьей
части молчал: хозяин лапы из воды, выросшее зёрнышко, одно подозрительное лицо на стене.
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
}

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
}

# Кто говорит: имя и цвет таблички.
GREEN, BLUE, CREAM, CORAL, GOLD, MINT = "#B5E61D", "#7FB8FF", "#F6EBD8", "#FF8E7A", "#FFE7A0", "#7FE6D2"
WHO = {
    "zel": ("Зелёнчик", GREEN), "guest": ("Гость", CREAM), "sage": ("Мудрец", CORAL), "deep": ("Лапа", GOLD),
    "star": ("Зёрнышко", GOLD), "odd": ("Не кот", BLUE), "face": ("Синие лица", BLUE),
}


def who(key):
    """Имя и цвет говорящего."""
    voice = LINES[key][0]
    return WHO["face" if voice.startswith("face") else voice]
