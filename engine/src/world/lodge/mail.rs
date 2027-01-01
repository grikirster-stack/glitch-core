//! Письма почты Снега: Ива даёт их по одному, жители читают вслух, а на дощечке прибавляются марки. Кому какое — в
//! [`crate::lodge::MAIL`].

use crate::{
    body::cell_of,
    catalog::{Item, Tile},
    godot::Variant,
    inventory::Stack,
    lodge::{FarMail, Site, Skit, Voice, MAIL},
    math::Vec2,
    sound::Sound,
    state::State,
    terrain::Biome,
    world::{
        memo::{Memo, StoryStep},
        GameWorld,
    },
    worldgen::Cell,
};
use core::mem::replace;

/// До ящика достаёт клавиша E.
const BOX_REACH: f64 = 30.0;
/// Письмо взяли или отдали — столько секунд карточка ведёт к адресату, а потом обратно, за маркой. Дальше она о своём.
pub(super) const LEADS: f64 = 240.0;
/// Почтальону Снега — салют, каждому котику столько ракет.
const ROCKETS: u32 = 3;

const TAKEN: &str = "Письмо у тебя! Отдай его тому, над кем прыгает голубой конверт.";
const GIVEN: &str = "Письмо доставлено! На почте тебя ждёт марка.";
const POSTMAN: &str = "Ты теперь почтальон Снега! Ива дала тебе фейерверки: запусти их в небо.";

/// Куда по почтовым делам ведёт карточка: к тому, кому письмо, или на почту — за маркой, с флажком.
#[derive(Clone, Copy, Debug)]
pub(in crate::world) enum Errand<'a> {
    Letter(&'a str),
    Stamp,
    Flag,
}

/// Почтовая сумка: что уже отнесли.
#[derive(Clone, Debug, Default, State)]
pub struct Bag {
    /// Сколько писем отнесли и сколько марок за них уже висит на дощечке.
    brought: u8,
    pub stamps: u8,
    /// Письмо под номером `brought` взяли и ещё не отдали. И напомнили ли уже о нём.
    is_carried: bool,
    is_reminded: bool,
    /// Сколько секунд карточка ещё ведёт по почтовым делам.
    pub(super) lead: f64,
    /// Дальняя почта. Её помнит вся игра, а здесь — то, что видно в этом краю. И вела ли уже к ней карточка с посадки.
    pub far: FarMail,
    pub(super) has_led: bool,
}

impl Bag {
    pub(super) fn read(file: &Variant) -> Self {
        let count = |key, most| file.int(key, 0).clamp(0, most) as u8;
        let brought = count("brought", MAIL.len() as i64);
        let stamps = count("stamps", brought.into());
        let is_carried = file.flag("carried", false) && usize::from(brought) < MAIL.len();
        Self {
            brought,
            stamps,
            is_carried,
            is_reminded: false,
            // Вернулись в игру с письмом — карточка напомнит, чьё оно.
            lead: if is_carried || brought > stamps {
                LEADS
            } else {
                0.0
            },
            ..Self::default()
        }
    }

    pub(super) fn save(&self, file: &mut Variant) {
        file.set("brought", i64::from(self.brought));
        file.set("stamps", i64::from(self.stamps));
        file.set("carried", self.is_carried);
    }

    /// Письмо отдали, а марку за него ещё не повесили.
    pub(super) fn owes_stamp(&self) -> bool {
        self.brought > self.stamps
    }

    /// Все марки на дощечке: это почтальон Снега.
    pub(super) fn is_postman(&self) -> bool {
        usize::from(self.stamps) == MAIL.len()
    }
}

impl GameWorld {
    /// Почтовые дела, с которых начинают разговор: марка, новое письмо или напоминание о том, что уже взяли.
    pub(super) fn mail_skit(&mut self, asked: bool) -> Option<Skit> {
        if self.lodge.bag.owes_stamp() {
            return Some(Skit::Stamp(self.lodge.bag.stamps));
        }
        if let Some(far) = self.far_skit(asked) {
            return Some(far);
        }
        if asked && self.has_letter_to_send() {
            return Some(Skit::Errand(self.lodge.bag.brought));
        }
        let bag = &mut self.lodge.bag;
        let waits = asked && bag.is_carried && !replace(&mut bag.is_reminded, true);
        waits.then_some(Skit::Waits)
    }

