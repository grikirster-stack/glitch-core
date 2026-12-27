//! Чары на котиках, которые живут в этом мире (scripts/entities/npc_spell.gd, ADR-029 § 25): склянка
//! зелья превращает жителя Мурграда или горожанина в зверя, а вторая смешивает. Через сорок секунд он
//! снова котик. Ещё они отзываются на рык и на чих героя. Задания, лавка и разговор остаются
//! прежними, в файл мира чары не идут.

use super::{
    folk::Walker,
    ninja::touches,
    potion::{meow, number_of, ways, words::beast_name},
    GameWorld, Omen, STEP,
};
use crate::{
    catalog::{
        balance::{
            NPC_LAUGH_DIST, NPC_SPELL_LAUGH, NPC_SPELL_TIME, PRANK_SPLASH, ROAR_ANSWER, ROAR_HEAR,
            ROAR_VOICES,
        },
        Form,
    },
    hash,
    hero::Voice,
    math::Vec2,
    sound::Sound,
    state::State,
};
use alloc::{string::String, vec::Vec};

/// В такую коробку вокруг середины котика попадает склянка.
pub(super) const BOX: Vec2 = Vec2 { x: 12.0, y: 22.0 };

/// Что говорит заколдованный: превратился, смешался, стал хоть наполовину тирексом, снова котик. На
/// месте `{}` — кто он теперь.
const TURNED: [&str; 3] = [
    "Ой! Я теперь {}!",
    "Мяу?! Я {}! Вот это да!",
    "Щекотно! Смотри, я {}!",
];
const MIXED: [&str; 2] = ["Ого! Я теперь {}!", "Всё смешалось: я {}!"];
const ROARED: [&str; 2] = ["РРРЫ! Ой, простите… Я {}!", "РРРЫ! Не бойся, я {}!"];
const BACK: [&str; 2] = ["Фух, я снова котик!", "Уже всё? А мне понравилось!"];
/// Что говорит сосед, который это видел.
const LAUGHED: [&str; 2] = ["Ха-ха! Сосед — {}!", "Ой, не могу! Глядите: {}!"];
/// Рядом зарычал герой: житель-тирекс рычит в ответ, остальные говорят.
const ROAR_BACK: [&str; 2] = ["РРРЫ! Я тоже тирекс!", "РРРЫ! Давай рычать вместе!"];
const ROAR_HEARD: [&str; 3] = ["Ой! Тут тирекс!", "Вот это рык!", "Мама! А, это ты…"];
/// Рядом герой чихнул.
const BLESS: [&str; 3] = ["Будь здоров!", "Ой, какой чих!", "Не простудись!"];

/// Чары на котике.
#[derive(Clone, Copy, Debug, PartialEq, State)]
pub struct Spell {
    /// Чьё у него тело и чья голова.
    pub body: Form,
    pub head: Option<Form>,
    /// Сколько секунд осталось.
    pub left: f64,
    /// Сколько секунд пасть тирекса ещё открыта.
    pub roar: f64,
    /// Через сколько секунд засмеётся сосед, а сам он зарычит в ответ.
    laugh: Option<f64>,
    answer: Option<f64>,
    /// Сколько реплик он уже сказал.
    said: usize,
}

/// Сколько раз котики превращались, смеялись, пугались рыка и желали здоровья: по этому счёту
/// чередуются реплики.
#[derive(Clone, Copy, Debug, Default, State)]
pub(super) struct Gossip {
    turned: usize,
    laughed: usize,
    startled: usize,
    blessed: usize,
}

/// Котик на улице: житель или горожанин под этим номером.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(super) enum Cat {
    Villager(usize),
    Citizen(usize),
}

impl Spell {
    fn new(body: Form) -> Self {
        Self {
            body,
            head: None,
            left: 0.0,
            roar: 0.0,
            laugh: None,
            answer: None,
            said: 0,
        }
    }

    /// Чары в числах: по ним их сверяют с игрой. Чего уже не ждём, там −1.
    pub fn numbers(&self) -> [f64; 7] {
        [
            number_of(Some(self.body)),
            number_of(self.head),
            self.left,
            self.roar,
            self.laugh.unwrap_or(-1.0),
            self.answer.unwrap_or(-1.0),
            self.said as f64,
        ]
    }

