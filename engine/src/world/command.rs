//! Дела, которые котик делает не кнопками, а в окнах: рюкзак, рецепты, склад, заказы, подарки. По сети
//! они идут вместе с кнопками (ADR-041), поэтому и в одиночной игре окно меняет мир только через них.
//!
//! Постройку называют по клетке: пока команда шла, номер мог достаться другой.

use super::{
    Answer, ConsoleOp, GameWorld, NeuronOp, NoCard, Notice, Port, RequestOp, ScreenOp, Signs, Slot,
    Stop, Unready,
};
use crate::{
    afar::Name,
    catalog::Item,
    chat::Words,
    craft::Line,
    scheme::{Draft, Page, Scheme, PAGES},
    skills::{Perk, Skill},
    state::State,
    theater::OwnTale,
    world::work::Deal,
    worldgen::Cell,
};
use alloc::{string::String, vec::Vec};

#[derive(Clone, Debug, PartialEq, State)]
pub enum Command {
    /// Взять в лапу вещь из ячейки быстрого ряда.
    Select(usize),
    /// Взять в лапу такую вещь, где бы в рюкзаке она ни лежала.
    Grab(Item),
    /// Открыть рюкзак, а с клеткой — и сундук в ней.
    OpenBag(Option<Cell>),
    CloseBag,
    /// Нажать на ячейку, `second` — правой кнопкой.
    Click {
        slot: Slot,
        second: bool,
    },
    /// Отправить стопку в другую половину окна.
    Quick(Slot),
    EmptyChest,
    FillChest,
    SwitchLock,
    /// Повесить на свой сундук замок с такими значками, а без них — снять.
    HangSigns(Option<Signs>),
    /// Попробовать значки на чужом.
    TrySigns(Signs),
    /// Делить ли хозяйство с котиком этого номера.
    ShareFarm {
        with: i64,
        shares: bool,
    },
    MarkBase,
    SortBag,
    /// Бросить столько штук из лапы или прямо из ячейки.
    ThrowHand(u32),
    ThrowFrom(Slot, u32),
    Craft(Line),
    /// Склад и котолёт: куда летим, сложить груз (`sent` — отправить из своего сундука), докупить,
    /// построить.
    SetCourse(Port),
    StoreCargo {
        sent: bool,
    },
    BuyCargo(Item),
    BuildRocket,
    /// Строка ящика заказа: какую вещь держать, больше её или меньше.
    ChooseOrder {
        chest: Cell,
        row: usize,
        item: Item,
    },
    StepOrder {
        chest: Cell,
        row: usize,
        more: bool,
    },
    /// Что возит тележка или мастерит верстак в этой клетке.
    ChooseSample {
        place: Cell,
        item: Item,
    },
    /// Погладить того, кто работает в этой клетке.
    Greet(Cell),
    Learn(Skill),
    TakeGift(Perk),
    /// Нажать строку-кнопку доски хозяйства.
    Trade(Deal),
    /// Карточка «Сейчас» позвала на ярмарку, а с `read` приглашение открыли.
    HearFair {
        read: bool,
    },
    /// Загадать желание на упавшую звезду.
    Wish,
    /// Позвать друзей на перекличку или отозваться на неё.
    RollCall,
    /// Сказать друзьям.
    Say(Words),
    /// Кнопка полёта в мастерской.
    Fly(bool),
    /// Урок, сброс или ручная настройка в окне нейрона.
    Neuron {
        cell: Cell,
        op: NeuronOp,
    },
    /// Выбор места, надпись или рисунок на световом экране.
    Screen {
        cell: Cell,
        op: ScreenOp,
    },
    /// Груз или его предел в ящике червя.
    Request {
        cell: Cell,
        op: RequestOp,
    },
    /// Кнопка прибора на станции главы. `version` и `stage` — каким котик его видел: пока команда шла,
    /// прибор мог тронуть друг.
    Operate {
        stop: Stop,
        button: usize,
        version: u32,
        stage: usize,
    },
    /// Лента и котик в окне пульта.
    Console {
        cell: Cell,
        op: ConsoleOp,
    },
    /// Поставить призрак схемы или убрать свой.
    StartGhost(Draft),
    DropGhost,
    /// Заказать у кузнеца детали, которых схеме не хватает: призрака нет — он встанет.
    OrderKit(Draft),
    /// Положить схему в тетрадь этого мира.
    ShareScheme(Scheme),
    /// Первое подтверждённое семечко на поляне у телескопа; цвет — голос выбранного автора.
    PlantMeetingSeed(u8),
    /// Дать имя звезде, которая стучит.
    NameStar(Name),
    /// Спеть котёнку звезды имя: своё он узнает.
    SingToPal(Name),
    /// На часах игрока наступил этот год.
    NewYear(i64),
    /// Показать ещё раз сказку этого хоровода: о ней просят у доски улик.
    ReplayTale(u16),
    /// Показать сказку, которую сочинил этот котик.
    TellTale(OwnTale),
}

