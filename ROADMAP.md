# Fish Tales roadmap

Everything planned or proposed so far that is not built yet, as of 0.5 ("Shipshape").
Tick an item, or add `now`, `later` or `no` after it, to decide what goes into the next version.

Shipped so far: 0.1 First Cast, 0.2 Stocked Pond, 0.3 Crew Manifest, 0.4 Trophy Wall
(plus the Fish Tales tab in the Guild & Communities window) and 0.5 Shipshape (the new
look). See the README for what each contains.

## Before the guild gets it

- [x] **Restrict or remove `/ft test send`.** Done in 0.4.1: test tales travel as their own kind (`X`), so receivers mark them as tests, drop them at reload and never re-share them. Clients on 0.4.0 ignore them.
- [ ] **Make a release zip**, so members install a known version and we can roll back. (The folder is under git since 0.5; nothing is pushed anywhere yet.)
- [ ] **Finish the open in-game tests:**
  - [ ] Crew model when you target another member
  - [x] Crew model of a member of another race (offline): their race and gear on your body
  - [ ] "Shown on a female/male body until they're nearby" line under the weapon slots, for a member of the other sex
  - [ ] Model swaps to the member's real one when they come near, and stays after they leave
  - [ ] Crew model in the dressing room scene: framing per race, left-drag turns, wheel zooms,
        right-drag pans, hover buttons (zoom, turn, reset view), no leftover model when switching races
  - [ ] Deckhand (quests) board ticks up on a quest turn-in
  - [x] Fresh `/ft probe` MODEL section: can the newer model system draw other races? **Yes**, via `SetModelByUnit`'s race argument (see Crew below).
- [ ] **Packaging:** check whether Forever wants a `_Camelot.toc` flavour file.
- [x] **README:** add the Guild tab to the roadmap section.
- [ ] **Look at 0.5 in game with the plain stand-ins**, if a client ever lacks one of the game's window pieces (so far only checked against a mock of the game).

## Daily Catch (feed)

- [ ] **More kinds of tale:** boss and dungeon first kills, Exalted reputations, new mounts, rare fish, deaths.
- [ ] **Champion tales:** a tale when someone takes first place on a weekly board.

## Crew

- [ ] **Alt linking:** group a member's alts under their main.
- [ ] **Cards for offline members:** at login, clients swap a small list of which cards they hold and how new each is, then send only the missing or newer cards. Works without the companion app.
- [x] **Real models for other races** (built: the Crew model is now a ModelScene actor).
  Probe result (build 71037): **works** through `ModelSceneActor:SetModelByUnit("player", ..., customRaceID)`
  (7th argument, added in retail 11.2.5; the in-game shop uses it). Panel D drew a Human wearing the tried-on
  item. Limits: the body keeps *your* sex (no API changes sex) and gets default face and hair.
  Dead ends: `SetCustomRace` is gone from both model types, and a bare race body by display ID
  (`SetDisplayInfo(50)`) comes out untextured. Undressed NPC bodies (Forever displays 139629-139656, one
  per race and sex) load fully textured in the right race and sex, but `TryOn` reports success and shows
  nothing: their skin is pre-baked, so armour can't be drawn on. `Undress` doesn't strip an NPC's own gear.
- [ ] **Portrait booth:** a button that photographs your own character on a plain background with
  `Screenshot()` (available; the client saves jpeg at quality 3 by default) and records where the model sat,
  so the companion app can crop it and share a true portrait (face, hair, transmog) with the guild.
- [ ] **"Transmogged" line** on gear tooltips.

## Trophies

- [ ] **Derbies:** weekly or officer-set competitions.
- [ ] **Titles** for champions, possibly shown in chat.
- [ ] **More boards:** rarest catch, Angler of the Week, levels gained this week, dungeons cleared, gold looted.
- [ ] **Notice Board:** message of the day and guild events.

## Window and look

0.5 left room for more: each page has a tab strip that holds one tab today.

- [ ] **More page tabs:** for example Feed / Notice Board on the Daily Catch, Manifest / Cannery on Crew, Boards / Derbies on Trophies.
- [ ] **Use the spare room on the Crew page** (the right column under the professions): trophy places, recent tales, alts.
- [ ] **Settings in their own window**, once there are enough of them to need it.
- [ ] **Remember the Crew model's zoom**, or start it closer: it opens small.

## 0.6 "Company Store"

- [ ] **Crafting directory ("The Cannery"):** who can craft what, with a whisper button. *Deferred for now.*
- [ ] **Guild goals:** a shared target such as "500 fish this week", with a progress bar and a tale when it's reached.
- [ ] **Officer tools:** granting titles, adjusting numbers, checks for impossible numbers. *Suggested to defer.*
- [ ] **Fishing extras:**
  - [ ] Personal fishing log (what you caught and where)
  - [ ] Rare catches as tales in the feed
  - [ ] Reminder before fishing tournaments

## Moderation