    fn roars(&self) -> bool {
        Voice::of(self.body, self.head) == Some(Voice::Roar)
    }

    /// Следующая реплика из этих. Имя зверя в ней — его нынешнее.
    fn next_line(&mut self, lines: &[&str]) -> String {
        let line = lines[self.said % lines.len()];
        self.said += 1;
        line.replace("{}", &beast_name(self.body, self.head))
    }
}

/// Пора ли: ждали столько секунд. Дождались — больше не ждём.
fn is_due(wait: &mut Option<f64>) -> bool {
    let is_due = wait.as_mut().is_some_and(|left| {
        *left -= STEP;
        *left < 0.0
    });
    if is_due {
        *wait = None;
    }
    is_due
}

impl GameWorld {
    /// Коты, которых может заколдовать склянка: на улице и на виду. Хозяин, который принимает героя у
    /// себя дома, — нет.
    fn street_cats(&self) -> impl Iterator<Item = Cat> + '_ {
        let villagers = self.villagers.iter().enumerate();
        let villagers = villagers.filter(|(_, villager)| !villager.receives());
        let citizens = self.citizens.iter().enumerate();
        let citizens = citizens.filter(|(_, citizen)| citizen.outside);
        let villagers = villagers.map(|(i, _)| Cat::Villager(i));
        villagers.chain(citizens.map(|(i, _)| Cat::Citizen(i)))
    }

    fn walker(&self, cat: Cat) -> &Walker {
        match cat {
            Cat::Villager(i) => &self.villagers[i].body,
            Cat::Citizen(i) => &self.citizens[i].body,
        }
    }

    fn spell_on(&mut self, cat: Cat) -> &mut Option<Spell> {
        match cat {
            Cat::Villager(i) => &mut self.villagers[i].body.spell,
            Cat::Citizen(i) => &mut self.citizens[i].body.spell,
        }
    }

    fn say_by(&mut self, cat: Cat, words: String) {
        match cat {
            Cat::Villager(i) => self.villagers[i].say(words),
            Cat::Citizen(i) => self.citizens[i].say(words),
        }
    }

    /// Кот, в которого попала бы склянка в этой точке: он не дальше `margin` пикселей от неё.
    pub(super) fn street_cat_at(&self, at: Vec2, margin: f64) -> Option<Cat> {
        let mut cats = self.street_cats();
        cats.find(|&cat| touches((self.walker(cat).at, BOX), margin, at))
    }

    /// Под курсором ли кот, в которого можно бросить склянку зелья.
    pub fn is_cat_aimed(&self, at: Vec2) -> bool {
        self.street_cat_at(at, 0.0).is_some()
    }

    /// Склянка под этим номером разбилась: каждый кот рядом заколдован.
    pub(super) fn bewitch(&mut self, at: Vec2, form: Form, flask: u32) {
        let hit = |&cat: &Cat| touches((self.walker(cat).at, BOX), PRANK_SPLASH, at);
        let hit: Vec<Cat> = self.street_cats().filter(hit).collect();
        for cat in hit {
            self.turn_cat(cat, form, flask);
        }
    }

    /// Котик превратился, превращённый смешался, а то же зелье только продлило чары. Какой половине
    /// достанется второе, решает номер склянки.
    fn turn_cat(&mut self, cat: Cat, form: Form, flask: u32) {
        let at = self.walker(cat).at;
        let place = self.spell_on(cat);
        let was = *place;
        let mut spell = was.unwrap_or(Spell::new(form));
        if was.is_some() {
            let ways = ways(spell.body, spell.head, form);
            let way = hash::int(flask.into()) as usize % ways.len().max(1);
            if let Some(&(body, head)) = ways.get(way) {
                (spell.body, spell.head) = (body, Some(head));
            }
        }
        spell.left = NPC_SPELL_TIME;
        (spell.laugh, spell.answer) = (Some(NPC_SPELL_LAUGH), None);
        let lines: &[&str] = match spell.head {
            _ if spell.roars() => &ROARED,
            Some(_) => &MIXED,
            None => &TURNED,
        };
        let words = spell.next_line(lines);
        *place = Some(spell);
        self.gossip.turned += 1;
        let (volume, pitch) = meow(spell.roars());
        self.hear_from(at, Sound::CatMeow, volume, pitch);
        self.say_by(cat, words);
    }

    /// Ход чар на этом котике, сразу после его собственного.
    pub(super) fn tend_spell(&mut self, cat: Cat) {
        let place = self.spell_on(cat);
        let Some(mut spell) = *place else { return };
        spell.left -= STEP;
        if spell.left <= 0.0 {
            *place = None;
            self.wake_from_spell(cat);
            return;
        }
        let laughs = is_due(&mut spell.laugh);
        spell.roar = (spell.roar - STEP).max(0.0);
        let answers = is_due(&mut spell.answer);
        if answers {
            spell.roar = Voice::Roar.seconds();
        }
        *place = Some(spell);
        if laughs {
            self.laugh_at(cat, &spell);
        }
        if answers {
            self.roar_back(cat);
        }
    }

    /// Чары прошли: дымка — и снова котик. Горожанин ночью дома, его не видно.
    fn wake_from_spell(&mut self, cat: Cat) {
        if matches!(cat, Cat::Citizen(i) if !self.citizens[i].outside) {
            return;
        }
        let at = self.walker(cat).at;
        self.omens.push(Omen::Puff { at });
        self.say_by(cat, BACK[self.gossip.turned % BACK.len()].into());
    }

    /// Ближайший котик рядом, который сам не заколдован и молчит, смеётся.
    fn laugh_at(&mut self, cat: Cat, spell: &Spell) {
        let at = self.walker(cat).at;
        let mut near = NPC_LAUGH_DIST;
        let mut witness = None;
        for other in self.street_cats() {
            let body = self.walker(other);
            let away = body.at.distance_to(at);
            let is_calm = body.spell.is_none() && body.speech.is_none();
            if other != cat && is_calm && away < near {
                (near, witness) = (away, Some(other));
            }
        }
        let Some(witness) = witness else { return };
        let line = LAUGHED[self.gossip.laughed % LAUGHED.len()];
        self.gossip.laughed += 1;
        let words = line.replace("{}", &beast_name(spell.body, spell.head));
        self.say_by(witness, words);
        let at = self.walker(witness).at;
        self.hear_from(at, Sound::CatMeow, -10.0, 1.35);
    }

    // ------------------------------------------------------------------ РЫК И ЧИХ ГЕРОЯ

    /// Котики рядом слышат рык или чих героя (`NpcSpell._speak`): ближние, кто молчит, говорят по
    /// фразе, а жители-тирексы на рык зарычат сами.
    pub(super) fn answer_voice(&mut self, voice: Voice) {
        let at = self.hero.position;
        let roars = voice == Voice::Roar;
        let (lines, first): (&[&str], _) = if roars {
            (&ROAR_HEARD, self.gossip.startled)
        } else {
            (&BLESS, self.gossip.blessed)
        };
        let away = |cat: Cat| (self.walker(cat).at.distance_to(at), cat);
        let mut near: Vec<(f64, Cat)> = self.street_cats().map(away).collect();
        near.retain(|&(away, _)| away <= ROAR_HEAR);
        near.sort_by(|(a, _), (b, _)| a.total_cmp(b));
        let mut voices = 0;
        for (_, cat) in near {
            let is_silent = self.walker(cat).speech.is_none();
            let trex = self.spell_on(cat).as_mut();
            if let Some(spell) = trex.filter(|spell| roars && spell.roars()) {
                spell.answer = Some(ROAR_ANSWER);
            } else if voices < ROAR_VOICES as usize && is_silent {
                self.say_by(cat, lines[(first + voices) % lines.len()].into());
                voices += 1;
            }
        }
        if roars {
            self.gossip.startled += voices;
        } else {
            self.gossip.blessed += voices;
        }
    }

    /// Житель-тирекс рычит в ответ герою.
    fn roar_back(&mut self, cat: Cat) {
        let body = self.walker(cat);
        let (at, facing, is_silent) = (body.at, body.facing, body.speech.is_none());
        self.omens.push(Omen::Voiced {
            at,
            facing,
            voice: Voice::Roar,
            by_hero: false,
        });
        if let Some(spell) = self.spell_on(cat).as_mut().filter(|_| is_silent) {
            let words = spell.next_line(&ROAR_BACK);
            self.say_by(cat, words);
        }
    }
}