impl Command {
    /// Постройка, которую эта команда настраивает.
    fn sets_up(&self) -> Option<Cell> {
        match *self {
            Self::ChooseOrder { chest: cell, .. }
            | Self::StepOrder { chest: cell, .. }
            | Self::ChooseSample { place: cell, .. }
            | Self::Neuron { cell, .. }
            | Self::Screen { cell, .. }
            | Self::Request { cell, .. }
            | Self::Console { cell, .. } => Some(cell),
            _ => None,
        }
    }
}

/// Чем дело кончилось. Слова подбирает клиент.
#[derive(Clone, Debug, PartialEq)]
pub enum Outcome {
    /// Сказать нечего.
    Done,
    Notice(Option<Notice>),
    /// Ответ склада. `None` — вышло без слов.
    Store(Option<Answer>),
    /// Ответ постройки. Молчит, если её уже нет или кнопка ничего не сообщает.
    Words(String),
    Learnt(Result<(), Unready>),
    /// Какой подарок уступил место новому.
    Gift(Result<Option<Perk>, NoCard>),
    Trade(Option<Result<String, String>>),
    /// Общее ли теперь хозяйство. `Err` — почему прежнее.
    Shared(Result<String, String>),
    /// Загадал ли, взлетел ли, принял ли экран команду, сработал ли прибор на станции.
    Is(bool),
    /// Что услышали друзья. `None` — ничего: говорящему уже сказали почему.
    Heard(Option<String>),
    /// Строки в ленту.
    Told(Vec<String>),
}

