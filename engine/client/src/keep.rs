//! Когда мир и кошелёк ложатся на диск. Пишет их писарь ([`worlds::Clerk`]), а игра идёт дальше; что ему не по силам —
//! первая копия карты из мастерской, спор с другим окном, — пишет сама игра, как и раньше.
//!
//! Пока поручение не вернулось, `version`, `wallet` и `file` говорят о прежней записи. Поэтому всё, что решает по ним, —
//! выход, загрузка, новый мир — сперва дожидается писаря: [`App::settle`].

use crate::{
    worlds::{
        self,
        clerk::{Answer, Draft, Field, Job, Shelf, Writ},
    },
    App,
};
use mur_glitch_core::godot::Variant;
use std::path::PathBuf;

#[cfg(test)]
mod tests;

/// Зачем писать мир. Писарь занят — подождёт до следующего кадра.
#[derive(Clone, Copy, Default)]
pub(crate) struct Due {
    /// Рассвело или котолёт прилетел в другой край.
    pub dawn: bool,
    /// Копия этого рассвета ляжет и в историю.
    pub day: Option<i64>,
    /// В мастерской прошли две минуты.
    pub editor: bool,
    /// В главе сделано ещё одно дело.
    pub deed: bool,
    /// Игрок нажал «Сохранить».
    pub button: bool,
}

impl Due {
    pub(crate) fn is_any(self) -> bool {
        self.dawn || self.editor || self.deed || self.button
    }
}

/// Остаток на обоих счетах: общем и на навыки.
type Balance = (Option<i64>, Option<i64>);

/// Что отдали писарю.
pub(crate) enum Slip {
    /// Один кошелёк или мир вместе с ним. Файл — какой был открыт.
    Purse(Balance, PathBuf),
    World(Balance, PathBuf, Due),
    Jots(Vec<Jot>),
}

/// Заметка в профиль: рекорд, новая птица, итог ярмарки.
pub(crate) struct Jot {
    field: Field,
    /// Что сказать, если она не записалась. Пусто — не беда.
    sorry: &'static str,
}

impl App {
    /// Прежде чем решать по файлам мира и кошелька, дожидаемся писаря.
    pub fn settle(&mut self) {
        if let Some(answer) = self.clerk.wait() {
            self.accept(answer);
        }
        let jots = std::mem::take(&mut self.jots);
        self.write_jots(&jots);
    }

    /// Писарь закончил — запоминаем, что теперь на диске.
    pub(crate) fn hear_clerk(&mut self) {
        if let Some(answer) = self.clerk.answer() {
            self.accept(answer);
        }
    }

    fn entrust(&mut self, writ: Writ, slip: Slip) {
        self.slip = Some(slip);
        self.clerk.take(writ);
        self.hear_clerk();
    }

    fn accept(&mut self, answer: Answer) {
        let Answer {
            bill,
            file,
            is_done,
        } = answer;
        let (balance, path, due) = match self.slip.take() {
            Some(Slip::Purse(balance, path)) => (balance, path, None),
            Some(Slip::World(balance, path, due)) => (balance, path, Some(due)),
            Some(Slip::Jots(jots)) if !is_done => return self.write_jots(&jots),
            _ => return,
        };
        debug_assert_eq!(self.file, path, "мир сменили, не дождавшись писаря");
        let is_paid = bill.is_some();
        if let Some(bill) = bill {
            self.wallet.keep(bill);
        }
        if is_done || is_paid {
            // Мир с этой покупкой пока только в памяти, если писали один кошелёк или до мира дело не дошло.
            let is_owner = self.scene.as_ref().is_some_and(|s| !s.is_visiting());
            self.fish = balance;
            self.purse_pending = false;
            self.purse_ahead |= is_owner && self.version.is_some();
        }
        if let Some(file) = file {
            self.purse_ahead = false;
            self.file = file.path().to_owned();
            self.version = Some(file);
            self.first_write = false;
            self.reload.cancel();
        }
        match due {
            Some(due) if is_done => self.tell_written(due, true),
            Some(due) => self.write_due(due),
            None if is_done => (),
            None => self.record_purse(false),
        }
    }

    /// Записать мир, если пора.
    pub(crate) fn keep_world(&mut self) {
        if !self.due.is_any() || self.clerk.is_busy() {
            return;
        }
        let due = std::mem::take(&mut self.due);
        match self.world_writ(due.day) {
            Some((writ, balance)) => {
                let slip = Slip::World(balance, self.file.clone(), due);
                self.entrust(writ, slip);
            }
            None => self.write_due(due),
        }
    }

    /// Приход и траты на любой из двух счетов записываются сразу, а занят писарь — как только он вернётся.
    pub(crate) fn keep_purse(&mut self) {
        let balance = self.balance();
        if balance.is_none_or(|balance| balance == self.fish) || self.clerk.is_busy() {
            return;
        }
        match self.purse_writ() {
            Some((writ, balance)) => {
                let slip = Slip::Purse(balance, self.file.clone());
                self.entrust(writ, slip);
            }
            None => self.record_purse(false),
        }
    }

