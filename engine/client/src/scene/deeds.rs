//! Дела из окон. Мир меняет только [`Command`]: в одиночной игре сразу, а по сети — вместе с ходом
//! (ADR-041). Поэтому окно просит о деле, а ответ слушает отдельно.
use super::Scene;
use mur_glitch_core::world::{Command, Outcome};

impl Scene {
    /// Попросить мир о деле. С друзьями ответ придёт позже, вместе с ходом.
    pub(super) fn ask(&mut self, command: Command) {
        if let Some(party) = &mut self.party {
            return party.ask(command);
        }
        let (bag, hand) = (self.world.bag.clone(), self.world.hand);
        let best = self.running_best();
        let outcome = self.world.fulfil(command.clone());
        // Взять в лапу другую вещь — ещё не изменить мир.
        if !matches!(command, Command::Select(_)) {
            self.touched |= self.world.hand != hand || self.world.bag != bag;
        }
        self.heed(command, outcome);
        self.hear_answer();
        self.discover(bag.seen);
        // Последнее дело главы делают и в окне станции, между шагами мира.
        self.meet_win(best);
    }

    /// Мир ответил: сказать об этом в том окне, которое просило.
    pub(super) fn heed(&mut self, command: Command, outcome: Outcome) {
        match (command, outcome) {
            (Command::Greet(_), _) => self.cues.append(&mut self.world.ear.cues),
            (Command::Craft(line), Outcome::Notice(notice)) => self.tell_craft(line, notice),
            (_, Outcome::Notice(notice)) => self.tell_bag(notice),
            (Command::SetCourse(_), Outcome::Store(Some(answer))) if self.lookout.is_some() => {
                self.tell_telescope(answer);
            }
            (command, Outcome::Store(answer)) => self.tell_store(command, answer),
            (Command::ChooseSample { .. }, Outcome::Words(said)) => self.tell_sample(said),
            (Command::Neuron { cell, .. }, Outcome::Words(said)) => self.tell_neuron(cell, said),
            (Command::Console { cell, op }, Outcome::Words(said)) => {
                self.tell_clockwork(cell, op, said);
            }
            (Command::Screen { .. }, Outcome::Is(true)) => self.touched = true,
            (Command::Request { .. }, Outcome::Words(said)) => self.tell_row(said, "Червь носит"),
            // «Забрать своё» из сундука соседа мира.
            (Command::EmptyChest, Outcome::Words(said)) => self.tell_row(said, "Твоё"),
            (_, Outcome::Words(said)) => self.tell_row(said, "Заказ"),
            (Command::Learn(skill), Outcome::Learnt(answer)) => self.tell_skill(skill, answer),
            (Command::TakeGift(perk), Outcome::Gift(Ok(gone))) => self.tell_gift(perk, gone),
            (Command::Trade(deal), Outcome::Trade(answer)) => self.tell_trade(deal, answer),
            (_, Outcome::Shared(answer)) => self.tell_farm(answer),
            (Command::Operate { stop, .. }, Outcome::Is(done)) => self.tell_station(stop, done),
            (Command::Wish, Outcome::Is(true)) => self.tell_wish(),
            (Command::NameStar(name), Outcome::Is(is_named)) => self.star_named(name, is_named),
            (Command::SingToPal(_), Outcome::Is(is_his)) => self.pal_answered(is_his),
            (Command::PlantMeetingSeed(_), Outcome::Is(planted)) => {
                self.touched |= planted;
                self.meeting_seed_result();
            }
            (command, Outcome::Told(lines)) => self.tell_schemes(&command, lines),
            (Command::Fly(_), Outcome::Is(true)) => self.flight_changed(),
            _ => {}
        }
    }
}