impl GameWorld {
    /// Сделать дело сразу, не дожидаясь шага.
    pub fn fulfil(&mut self, command: Command) -> Outcome {
        // Во дворе соседа по ярмарке всё его: ни ленты, ни заказов котик там не правит.
        let is_foreign = |cell| self.yard_at(cell).is_some() && self.building_at(cell).is_some();
        if command.sets_up().is_some_and(is_foreign) {
            return Outcome::Words("Постройка далеко.".into());
        }
        let box_at = command.sets_up().and_then(|cell| self.building_at(cell));
        if let Some(owner) = box_at.and_then(|i| self.box_master(i)) {
            return Outcome::Words(self.settings_words(owner));
        }
        match command {
            Command::Select(slot) => {
                if slot < self.bag.hotbar() {
                    self.bag.selected = slot;
                }
                Outcome::Done
            }
            Command::Grab(item) => {
                self.bag.grab(item);
                Outcome::Done
            }
            Command::OpenBag(chest) => {
                self.open_bag(chest);
                Outcome::Done
            }
            Command::CloseBag => {
                self.close_bag();
                Outcome::Done
            }
            Command::Click { slot, second } => Outcome::Notice(self.click(slot, second)),
            Command::Quick(slot) => Outcome::Notice(self.quick(slot)),
            // Из сундука соседа отдают только своё, и говорит об этом сосед.
            Command::EmptyChest if self.opens_keeper_chest() => {
                Outcome::Words(self.take_own().unwrap_or_default())
            }
            Command::EmptyChest => Outcome::Notice(self.empty_chest()),
            Command::FillChest => Outcome::Notice(self.fill_chest()),
            Command::SwitchLock => Outcome::Notice(self.switch_lock()),
            Command::HangSigns(signs) => Outcome::Notice(self.hang_signs(signs)),
            Command::TrySigns(signs) => Outcome::Notice(self.try_signs(signs)),
            Command::ShareFarm { with, shares } => Outcome::Shared(self.share_farm(with, shares)),
            Command::MarkBase => Outcome::Notice(self.mark_base()),
            Command::SortBag => Outcome::Notice(Some(self.sort_bag())),
            Command::ThrowHand(count) => Outcome::Notice(self.throw_hand(count)),
            Command::ThrowFrom(slot, count) => Outcome::Notice(self.throw_from(slot, count)),
            Command::Craft(line) => Outcome::Notice(self.craft(line)),
            Command::SetCourse(to) => Outcome::Store(Some(self.set_course(to))),
            Command::StoreCargo { sent } => Outcome::Store(self.store_cargo(sent)),
            Command::BuyCargo(item) => Outcome::Store(self.buy_cargo(item)),
            Command::BuildRocket => Outcome::Store(self.build_rocket()),
            Command::ChooseOrder { chest, row, item } => {
                let order = self.order_box(chest, row);
                let said = order.map(|i| self.choose_order(i, row, item));
                Outcome::Words(said.unwrap_or_default())
            }
            Command::StepOrder { chest, row, more } => {
                let order = self.order_box(chest, row);
                let said = order.map(|i| self.step_order(i, row, more));
                Outcome::Words(said.unwrap_or_default())
            }
            Command::ChooseSample { place, item } => {
                let place = self.workplace_at(place);
                let said = place.map(|i| self.choose_sample(i, item));
                Outcome::Words(said.unwrap_or_default())
            }
            Command::Greet(place) => {
                if let Some(i) = self.workplace_at(place) {
                    self.greet(i);
                }
                Outcome::Done
            }
            Command::Learn(skill) => Outcome::Learnt(self.learn(skill)),
            Command::TakeGift(perk) => Outcome::Gift(self.take_gift(perk)),
            Command::Trade(deal) => Outcome::Trade(self.make_deal(deal)),
            Command::HearFair { read } => {
                self.note_fair_call(read);
                Outcome::Done
            }
            Command::Wish => Outcome::Is(self.wish()),
            Command::PlantMeetingSeed(mask) => Outcome::Is(self.plant_meeting_seed(mask)),
            Command::NameStar(name) => Outcome::Is(self.name_star(name)),
            Command::SingToPal(name) => Outcome::Is(self.sing_to_pal(name)),
            Command::NewYear(year) => Outcome::Is(self.call_new_year(year)),
            Command::ReplayTale(round) => Outcome::Is(self.replay_tale(round.into())),
            Command::TellTale(tale) => Outcome::Is(self.tell_own(tale)),
            Command::RollCall => {
                self.answer_roll_call();
                Outcome::Done
            }
            Command::Say(words) => Outcome::Heard(self.speak(&words)),
            Command::Fly(on) => Outcome::Is(self.set_flying(on)),
            Command::Neuron { cell, op } => {
                Outcome::Words(self.adjust_neuron(cell, op).unwrap_or_default())
            }
            Command::Screen { cell, op } => Outcome::Is(self.edit_screen(cell, op)),
            Command::Request { cell, op } => {
                Outcome::Words(self.edit_request(cell, op).unwrap_or_default())
            }
            Command::Operate {
                stop,
                button,
                version,
                stage,
            } => Outcome::Is(self.press_dial(stop, button, version, stage)),
            Command::Console { cell, op } => {
                Outcome::Words(self.adjust_console(cell, op).unwrap_or_default())
            }
            Command::StartGhost(draft) => {
                let said = self.draft(draft).map(|scheme| self.start_ghost(&scheme));
                Outcome::Told(said.unwrap_or_default())
            }
            Command::OrderKit(draft) => {
                let said = self.draft(draft).map(|scheme| self.order_kit(&scheme));
                Outcome::Told(said.unwrap_or_default())
            }
            Command::DropGhost => Outcome::Told(self.drop_ghost()),
            Command::ShareScheme(scheme) => {
                self.share_scheme(scheme);
                Outcome::Done
            }
        }
    }

    /// Какую схему строить. Название над призраком прочтут и друзья.
    fn draft(&self, draft: Draft) -> Option<Scheme> {
        match draft {
            Draft::Page(page) => PAGES.get(page).map(Page::scheme),
            Draft::Own(scheme) => {
                let scheme = scheme.within();
                scheme.map(|scheme| scheme.tamed(self.has_free_text()))
            }
        }
    }

    // Пока команда шла, постройку могли сменить. А по сети бывает и команда, какой окно не пошлёт.

    /// Ящик заказа в клетке, если такая строка в нём есть.
    fn order_box(&self, at: Cell, row: usize) -> Option<usize> {
        let orders = |i: usize| self.buildings[i].orders();
        let i = self.building_at(at)?;
        (row < orders(i)?.rows.len()).then_some(i)
    }

    fn workplace_at(&self, at: Cell) -> Option<usize> {
        self.building_at(at)
            .filter(|&i| self.workplace(i).is_some())
    }
}
