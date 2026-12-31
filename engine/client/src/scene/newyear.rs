//! Новый год: календарь у каждого игрока свой, поэтому двору о нём говорит экран, а дальше двор празднует сам.
use super::Scene;
use mur_glitch_core::{daily::Date, world::Command};

impl Scene {
    /// Сегодня праздник. Говорим об этом один раз и когда ленту видно; в новом краю — снова: двор там свой.
    pub(crate) fn tell_date(&mut self, date: Date) {
        let Some(year) = date.new_year() else {
            return;
        };
        let place = Some((year, self.world.land.seed));
        if self.new_year == place || self.has_window() || self.is_still() {
            return;
        }
        self.new_year = place;
        if self.world.awaits_year(year) {
            // Поздравили — ещё не сыграли: край, где только погуляли, в список миров не просится.
            let touched = self.touched;
            self.ask(Command::NewYear(year));
            self.touched = touched;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{scene::Trip, Action, Device};
    use mur_glitch_core::catalog::balance::DUSK_START;

    fn date(number: i64) -> Date {
        Date::of_world(number).unwrap()
    }

    #[test]
    fn the_yard_hears_about_the_year_from_the_players_calendar() {
        let mut trip = Trip::new("new-year", Device::Keys);
        trip.app.toggle_atlas();
        trip.press(Action::Enter);
        trip.scene().tell_date(date(2027_02_01));
        assert!(trip.scene().world.awaits_year(2027), "обычный день");
        // Под открытым рюкзаком ленты не видно.
        trip.press(Action::Bag);
        trip.scene().tell_date(date(2027_01_01));
        assert!(trip.scene().world.awaits_year(2027));
        trip.press(Action::Bag);
        trip.scene().tell_date(date(2027_01_01));
        assert!(!trip.scene().world.awaits_year(2027) && !trip.scene().touched);
        trip.live(0.1);
        assert!(trip.said("С Новым годом!"));

        trip.scene().world.clock.time = DUSK_START;
        trip.live(2.);
        assert!(trip.said("Бьёт двенадцать!"));
        trip.live(16.);
        assert!(trip.scene().touched, "а праздник в мире остаётся");
        assert!(trip.scene().shine.list.len() > 100, "год горит в небе");
    }
}
