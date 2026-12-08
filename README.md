# Guild Tales

A guild addon for **Pagle Fishing Co** on World of Warcraft: Forever.

Guild Tales keeps a shared feed of what guildmates are up to, called **Guild News**
unless the guild names it something else (Pagle Fishing Co calls it the Daily Catch;
see "The guild's own names" below).
Each member's addon notices their own moments and tells the rest of the guild over
the guild's hidden addon channel. There is no server or website.

## What it tracks

| Tale | When it's told |
| --- | --- |
| Loot | You loot, receive or craft a rare or better item |
| Level-ups | Every level |
| Professions | A profession (Fishing included) reaches 75, 150, 225 or 300 |
| Legacy | You complete a Legacy challenge that pays Legacy points |

A member's own addon tells these. From 0.6, Guild Tales also watches the guild roster,
so a few tales are told about everyone, with or without the addon: level-ups, members
joining or leaving, promotions, and someone coming back after 30 days or more. Each
client works those out for itself from the game's roster; they are never sent on.
Level-ups go in the feed with the rest. The others are news about the guild, and the
Daily Catch lists them on its Guild tab, beside Feed.

## What's in 0.5 ("Shipshape")

A new look, put together from the game's own window pieces (the portrait frame, panel
tabs, search box, sliders and red buttons) so Guild Tales sits alongside the character
and collections windows. What guildmates share with each other is unchanged: 0.5 and
0.4.1 work together.

- **A bigger window** (900 by 620 at 100%). Tabs under it switch between Daily Catch,
  Crew and Trophies; the cog in the top right opens Settings. Each page has its own
  tab strip, with room for more pages later.
