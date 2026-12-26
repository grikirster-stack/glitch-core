//! Динамики Windows. `waveOut` сам подгоняет частоту и уходит в наушники, когда их воткнули.

use super::Handle;
use mur_episode::audio::{Speaker, BLOCK, RATE};
use std::{
    mem::size_of,
    ptr::{null, null_mut},
    thread,
    time::Duration,
};

#[repr(C)]
struct WaveFormat {
    tag: u16,
    channels: u16,
    rate: u32,
    bytes: u32,
    align: u16,
    bits: u16,
    extra: u16,
}

#[repr(C)]
struct WaveHeader {
    data: *mut i16,
    length: u32,
    recorded: u32,
    user: usize,
    flags: u32,
    loops: u32,
    next: Handle,
    reserved: usize,
}

#[link(name = "winmm")]
extern "system" {
    fn waveOutOpen(
        out: *mut Handle,
        device: u32,
        format: *const WaveFormat,
        callback: Handle,
        instance: usize,
        flags: u32,
    ) -> u32;
    fn waveOutPrepareHeader(out: Handle, header: *mut WaveHeader, size: u32) -> u32;
    fn waveOutUnprepareHeader(out: Handle, header: *mut WaveHeader, size: u32) -> u32;
    fn waveOutWrite(out: Handle, header: *mut WaveHeader, size: u32) -> u32;
    fn waveOutReset(out: Handle) -> u32;
    fn waveOutClose(out: Handle) -> u32;
}

#[link(name = "kernel32")]
extern "system" {
    fn CreateEventW(security: Handle, manual: i32, set: i32, name: *const u16) -> Handle;
    fn WaitForSingleObject(object: Handle, ms: u32) -> u32;
    fn CloseHandle(object: Handle) -> i32;
    fn GetCurrentThread() -> Handle;
    fn SetThreadPriority(thread: Handle, priority: i32) -> i32;
}

const HEADER: u32 = size_of::<WaveHeader>() as u32;
/// Порций в очереди: 35 мс. Меньше — слышны щелчки, больше — звук отстаёт от картинки.
const QUEUE: usize = 3;

/// Играть в своём потоке, пока игра открыта. Динамиков может ещё не быть — ждём их.
pub fn start(mut speaker: Speaker) {
    thread::spawn(move || {
        // Рисунок кадра занимает процессор, а звук не ждёт.
        const TIME_CRITICAL: i32 = 15;
        unsafe { SetThreadPriority(GetCurrentThread(), TIME_CRITICAL) };
        while speaker.obey() {
            // Заголовки и отсчёты живут здесь же и дольше вызова не нужны.
            unsafe { play(&mut speaker) };
            thread::sleep(Duration::from_millis(500));
        }
    });
}

/// Играет, пока динамики на месте и игра открыта.
unsafe fn play(speaker: &mut Speaker) {
    const PCM: u16 = 1;
    const MAPPER: u32 = u32::MAX;
    const CALLBACK_EVENT: u32 = 0x5_0000;
    const IN_QUEUE: u32 = 0x10;
    let format = WaveFormat {
        tag: PCM,
        channels: 2,
        rate: RATE,
        bytes: RATE * 4,
        align: 4,
        bits: 16,
        extra: 0,
    };
    let played = CreateEventW(null_mut(), 0, 0, null());
    let mut out = null_mut();
    if waveOutOpen(&mut out, MAPPER, &format, played, 0, CALLBACK_EVENT) != 0 {
        CloseHandle(played);
        return;
    }
    let mut blocks = [[0_i16; BLOCK]; QUEUE];
    let mut headers = blocks.each_mut().map(|block| WaveHeader {
        data: block.as_mut_ptr(),
        length: (BLOCK * size_of::<i16>()) as u32,
        recorded: 0,
        user: 0,
        flags: 0,
        loops: 0,
        next: null_mut(),
        reserved: 0,
    });
    let headers = headers.as_mut_ptr();
    for i in 0..QUEUE {
        waveOutPrepareHeader(out, headers.add(i), HEADER);
    }
    'playing: loop {
        for i in 0..QUEUE {
            let header = headers.add(i);
            // Флаги меняет система из своего потока.
            if (&raw const (*header).flags).read_volatile() & IN_QUEUE != 0 {
                continue;
            }
            let block = &mut *(*header).data.cast::<[i16; BLOCK]>();
            if !speaker.fill(block) || waveOutWrite(out, header, HEADER) != 0 {
                break 'playing;
            }
        }
        WaitForSingleObject(played, 1000);
    }
    waveOutReset(out);
    for i in 0..QUEUE {
        waveOutUnprepareHeader(out, headers.add(i), HEADER);
    }
    waveOutClose(out);
    CloseHandle(played);
}
