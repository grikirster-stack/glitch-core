//! Стол с бумагами: всё, что сервер читает и пишет, пока идёт игра. Диск бывает занят секундами — антивирус, копия, чужая
//! сборка, — а ход мира ждать не может. Поэтому за столом свой поток: игра кладёт на стол поручение и идёт дальше, а ответ
//! забирает, когда тот готов.

use std::{
    sync::mpsc::{channel, Receiver, Sender, TryRecvError},
    thread::{self, JoinHandle},
};

/// Без бумаг серверу нельзя: в них решения модератора и запреты входа. Рухнул стол — падает и он, а служба поднимет его снова.
const BROKEN: &str = "стол с бумагами рухнул";

/// `T` — сами бумаги, `Q` — поручение, `A` — ответ на него.
pub struct Desk<T, Q, A> {
    errands: Sender<Q>,
    answers: Receiver<A>,
    clerk: JoinHandle<T>,
    is_busy: bool,
}

impl<T, Q, A> Desk<T, Q, A>
where
    T: Send + 'static,
    Q: Send + 'static,
    A: Send + 'static,
{
    pub fn new(mut papers: T, work: impl Fn(&mut T, Q) -> A + Send + 'static) -> Self {
        let (errands, inbox) = channel();
        let (outbox, answers) = channel();
        let clerk = thread::spawn(move || {
            for errand in inbox {
                // Рухнула игра — отвечать некому, а бумаги дописать надо.
                let _ = outbox.send(work(&mut papers, errand));
            }
            papers
        });
        Self {
            errands,
            answers,
            clerk,
            is_busy: false,
        }
    }

    /// Поручение отдано, а ответа ещё не забирали.
    pub fn is_busy(&self) -> bool {
        self.is_busy
    }

    pub fn give(&mut self, errand: Q) {
        self.is_busy = true;
        self.errands.send(errand).expect(BROKEN);
    }

    /// Забрать ответ, если он готов.
    pub fn take(&mut self) -> Option<A> {
        match self.answers.try_recv() {
            Ok(answer) => {
                self.is_busy = false;
                Some(answer)
            }
            Err(TryRecvError::Empty) => None,
            Err(TryRecvError::Disconnected) => panic!("{BROKEN}"),
        }
    }

    /// Доделать порученное и забрать бумаги, а с ними и последний ответ.
    pub fn clear(self) -> (T, Option<A>) {
        drop(self.errands);
        let papers = self.clerk.join().expect(BROKEN);
        (papers, self.answers.try_recv().ok())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::{Duration, Instant};

    /// Диск думает полсекунды, а игра за это время успевает всё остальное.
    #[test]
    fn a_slow_disk_does_not_hold_the_game() {
        let work = |papers: &mut Vec<u32>, page| {
            thread::sleep(Duration::from_millis(500));
            papers.push(page);
            papers.len()
        };
        let mut desk = Desk::new(vec![1], work);
        let began = Instant::now();
        desk.give(2);
        assert!(desk.is_busy() && desk.take().is_none());
        assert!(began.elapsed() < Duration::from_millis(400));
        let count = loop {
            if let Some(count) = desk.take() {
                break count;
            }
            thread::sleep(Duration::from_millis(5));
        };
        assert_eq!((count, desk.is_busy()), (2, false));
        desk.give(3);
        assert_eq!(
            desk.clear(),
            (vec![1, 2, 3], Some(3)),
            "перед уходом всё доделано"
        );
    }

    #[test]
    #[should_panic(expected = "рухнул")]
    fn a_broken_desk_is_not_kept_in_secret() {
        let mut desk = Desk::new((), |(), ()| -> i32 {
            panic!("файл не того вида")
        });
        desk.give(());
        while desk.take().is_none() {
            thread::sleep(Duration::from_millis(5));
        }
    }
}