    /// Есть ли у Ивы письмо, которое некому отнести: тогда над ней прыгает конверт. Ночью почту не носят, а в мире, где
    /// жителя описал автор, письма к нему нет. Почтальону Снега она после них даёт сумку с дальней почтой.
    pub fn has_letter_to_send(&self) -> bool {
        let Bag {
            brought,
            stamps,
            is_carried,
            ..
        } = self.lodge.bag;
        let mail = MAIL.get(usize::from(brought));
        let is_open = self.land.biome == Biome::Snow && self.lodge.is_out && self.lodge.has_met;
        let is_free = !is_carried && brought == stamps;
        is_open
            && is_free
            && !self.clock.is_night()
            && !self.owes_hint()
            && (self.has_far_bag() || mail.is_some_and(|mail| self.lives_here(mail.to)))
    }

    fn lives_here(&self, npc: usize) -> bool {
        let villager = self.villagers.get(npc).filter(|it| !it.is_gone);
        villager.is_some() && !self.tale.locals[npc].is_own
    }

    /// Кому письмо, которое сейчас несут: над этим жителем прыгает конверт.
    pub fn mail_to(&self) -> Option<usize> {
        let bag = &self.lodge.bag;
        let mail = MAIL.get(usize::from(bag.brought));
        let mail = mail.filter(|_| bag.is_carried)?;
        self.lives_here(mail.to).then_some(mail.to)
    }

    /// Куда по почтовым делам ведёт карточка. `None` — никуда.
    pub(in crate::world) fn mail_lead(&self) -> Option<(Errand<'_>, Vec2)> {
        let site = self.lodge.site.filter(|_| self.lodge.bag.lead > 0.0)?;
        if let Some(npc) = self.mail_to() {
            let villager = &self.villagers[npc];
            let at = if villager.receives() {
                villager.home
            } else {
                villager.body.at
            };
            return Some((Errand::Letter(self.npc_name(npc)), at));
        }
        if self.lodge.bag.owes_stamp() {
            return Some((Errand::Stamp, site.seat(Voice::First)));
        }
        self.far_lead(site)
    }

    pub(super) fn take_mail(&mut self, site: Site) {
        let bag = &mut self.lodge.bag;
        (bag.is_carried, bag.is_reminded, bag.lead) = (true, false, LEADS);
        self.hear_from(site.seat(Voice::First), Sound::Pickup, -6.0, 0.9..=1.0);
        self.recite_all(TAKEN);
        self.jot_all(Memo::Story(StoryStep::LetterTaken));
    }

    /// Житель, с которым заговорили, получает своё письмо и читает его вслух. `None` — письма для него нет.
    pub(in crate::world) fn hand_letter(&mut self, npc: usize) -> Option<&'static str> {
        self.mail_to().filter(|&to| to == npc)?;
        let bag = &mut self.lodge.bag;
        let mail = &MAIL[usize::from(bag.brought)];
        bag.brought += 1;
        (bag.is_carried, bag.lead) = (false, LEADS);
        let number = bag.brought.into();
        self.pay_mail(number);
        self.hear(Sound::Coin, -6.0, 1.1);
        self.recite_all(GIVEN);
        self.jot(Memo::Story(StoryStep::LetterGiven));
        Some(mail.words)
    }

    pub(super) fn hang_stamp(&mut self, site: Site) {
        let bag = &mut self.lodge.bag;
        bag.stamps += 1;
        bag.lead = 0.0;
        let is_postman = bag.is_postman();
        self.hear_from(site.seat(Voice::Second), Sound::Place, -6.0, 1.3);
        if is_postman {
            self.hear_from(site.hearth(), Sound::Fanfare, -6.0, 1.0);
            self.each_cat(|world| {
                world.hand_over(Stack::new(Item::FIREWORK, ROCKETS));
            });
            self.recite_all(POSTMAN);
            self.jot_all(Memo::Story(StoryStep::Postman));
        }
    }

    /// Почтовый ящик, до которого достаёт клавиша E: середина его клетки. Клетку застроили — ящика не видно.
    pub fn postbox_at_hand(&self) -> Option<Vec2> {
        let is_post = self.land.biome == Biome::Snow && !self.hero.indoors;
        let at = self.lodge.site.filter(|_| is_post)?.postbox();
        let (x, y) = cell_of(at);
        let is_free = self.cells.tile(x, y) == Tile::AIR.0;
        let is_free = is_free && self.building_at(Cell { x, y }).is_none();
        let near = self.hero.position.distance_to(at) < BOX_REACH;
        (is_free && near).then_some(at)
    }
}