    /// Запомнить в профиле. Запишет писарь, когда освободится, а дождаться его — дело [`App::settle`].
    pub(crate) fn jot(
        &mut self,
        section: &'static str,
        key: &'static str,
        value: Variant,
        sorry: &'static str,
    ) {
        let is_same = |jot: &Jot| (jot.field.0, jot.field.1) == (section, key);
        self.jots.retain(|jot| !is_same(jot));
        let field = (section, key, value);
        self.jots.push(Jot { field, sorry });
    }

    /// Заметки ждут, пока писарь занят миром и кошельком, и уходят на диск все разом.
    pub(crate) fn keep_jots(&mut self) {
        if self.jots.is_empty() || self.clerk.is_busy() {
            return;
        }
        let jots = std::mem::take(&mut self.jots);
        let writ = Writ {
            own: self.worlds.clone(),
            path: self.file.clone(),
            bill: None,
            job: Job::Fields(jots.iter().map(|jot| jot.field.clone()).collect()),
        };
        self.entrust(writ, Slip::Jots(jots));
    }

    /// Записать заметки самим.
    fn write_jots(&mut self, jots: &[Jot]) {
        let fields = jots.iter().map(|jot| jot.field.clone());
        if jots.is_empty() || worlds::set_fields(&self.worlds, fields).is_ok() {
            return;
        }
        let Some(scene) = &mut self.scene else {
            return;
        };
        let mut sorry: Vec<_> = jots.iter().map(|jot| jot.sorry).collect();
        sorry.dedup();
        for words in sorry.into_iter().filter(|words| !words.is_empty()) {
            scene.say(words);
        }
    }

    fn balance(&self) -> Option<Balance> {
        let purse = &self.scene.as_ref()?.world().purse;
        Some((purse.fish, purse.skill_fish()))
    }

    /// Записать мир самим и сказать, как вышло.
    fn write_due(&mut self, due: Due) {
        self.due = due;
        let is_written = self.store().is_ok();
        self.tell_written(due, is_written);
    }

    fn tell_written(&mut self, due: Due, is_written: bool) {
        let Some(scene) = &mut self.scene else {
            return;
        };
        if is_written {
            if due.button {
                scene.saved();
            }
            if due.editor {
                scene.say("Запись легла.");
            }
            return;
        }
        if due.button {
            scene.warn("Ошибка записи. Попробуй ещё раз");
        }
        if due.dawn {
            scene.say("Мир не записался");
        }
        if due.deed {
            scene.say("Путевой журнал не записался");
        }
    }

    /// Поручение записать мир вместе с кошельком. `None` — такой мир игра пишет сама.
    fn world_writ(&mut self, day: Option<i64>) -> Option<(Writ, Balance)> {
        if self.pending_pass || self.purse_pending {
            return None;
        }
        let scene = self.scene.as_mut()?;
        let is_over = scene.is_story_over() || scene.world().is_over();
        let is_map = scene.world().is_workshop() || scene.map_start.is_some();
        // Край, где только погуляли, в список миров не просится.
        let is_wanted =
            scene.touched || self.purse_ahead || !self.first_write && self.file.exists();
        if scene.is_visiting() || is_over || is_map || !is_wanted {
            return None;
        }
        let shelf = match &self.version {
            _ if self.first_write => Shelf::New,
            Some(file) => Shelf::Same(file.clone()),
            None if scene.world().is_story() => Shelf::Journal,
            None => return None,
        };
        scene.store_view();
        let draft = match scene.shot_to_save() {
            Some(shot) => Draft::Shot(shot, scene.world().screen_notes()),
            None => {
                scene.empty_hand();
                scene.wake_home();
                let world = scene.world();
                let mut tree: Variant = world.save();
                world.save_screen(&mut tree);
                Draft::Tree(tree)
            }
        };
        let purse = &scene.world().purse;
        let balance = (purse.fish, purse.skill_fish());
        let bill = self.wallet.bill(&self.profile, purse).ok()?;
        self.reload.cancel();
        self.keep_colors();
        self.retry_show();
        let writ = Writ {
            own: self.worlds.clone(),
            path: self.file.clone(),
            bill,
            job: Job::World(draft, shelf, day),
        };
        Some((writ, balance))
    }

    /// Поручение записать один кошелёк. `None` — игра разберётся с ним сама.
    fn purse_writ(&mut self) -> Option<(Writ, Balance)> {
        if self.purse_pending {
            return None;
        }
        let scene = self.scene.as_ref()?;
        let purse = &scene.world().purse;
        let balance = (purse.fish, purse.skill_fish());
        let bill = self.wallet.bill(&self.profile, purse).ok()??;
        // Другое окно не должно подменить карту между списанием рыбок и записью купленной вещи.
        let is_local = scene.map_start.is_none() && !scene.is_shared();
        let file = self.version.as_ref();
        let file = file.filter(|_| is_local && !self.purse_ahead).cloned();
        let writ = Writ {
            own: self.worlds.clone(),
            path: self.file.clone(),
            bill: Some(bill),
            job: Job::Purse(file),
        };
        Some((writ, balance))
    }
}
