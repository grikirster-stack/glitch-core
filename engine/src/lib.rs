//! Правила «Мур-Глитч», общие для клиента и сервера.
//!
//! Модули разложены по темам. Новый кладите в свою: общий список по алфавиту
//! сталкивал ветки соседей при каждом слиянии.

#![no_std]
#![forbid(unsafe_code)]

extern crate alloc;

// Числа, случайность, порядок и слова, как в Godot.
mod base64;
mod hash;
pub mod math;
mod rng;
pub mod sort;
mod words;

// Каталог и генерация мира.
pub mod brew;
pub mod catalog;
pub mod lore;
pub mod terrain;
pub mod worldgen;

// Что в мире движется само: вода, свет, лучи, заводной котик, дороги и ночь.
pub mod beams;
pub mod cells;
pub mod clockwork;
pub mod light;
pub mod night;
pub mod path;

// Герой и его вещи.
pub mod atelier;
pub mod body;
pub mod craft;
pub mod dna;
pub mod drops;
pub mod echo;
pub mod hero;
pub mod inventory;
pub mod paws;
pub mod room;
pub mod scheme;
pub mod skills;

// Мир, в котором играют: всё это вместе. И он же байтами.
pub mod campaign;
pub mod chat;
pub mod state;
pub mod world;

// Мир дня и его задания, ярмарка соседей, зов закрытой игры.
pub mod calls;
pub mod daily;
pub mod fair;

// Картинка.
pub mod aerial;
pub mod afar;
pub mod art;
pub mod ball;
pub mod beast;
pub mod bird;
pub mod cabin;
pub mod canvas;
pub mod cat;
pub mod cradle;
pub mod critters;
pub mod decor;
pub mod dig;
pub mod discovery;
pub mod editor;
pub mod elytra;
pub mod firework;
pub mod flask;
pub mod flora;
pub mod fog;
pub mod giant;
pub mod glitch;
pub mod globe;
pub mod glow;
pub mod goats;
pub mod graves;
pub mod houses;
pub mod interior;
pub mod keeper;
pub mod kitten;
pub mod knock;
pub mod letters;
pub mod machines;
pub mod minimap;
pub mod mushroom;
pub mod nap;
pub mod ninja;
pub mod notes;
pub mod pixels;
pub mod png;
pub mod props;
pub mod rainbow;
pub mod reactions;
pub mod rocket;
pub mod seven;
pub mod shades;
pub mod shadow;
pub mod shout;
pub mod skis;
pub mod sky;
pub mod snow_post;
pub mod space;
pub mod sparks;
pub mod splash;
pub mod strange;
pub mod street;
pub mod telescope;
pub mod theater;
mod tilt;
pub mod view;
pub mod volcanic;
pub mod weather;
pub mod worker;
pub mod worm;
pub mod yard;
pub mod yard_sign;

// Звук.
pub mod sound;

// Миры и профиль из версии на Godot.
pub mod deflate;
pub mod godot;
pub mod keymap;
pub mod legacy_save;
pub mod passport;
pub mod profile;

// Первый эпизод и пульт световой почты.
pub mod episode;
pub mod flight_beam;
