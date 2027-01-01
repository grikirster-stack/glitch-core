# Mur-Glitch Privacy Policy

<!--заготовка-->
> This is the source of the page — it reads better
> [here](https://grikirster-stack.github.io/glitch-core/en/privacy/). When the site is built,
> `{{ИЗДАТЕЛЬ}}` and `{{ПОЧТА}}` are replaced with the publisher's name and address: they are not in
> the repository ([how the site is built](../../tools/store/README.md), in Russian). This page is a
> translation of [the Russian one](../privacy.md): change them together.

<!--/заготовка-->
Version of 31 December 2026, translated from the Russian version of the same date.

This page explains in plain words what data the game has, where it is kept and who it goes to.
Everything said here has been checked against the game's code: the code is open, so you can check
it too — see the table at the end.

## In short

- The game has **no accounts, no ads, no purchases for real money and no analytics.** It never asks
  for a real name, email, phone number or age — only for a nickname you make up yourself.
- **Single-player sends nothing.** It only asks the internet whether a new version is out — and
  that's all.
- **In online play** your nickname, your kitty's look and what you write in the chat are seen by the
  other players and by whoever runs the server.
- **The chat is checked.** Rude words, phone numbers and links are replaced before anyone else sees
  them. On servers with a moderator the conversation is read by a program that uses a language
  model.
- **Notifications — only if they were turned on.** On a phone the game schedules them itself when it
  is closed: it has no notification server and no device ID.

## What is stored on your device

| What | Why |
| --- | --- |
| Profile: nickname, kitty's look, chest design, settings, fish, skills, blueprints | So the game remembers you between launches |
| Profile number — a random number the game made up | The server uses it to recognise your hero when you come back. Other players never see it |
| World saves | To carry on playing |
| The list of players you asked to "mute" | These are tags issued by the server, and nicknames. A tag doesn't tell you who the player is |
| Addresses of games you have joined | The "Recent addresses" list |
| The list of our worlds with their addresses | So the "Our Worlds" cards show up right away, before the network answers |
| Playtest recording — only if it was turned on in the settings: the game version and the world (land, day, number), goals, idle time, deaths, and in the diary what the child did (dug, built, crafted, who they talked to, which windows they opened), where they went, and a map of the path. No chat text and no nickname | An adult reads where the child got stuck and what they enjoy. The file stays on the device; on a phone the “Copy the latest recording” button puts the text on the clipboard, and in "Mur-Glitch on Rust" the “Send the latest recording” button opens "Share". The adult sends it on themselves |
| Session diary on a dedicated server: nickname, a player tag (a hash of the uid; the uid itself is not stored), world, join and leave time, what the player did and where, who they talked to, deaths. No chat text. The server flag `--diary=off` turns it off | The server owner sees what the children do in the world and gets game metrics (`tools/server/diary_report.py`). The file stays on the server and rotates to `.old` after 2 MB; it is not sent anywhere |
| Phone calls — only if they were turned on: whether they are on, which things the game has already called about and which notifications are scheduled | The game calls you about something you started (the worm got hungry, a flower opened) — once a day, after school and before evening. The game schedules the notification itself on the phone, without a server; to turn it off — "Settings" or the phone's settings |

All of this is erased together with the game or its data. It goes nowhere except in the cases
below.

"Found a bug?" in "Mur-Glitch on Rust" doesn't keep the report and doesn't send it anywhere. When you press it, the game
puts on the clipboard its version, the phone model, the screen and the language, the frame rate, the land and the day of the
world, where the hero is and how it feels, the game's latest messages and a note about its crash. There is no nickname, world
name or address in it, and when you play with friends there are no messages either. Who to send the report to is up to you.

"Read aloud" in "Mur-Glitch on Rust" — only if it was turned on. The game passes the words of the story on the screen to the
voice that is already on the device: the phone's text-to-speech, or the voice of Windows or Linux. It doesn't read your
friends' chat, doesn't record the voice and doesn't send these words to the internet itself. Which voice speaks is chosen in
the device's settings.

## What goes to the internet

### Checking for a new version

At startup the game makes one request to GitHub — the site where its code lives: "which version is
the latest?" — and one more when you press "Update". "Mur-Glitch on Rust" also asks again by itself
while the main menu is open: once an hour, or sooner if there was no connection or a world turned you
away because of a different version. GitHub sees the device's network address, as any website does.
There is nothing else in the request. The game from a store and "Mur-Glitch on Rust" get the
addresses of our worlds in the same answer. The new version itself is downloaded from GitHub by your
browser; "Mur-Glitch on Rust" downloads it itself, and only when you press "Update".

A home server, if an adult runs one, asks the same thing once an hour and installs the new version by
itself. The `--update=off` flag turns this off. The world behind the "Door for friends" updates the same
way: the game itself keeps it running on this computer, and only your home network can enter it. The door
opens together with the computer only if you answered "yes" on its page.

### World list and game search

- The "Our Worlds" screen asks each of our worlds whether it is running and how many players are in
  it. The request carries only the game version: no nickname and no profile number.
- "Find game" looks for games on your home network: this request never leaves your Wi-Fi.
- When you create a game, it asks your home router to open a port for it and tell its external
  address — so friends can connect over the internet. The game shows that address only to you.

### Online play

When you join someone else's game or one of our worlds, whoever runs it receives:

- your nickname, kitty's look and chest design — all players see them;
- your profile number — only the server sees it;
- the game version;
- everything your hero does in the world;
- what you say in the chat, and the reports you send.

Your device's network address is visible to whoever runs the game. Our worlds are reached through
the Playit tunnel service: the address is visible to it, and the game server itself doesn't get it.

In a home game all of this goes only to the device of the person who created the game.

### What the server of our worlds keeps

| What | How long |
| --- | --- |
| World save: heroes (nickname, look, backpack, place in the world) by profile number | As long as the world exists |
| What you shared with the world: blueprints and clockwork kitty cards with your nickname | As long as the world exists |
| Server log: chat lines after the filter together with the nickname, joins and leaves | Until newer records push them out: the period is set by the log settings on the server |
| Reports: who reported whom (tags instead of nicknames), the reason, the line after the filter | 30 days |
| Moderator records: lines after the filter and its decisions, tags instead of nicknames | 30 days |
| The list of players who can't join: tag, term and the reason noted down by whoever runs the server | While the ban lasts |

The server erases records older than their term by itself once a day.

The original text of a message — before the filter — is not kept anywhere on the server.

### Moderator with a language model

On servers where the chat moderator is on, lines are read by a program that uses a language model
from the company MiniMax. The model receives **only the text of lines after the filter** — without
nicknames, profile numbers or addresses: players are labelled «И1», «И2» (Cyrillic for "P1", "P2").
By then phone numbers, links and rude words have already been replaced. The model answers whether
the conversation has bullying, prying into personal things or attempts to lure someone out of the
game; the server turns a hurtful line into purring. A rude line that has a point can be retold more
gently by the model — only with the line's own words: the server checks that the retelling has no
words of its own.

The moderator itself writes nothing to players and kicks no one out. Only the person who runs the
server can close our worlds to a player: they read the reports and the moderator's decisions — with
tags instead of nicknames.

## Children

The game is made for children and asks them for nothing personal. In the chat the filter replaces
phone numbers, addresses, links and names of messengers, as well as questions like "how old are
you" and "where do you live". An adult can turn the chat off completely or leave only ready-made
phrases: "Settings → Online chat". The rules for players are on [a separate page](rules.md).

## Who we don't pass data to

We don't sell data to anyone or pass it on for advertising. Of other companies, only GitHub
(version check), Playit (access to our worlds) and MiniMax (the text of lines for the moderator)
receive data.

## How to remove your data

- **From the device** — uninstall the game or clear its data in the phone's settings.
- **From the server of our worlds** — write to us (the address is below): name the world and the
  nickname. We will remove the hero and what it shared with the world.

## Who is responsible and where to write

The publisher of the game and the person who runs our worlds is **{{ИЗДАТЕЛЬ}}**. The game's source
code is open: [grikirster-stack/glitch-core](https://github.com/grikirster-stack/glitch-core).

Questions, complaints and requests to remove data — here: **{{ПОЧТА}}**.

If the policy changes, the new version will appear on this page with a new date.

## Checked against the code

This table is checked by the game's automated test: if a file or function named here is no longer
in the code, the check fails — the policy can't silently drift apart from the game. The Russian
page has the same table, and the test compares them.

| Statement | Where it is in the code |
| --- | --- |
| One version request, nothing else | `scripts/ui/main_menu.gd` (`_start_update_check`), `scripts/core/update_check.gd`; in the Rust game — `engine/client/src/update.rs` (`Updates`), in its server — `engine/server/src/renew/scout.rs` (`Scout`) |
| The "Our Worlds" request names only the game version | `scripts/net/server_probe.gd` (nickname «проба», profile number zero) |
| Game search stays on the home network; the router opens the port | `scripts/net/lan_discovery.gd`, `scripts/net/port_opener.gd` |
| The profile number is not handed out to other players | `scripts/autoload/net.gd` (`roster_for`) |
| A tag instead of the profile number and nickname | `scripts/net/player_tag.gd` |
| What the server receives when you join | `scripts/autoload/net.gd` (handshake, `check_hello`) |
| A line in the log — after the filter | `scripts/net/net_chat.gd` (`_deliver`) |
| A report: tags, reason, line | `scripts/net/chat_watch.gd` (`add_report`) |
| A ban — by tag, without a nickname; a person decides | `scripts/net/ban_list.gd` (`parse`), `tools/server/constellation.py` (`ban`, `summary_lines`) |
| The model gets the text after the filter, players are «И1», «И2» | `tools/server/moderator.py` (`label_lines`, `build_messages`, `line_messages`, `retell_messages`) |
| A retelling has only the line's own words | `tools/server/moderator.py` (`retell`), `scripts/core/cat_retell.gd` (`fix`) |
| Moderator records and reports — 30 days | `tools/server/moderator.py` (`prune_journal`); the world also erases reports and its own decision log — `scripts/net/chat_watch.gd` (`prune_old`) |
| Playtest recording — a file on the device | `scripts/core/playtest_log.gd`, diary — `scripts/core/play_diary.gd`; in the Rust game — `engine/client/src/record.rs` (`keep_diary`, `show_records`), the words — `engine/src/world/playtest.rs` |
| The "Found a bug?" report — text on the clipboard, without a nickname and addresses | `engine/client/src/problem.rs` (`report`), `engine/client/src/lib.rs` (`ask_report`), the world and the hero — `engine/client/src/scene/bag/pause.rs` (`problem_lines`) |
| Session diary — a file on the server, no chat and no uid, `--diary=off` turns it off | `scripts/net/server_diary.gd`; on the Rust server — `engine/server/src/diary.rs`, the fields — `engine/src/world/playtest/session.rs` |
| The game schedules notifications itself on the device, and only when calls are on | `scripts/core/phone_calls.gd` (`leaving`), `scripts/core/phone_switch.gd` (`set_on`); in the Rust game — `engine/client/src/calls.rs` (`plan_call`, `switch_calls`) |
| Only the game's words are read aloud, not the chat, and the device's own voice says them | `engine/client/src/scene/aloud.rs` (`words_around`, `read_leaf`), `engine/client/src/narrator.rs` (`Order`), on a phone — `engine/client/android/Episode.java` (`narrate`) |