Lets officers remove wrong or malicious data. Verification comes from the game itself: the server
reports who sent every addon message (it can't be faked), and the guild roster gives each sender's
rank, so a removal is only obeyed if the sender's rank qualifies.

Gaps today: live tales, crew cards and trophy counts are always filed under the real sender, but
catch-up answers carry their own name field for each tale (`Comms.lua`), so a tampered addon could
relay tales credited to anyone. Nothing can be deleted, and catch-up would bring a cleared tale back.

- [ ] **Hide members who've left the guild:** tales, cards and counts for characters no longer on the roster are hidden. Kicking someone cleans up their data everywhere.
- [ ] **Record who relayed each caught-up tale**, so an officer can remove everything a bad actor passed along.
- [ ] **Disowning tales:** if your addon sees a tale credited to you that it never told, it tells the guild and everyone drops it.
- [x] **Officer actions**, checked against the sender's rank (0.4.1, `Moderation.lua`):
  - [x] Remove one tale (right-click it)
  - [x] Remove everything from a member (tales, card, counts): `/ft mod wipe Name`
  - [ ] Reset a member's trophy counts on their own (today only as part of a wipe)
  - [x] Block a member (their future messages are ignored): `/ft mod block Name`
  - [ ] Right-click menu on crew members (today: `/ft mod` commands)
- [x] **Remembered deletions:** each client keeps a list of what was removed, so catch-up can't bring it back. Officers' addons share the list when someone logs in, like crew cards.
- [x] **Blocklist in the guild info text** (e.g. `FT block: Name1, Name2`): only allowed ranks can edit it and everyone can read it, so it works with no officer online. Can also hold the officer-rank setting.
- [x] **Moderation log:** every action shows which officer took it (`/ft mod log`, chat only for now).
- [x] **Probe first:** confirmed on Forever (client 1.60.1): `GetGuildInfoText`, `CanEditGuildInfo`, 0-based roster rank indexes,
  `C_GuildInfo.GuildControlGetRankFlags` (flag 8 = remove member: ranks 0-2 have it) and `MenuUtil.CreateContextMenu`.
  Roster names carry the surname ("Lkma Thefirst"), and an online guildmate's addon name matches the roster
  ("Puppy Rock", rank index 6), so officer checks can find senders.
- [ ] **In-game test with a guildmate on 0.4.1:** an officer right-clicks a tale and removes it for everyone; a non-officer's
  removal stays local; `/ft mod block` and `unblock`; a removed tale stays gone after `/ft sync`.

Rule: a removal only counts when it comes straight from an officer, never relayed by another member,
or a bad actor could forge removals and wipe real data.

Who counts as an officer (pick one):

- [ ] Guild Master only
- [x] Ranks up to a cutoff set in the guild info text (`FT officers: N`, default 2: Guild Master and the rank below).
  Decided: Pagle Fishing Co keeps the default; Master Angler (rank 3) is not an officer even though it can remove members in-game.
- [ ] Anyone the game allows to kick members (needs a rank-permissions function confirmed on Forever)

Limits: an officer's account becomes trusted; members can still lie about their own counts (this cleans
up afterwards, it doesn't prevent it); until an officer is online or the info text is updated, members
who haven't heard about a removal still see the data. With the companion app, admin rights come from a
Discord role and deleting on the service removes data for every app user.

## Sync groundwork in the addon (needed before the app)

- [ ] **Per-character documents with revision numbers** (card, counts, later recipes and logs), so the addon channel and the app carry the same data.
- [ ] **"Allow guild storage" setting** that travels with each member's card. App users only upload data for members who turned it on.
- [ ] **Read the app's data-only addon folder** at login, merged through the same checks used for guild messages.

## Companion app and guild service

The addon must keep working fully without the app. The app path is never live: data from the service is as fresh as your last login or `/reload`.

- [ ] **Service:** Cloudflare Worker with a D1 database.
  - Discord sign-in, optionally limited to a role
  - Push ("my changes") and pull ("changes since my last sync") endpoints
  - Export and delete-my-data
  - Rate limits, plus size and schema checks on every upload
- [ ] **Tray app:**
  - Small memory footprint; idle until there is work (file change, game start, a timer every few minutes while the game runs)
  - Discord sign-in, token stored in Windows Credential Manager
  - Per-category consent switches, all off by default
  - Watches the game's saved data and uploads what's new (never writes to that file)
  - Writes the data-only addon folder for the game to read
  - Finds the game install on its own; handles more than one game account
- [ ] **Updater:**
  - Installs the addon from GitHub releases, with room for other hosts later
  - Keeps a backup of the previous version; says when a game restart is needed
  - Updates itself, using the code-signed installer
- [ ] **Later, once the app exists:** guild-wide crafting directory, per-catch fishing logs, long feed history, a guild web page.

### Open questions

| Question | Answer |
| --- | --- |
| App language: Rust (smallest footprint) or C# (easier to maintain)? | |
| Discord sign-in: a specific role, or just server membership? | |
| Can app users upload data for other members who opted in, or only their own? | |
| How long should the service keep tales: 90 days, a year, forever? | |
| Windows only, or does anyone play on Mac? | |
| Will the GitHub repository be public? | |

## Suggested order

1. Before the guild gets it (test command, git, release zip)
2. Moderation basics: hide departed members, record relayers, disowning tales
3. Cards for offline members
4. Sync groundwork in the addon, then the rest of moderation
5. Service, then the app, then the updater