- **Daily Catch.** A strip of four numbers (tales today, crew online, nice catches
  this week, the week's top angler), a search box, day headings, and buttons that
  filter by kind and by loot quality.
- **Crew.** A searchable member list with a dot for who is online, gear slots edged
  in each item's quality colour, and cards for the member's details and professions
  with a bar per skill.
- **Trophies.** The boards are listed with an icon and your place on each. The picked
  board shows your place, your count and how many of the crew are on it.
- **Settings.** Sliders for the window and toast sizes, checkboxes for toasts, chat
  alerts and the minimap button.
- Toasts, the Guild Tales tab on the Guild & Communities window and `/gt icons` use
  the same look.

Upgrading sets the window back to 100% and the middle of the screen once, because the
new window is larger. Settings or `/gt scale 130` changes the size after that.

On a client that lacks one of the game's pieces, a plain stand-in is used instead.

## What's in 0.4 ("Trophy Wall")

**Trophies tab.** Ten boards, each with a "This week" and an "All time" ranking:

| Board | Counts |
| --- | --- |
| Master Angler | Fish caught |
| Storyteller | Tales told |
| Crowd Favourite | Cheers received |
| Good Sport | Cheers given |
| Treasure Hunter | Rare or better items landed |
| Living Legend | Legacy points earned |
| Deckhand | Quests completed |
| Sleeps with the Fishes | Deaths |
| Old Salt | Level (all time only) |
| Jack of All Trades | Total profession skill (all time only) |

Each character counts its own deeds from the moment it first runs 0.4; nothing is
back-filled. The week turns over on Tuesday 15:00 UTC. Numbers are self-reported, so
the boards are for fun, not proof.

**Settings tab.** Window size and toast size (80% to 200%), toasts, chat alerts, the
minimap button and the loot filter. `/gt scale 130` sets the window size directly.

## What's in 0.3 ("Crew Manifest")

The window has a second tab, **Crew**. Pick a member on the left to see:

- what they are wearing, as a paper doll of item icons (hover one for its tooltip),
- a 3D model of their race dressed in that gear, in the dressing room's scene: left-drag
  turns it, the mouse wheel zooms, right-drag pans, and hovering shows zoom, turn and
  reset-view buttons,
- their level, race, class and professions.

Each member's addon shares a card about its own character at login and whenever
gear, level or professions change. You hold cards for members you have been online
with since they installed 0.3; cards are kept between sessions. Your own alts show up
as you log into them.

The model shows the member's race and gear on your own body, switched to their race.
The game can't change the body's sex, face or hair, so a member of the other sex gets a
note saying so. When the member is near you (your target, focus, mouseover or in your
group), the model swaps to their real one within a second: face, hair, sex and all.
It stays real after they move off, until their card changes.

## What's in 0.2 ("Stocked Pond")

- **Catch-up.** When you log in, the addon asks a guildmate who is online for the
  tales you missed, up to a week back and 60 tales. Tales someone told while playing
  alone reach the rest of the guild the next time they are online with others.
- **Toasts.** A guildmate's tale pops up near the top of the screen for a few
  seconds. Click it to open the window.
- **Grats!** (or the guild's own cheer) A button on every guildmate's tale. They get a
  toast and a chat line, and everyone sees the count of cheers on the tale.

Catch-up needs at least one other member online with 0.2 or newer. Members still on
0.1 keep sharing and seeing live tales, but can't answer catch-up or see cheers.

## Install

Copy this folder into the game's AddOns folder so that the path is
`World of Warcraft\_forever_\Interface\AddOns\GuildTales\GuildTales.toc`,
then restart the game.

While developing, link the folder instead of copying it, so edits here are live
after a `/reload`:

```powershell
New-Item -ItemType Junction -Path "F:\Games\World of Warcraft\_forever_\Interface\AddOns\GuildTales" -Target "C:\Users\mattm\Documents\GitHub\GuildTales"
```

The folder in AddOns must be called `GuildTales`, the same as the TOC file. The folder
it links to can keep any name.

### Making a release

```powershell
.\package.ps1
```

builds `dist\GuildTales-<version>.zip` from the last commit: one folder, `GuildTales`, to
unzip into `Interface\AddOns`. The version is the one in `GuildTales.toc`, which has to
match `ns.VERSION` in `Core.lua`; the script stops if they differ or if the TOC lists a
file that isn't committed. Uncommitted changes are never in the zip. The roadmap and the
script itself are left out (`.gitattributes`).

### Renamed from Fish Tales

The addon was called Fish Tales while it was being tested. Guild Tales can't talk to
those builds (the hidden channel's name changed with the addon's), so everyone in the
guild moves over together:

1. Quit the game. Delete the `FishTales` folder (or link) in AddOns and put `GuildTales`
   there instead.
2. To keep your feed, trophies and settings, copy two saved-data files to the new name,
   in `World of Warcraft\_forever_\WTF\Account\<account>\`:
   `SavedVariables\FishTales.lua` to `SavedVariables\GuildTales.lua`, and for each
   character `<realm>\<character>\SavedVariables\FishTales.lua` to `GuildTales.lua`
   beside it. Guild Tales picks the old tables up from the copies the first time it loads.
3. The commands are now `/gt` and `/guildtales`. Lines in the guild info start with `GT`;
   lines that still start with `FT` keep working.
4. The companion app's data is read under its old name (`FishTales_Data`) and its new one
   (`GuildTales_Data`), so the app can be updated whenever.

New files (0.4 added `Stats.lua`, `TrophyUI.lua` and `SettingsUI.lua`, then `GuildTab.lua`; 0.4.1 added `Moderation.lua` and `Icons.lua`; 0.5 adds `FeedUI.lua`; 0.6 adds `Members.lua`, `RosterUI.lua`, `ProfileUI.lua`, `MemberMenu.lua`, `Lookout.lua`, `Companion.lua` and `Relay.lua`, and drops `CrewUI.lua`; the crafting directory adds `Crafts.lua`, `CraftUI.lua`, `Tooltips.lua` and `Recipes.lua`) need a full game restart, not just
a `/reload`.

## Moderation (0.4.1)

Officers can remove a tale for everyone (right-click it), remove everything from a
member, or block a member. Each member's addon obeys only when the guild roster shows
the real sender holds one of the top ranks, so nobody can forge or relay a removal.
Removals are remembered, so catch-up can't bring them back, and an officer online
re-sends them when someone logs in.

The guild info text can hold two lines that need no officer online:

```
GT officers: 2
GT block: Name1, Name2
```

`GT officers: 2` (the default) means the Guild Master and the rank below count as
officers. Members on 0.4.0 or older ignore all of this.

## Using it

Click the scroll button on the minimap, or type `/gt`.

The Guild & Communities window also gets a Guild Tales tab (the scroll icon near the
bottom of its right edge, apart from Blizzard's tabs) while your guild is selected. It shows the latest
tales and the crew online, and its **Open Guild Tales** button opens the full window.

| Command | What it does |
| --- | --- |
| `/gt` | Open or close the feed (Guild News, or the guild's own name for it) |
| `/gt roster`, `/gt trophies`, `/gt settings` | Open that page (`/gt crew` still opens the roster) |
| `/gt crafting` | Open the Crafting page; `/gt crafting fishing` opens it on one profession (the start of the name is enough) |
| `/gt tooltips` | Turn the "Can be crafted in guild by" line on item tooltips on or off |
| `/gt profile Name` | Open a guildmate's profile window (your own without a name) |
| `/gt away` | Show the "While you were away" summary again after closing it |
| `/gt companion` | Say whether the companion app's data was found, how many sheets are held and who shared them, and who may share |
| `/gt scale 130` | Window size in percent (80 to 200) |
| `/gt chat` | Turn chat alerts for guildmates' tales on or off |
| `/gt toasts` | Turn popup toasts on or off |
| `/gt loot rare` / `/gt loot epic` | Lowest loot quality to show |
| `/gt sync` | Ask the crew for the last week of tales again |
| `/gt who` | Guildmates online with Guild Tales |
| `/gt minimap` | Show or hide the minimap button |
| `/gt test` | Show five sample tales and a sample toast (`/gt test off` removes them) |
| `/gt test send` | Share a made-up tale with the guild to test sync (add `loot`, `level`, `prof` or `legacy` to pick the kind). Guildmates on 0.4.1 see it marked as a test until their next reload; it is never stored or caught up |
| `/gt remove tests` | Take test tales (`/gt test send`) out of your feed |
| `/gt mod` | Moderation: who counts as an officer, who's blocked, and the officer commands below |
| `/gt mod wipe Name` | Officers: remove a member's tales, crew card and trophy counts for everyone |
| `/gt mod block Name` / `unblock Name` | Officers: ignore a member's messages and hide their data, or stop |
| `/gt mod log` | What officers have removed, and who did it |
| `/gt clear` | Empty your copy of the feed (a sync won't bring those tales back) |
| `/gt recipes` | Say which of your professions' recipes have been noted for the guild, and which windows are still to open |
| `/gt probe` | Report which game features this client supports |
| `/gt probe recipes` | Report what the game says about your character's recipes (for development) |
| `/gt icons` | Browse and search the game's icons; hover for details, click to copy an icon's file number (for development) |

In the window: the tabs along the bottom switch between Daily Catch, Roster and Trophies,
and the cog in the top right opens Settings (click it again to go back). On the Daily
Catch, the search box finds tales by member, item, profession or "level 30", and the
buttons beside it filter by kind and by loot quality. The mouse wheel scrolls, hovering
a loot tale shows the item, and shift-clicking it links the item in chat.
Right-clicking a tale removes it from your feed for good (a sync won't bring it back);
guildmates keep their own copy. An officer's right-click removes it for everyone.

The Roster (new in 0.6) lists everyone in the guild, with or without Guild
Tales. Click a column heading to sort, type in the search box to find a name, class,
rank, zone, note or profession, and use the buttons beside it to show one class, only
members online, members near your level, or those with or without the addon. Click a
member for their profile window (a click on a tale or a trophy row opens it too);
right-click for a menu to whisper, invite or copy their name. The card at the top shows
the guild's crest, message of the day and links. For link buttons, an officer adds lines
like these to the guild info:

```
GT discord: https://discord.gg/...
GT softres: https://...
GT addon: https://...
```

A link button opens a small box to copy the address from, because the game can't open
a web browser.

### The guild's own names

The feed's page and the cheer button on a guildmate's tale take the guild's own names,
for every member, from two lines an officer adds to the guild info:

```
GT feed: Daily Catch
GT cheer: Nice catch!
```

Without them the page is **Guild News** and the cheer **Grats!**. A name keeps to 24
characters (the cheer to 20); colours and other codes are taken out. Settings, Guild
shows the names in use. Counts and trophies say "cheers" whatever the guild's word is.

The **Alts** button beside the filters lists each alt right under its main. Guild Tales
learns who is whose alt in two ways. With the addon: pick **My main** in Settings (General,
under Roster). Each click picks the next of your characters in this guild; a character
joins that list the first time it logs in with 0.6. Picking a main tells guildmates with
Guild Tales which of the guild's characters are yours, and they see them grouped once the
main has logged in too. Without the addon: a guild note such as `alt of Name`,
`alt: Name` or `Name's alt`. A first name is enough when only one member has it, or when only one of the members who share it is a known main (the one you picked in Settings, or one whose own card says so).

If you run the Guild Tales Companion app (a separate Windows program, see the roadmap
below), the roster and the profile window also show gear and professions for members
without the addon, taken from Blizzard's website and marked "from Blizzard's site" with
their age. A member's own crew card is used instead whenever it is at least as new.
Members named on a `GT private: Name1, Name2` line in the guild info are left out, as
are characters whose profile Blizzard doesn't show.

One member running the app is enough for the guild. Guild Tales passes these sheets on to
guildmates who have the addon, but only from ranks the guild trusts, because nobody else
can check what came from Blizzard's site:

```
GT companion: 2
```

That line in the guild info means the top two ranks may share. Without it, the officer
ranks may (`GT officers`); `GT companion: 0` switches sharing off, and then each member
sees only what their own app wrote. A trusted member who was sent the sheets passes them
on too, so they keep moving while the member with the app is offline. A shared sheet is
marked "shared by Name" and never replaces a member's own crew card.

Nothing is sent that wasn't asked for. A trusted member says in one message what they
hold; a guildmate missing some of it asks for exactly those sheets, and they arrive at
about one message a second. For a guild of 36, known recipes and their names included,
that is about 270 messages over six minutes the first time, and one message per login
after that until someone's gear, level, professions or recipes change. `/gt companion`
says what was loaded, what is held and who shared it.

**Crew cards** are passed on the same way, by the same ranks. A member's own addon sends
its card to whoever is online; a trusted member who heard all of it keeps a copy and
hands it to guildmates who were offline at the time, so gear, professions and recipes
reach everyone with Guild Tales, not only those who happened to be on together. A card
that came this way is marked "passed on by Name" and is dated when it last changed. The
member's own card replaces it as soon as it is heard. This needs no companion app, only
one member of a trusted rank online who has the card; `GT companion: 0` switches it off
along with the sheets.

The **Crafting** page (built for 0.8) is the guild's professions in three columns:

- **Professions** on the left, each with how many members have it. Click one, say
  Fishing, and the page is about that profession; "All professions" goes back.
- **Who has it** in the middle, highest skill first, with their place, a bar and the
  skill ("292 / 300"). Members level on skill share a place, and your own line is
  marked. Click a member for their profile, right-click for the member menu,
  shift-click to list what they can make. With all professions shown, this column
  names whoever is highest in each.
- **Recipes** on the right: what the guild knows in that profession and who can make
  each, members who are online first. Click a recipe to whisper one of them. The
  search box finds a recipe by its name, or everything a guildmate knows by theirs.

Skill comes from a member's own crew card or from the companion's sheet, whichever
says more, so the ranking covers members without the addon once someone runs the app.
Known recipes come from two places, put together: the companion's sheets, and each
member's own addon, which shares what its character knows along with the crew card. So
the page fills in without anyone running the app, and a recipe learned today shows
today.

The game only lists a profession's recipes while that profession's window is open, so
the addon reads a profession **the first time you open its window** on a character
(chat says "Engineering: 86 recipes noted") and keeps the list. After that a recipe is
added as you learn it, and each login checks the list against your spellbook. A
character that has never opened its crafting windows with the addon is reminded once;
`/gt recipes` shows what has been noted. Recipes go to guildmates who are online with
Guild Tales when your card is shared; a member who was offline gets them from an officer
who was on (see crew cards above), or the next time you are both on.

A profession shown elsewhere leads here. On the roster, each profession icon on a
member's row says the skill and where it puts them ("Place 3 of 25 in the guild"), and
a click opens that profession's ranking with the member's line marked and in view. The
profession rows in the profile window do the same.

**Item tooltips** use the same data. Hover an item a guildmate can make and its tooltip
gains "Can be crafted in guild by:" with the names indented on the line below ("Annie, Bo +3"); on a recipe to learn ("Pattern: ...",
"Formula: ...") the heading is "Known in guild by:". Members who are online come first, in
green. A recipe that a guildmate's own addon reported is tied to the item it makes,
whatever it is called. One known only from Blizzard's site is tied by name, because the
site and the game number recipes differently: a recipe is nearly always named after
what it makes, a bar finds its "Smelt" recipe, and an enchant shows only on its formula;
there, an item whose recipe is named something else gets no line. Nothing is added
during a fight. Settings (General, "Item tooltips") or `/gt tooltips` switches the lines
off.

When you log in (also new in 0.6), one toast sums up what changed in the guild
since you last played: who levelled, joined, left, changed rank or came back after a
long time. Click it for the list, which sits at the top of the Daily Catch until you
close it. Settings has an Alerts tab to switch that off, and to choose which level-ups
get a toast and a chat line: every level, every 5th, every 10th or none. The feed lists
every level-up either way.
Drag the window by its title bar; Escape closes it.

## Testing with a guildmate

1. Both log in. Within about ten seconds `/gt who` should list each other.
2. One of you loots a rare item or gains a level: the other should get a toast, a
   chat line and a new row in the window.
3. Press **Nice catch!** on that row: the first player should get a toast.
4. One of you logs out, the other earns a tale, the first logs back in: about twenty
   seconds after login chat should say "caught up on 1 tale you missed".

## Files

| File | Role |
| --- | --- |
| `Core.lua` | Setup, events, saved settings, slash commands |
| `Feed.lua` | The list of tales, cheers, and how each tale reads |
| `Comms.lua` | Guild sync: wire format, send queue, catch-up, validation of what arrives |
| `Trackers.lua` | Detects your own loot, levels, profession milestones, Legacy challenges |
| `Crew.lua` | Crew cards: reads your character, shares the card, stores others', and keeps each one whole with a revision so it can be passed on; your characters and your main |
| `Companion.lua` | Reads and checks the companion app's data (the `GuildTales_Data` addon folder, or `FishTales_Data` from an app built before the rename) and keeps one sheet per member, its own or shared, with their known recipes, and the recipes' names |
| `Relay.lua` | Passes those sheets, and crew cards, between guildmates: who is trusted, what is offered, asked for and sent |
| `Recipes.lua` | Your own character's recipes: read when a profession window opens, kept, checked at login, sent with the crew card; files what guildmates send |
| `Crafts.lua` | The crafting directory's data: each profession's members by skill, each recipe's crafters, from the companion's sheets and members' own recipes together |
| `CraftUI.lua` | The Crafting page: professions, who is highest in each, recipes and who can make them |
| `Tooltips.lua` | The "Can be crafted in guild by" and "Known in guild by" lines on item tooltips |
| `RosterUI.lua` | The Roster page: the guild card, filters and the list of every member |
| `ProfileUI.lua` | The profile window: a member's gear, 3D model, professions, trophies and latest tales |
| `MemberMenu.lua` | The right-click menu for a member, the copy box, and the entries added to the game's own menus |
| `Stats.lua` | Trophy counts: counting, sharing, ranking |
| `Members.lua` | One record per guild member: reads the roster and the guild info text, keeps a snapshot between sessions, merges in the crew card or the companion's sheet, works out alts |
| `Lookout.lua` | Tales worked out from roster changes (level-ups, joins, leaves, promotions), and the "While you were away" summary |
| `TrophyUI.lua` | The Trophies page |
| `SettingsUI.lua` | The Settings page |
| `Skin.lua` | Shared look: the window, tabs, cards, lists, buttons, search box and other pieces every page is built from |
| `Toast.lua` | Popup toasts |
| `FeedUI.lua` | The Daily Catch page, and the tale rows the guild window tab also uses |
| `UI.lua` | The window itself: title bar, header, bottom tabs, switching pages |
| `GuildTab.lua` | The Guild Tales tab on the Guild & Communities window |
| `Minimap.lua` | Minimap button and unread count |
| `Moderation.lua` | Officer removals and blocks, checked against the sender's guild rank (which it gets from `Members.lua`) |
| `Probe.lua` | `/gt probe` |
| `Icons.lua` | `/gt icons`, the icon browser |

## Roadmap

1. **0.1 First Cast** - live feed, window, minimap button (done)
2. **0.2 Stocked Pond** - catch-up for missed tales, toasts, "Nice catch!" (done)
3. **0.3 Crew Manifest** - each member's gear, 3D model and professions (done)
4. **0.4 Trophy Wall** - leaderboards, weekly rankings, settings, the Guild Tales tab on
   the Guild & Communities window, officer moderation (done)
5. **0.5 Shipshape** - the new look: bigger window, bottom tabs, search, cards (this version)
6. **0.6 All Hands** - a roster of the whole guild, a profile window, level-ups for everyone,
   "While you were away" and alts under their main (in progress: all built, being tried in game)
7. **0.7 Harbour Master** - data from the companion app, shared with the guild (reading
   and sharing are built and being tried in game; cards for offline members are not)
8. **0.8 Company Store** - crafting directory and item tooltips (both built and being
   tried in game), guild goals, fishing extras

A companion app (a Windows tray app that pulls guild data from Blizzard's web API) is
being built as its own project, Guild Tales Companion (in the folder `GuildTalesCompanion`
beside this one).

[ROADMAP.md](ROADMAP.md) lists everything planned in detail.
