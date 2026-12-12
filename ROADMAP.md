# Guild Tales roadmap

Everything planned or proposed so far that is not built yet, as of 0.5 ("Shipshape").
Tick an item, or add `now`, `later` or `no` after it, to decide what goes into the next version.

Shipped so far: 0.1 First Cast, 0.2 Stocked Pond, 0.3 Crew Manifest, 0.4 Trophy Wall
(plus the Guild Tales tab in the Guild & Communities window) and 0.5 Shipshape (the new
look). Since then: 0.6 All Hands and the crafting directory and tooltips (0.8), built and in use.

Next, in order: **0.6 All Hands** (the whole guild, addon or not), **0.7 Harbour Master**
(the companion app's data in the addon), **0.8 Company Store** (who can craft what).

## One record per member

Until 0.5 a member only exists in Guild Tales if they run it. From 0.6 every page is built
on one record per guild member, merged from up to three sources. Each field remembers
where it came from and how old it is, so the window can say "from Blizzard, 2 days ago".

| Source | Covers | Gives | How fresh |
| --- | --- | --- | --- |
| Guild roster (in game) | Everyone | Name, level, class, rank, zone, notes, online, away or busy, last seen | Live |
| Crew card (the addon) | Members with Guild Tales | Gear, looks, professions, known recipes; later spec, item level | Live |
| Blizzard's web API (companion app) | Level 10 and up, not opted out | Gear, profession skill, spec, guild crest, last login | Daily |

When two sources disagree, the newer one wins, and a member's own card beats the API.

## 0.6 "All Hands": the plan

The roster of everyone, a profile window, level-ups for the whole guild and a "While you
were away" summary. Nothing in stages 1 to 3 changes what guildmates send each other, so
0.6 and 0.5 work together.

### Stage 1: probe, then the member record

- [x] **Extend `/gt probe`** (written: the ROSTER, CREST, SPEC and RECIPES sections).
- [x] **Run it in game.** Done on build 71309, inside the Stockade and out of a fight. (A run in Stormwind was overwritten by it; the probe now keeps its last four reports.)
  - [x] `GetGuildRosterInfo` gives the same 17 values in the same order as the retail client: name with surname, rank name, 0-based rank index, level, class name, zone (offline members keep their last zone), public and officer note, online, away or busy as a number, class token, GUID. `GetGuildRosterLastOnline` gives years, months, days, hours for offline members and nothing for online ones.
  - [x] All 36 rows came through with offline members included (`GetGuildRosterShowOffline` was true; not yet tried with it off). The roster is not in at login: two reads found it empty, the first full one came 3 seconds later. `GuildRoster` is gone; `C_GuildInfo.GuildRoster` is the request.
  - [x] No roster value was secret inside the dungeon. Not yet tried during a fight; `Members.lua` copes either way.
  - [x] In a fight `GetGuildInfoText` is protected: calling it raised ADDON_ACTION_BLOCKED (pcall doesn't stop that). `Members.lua` now leaves the info text and the message of the day alone in a fight and reads them when it ends.
  - [x] The crest can be drawn: `GetGuildTabardFiles` (six texture files), `GetGuildLogoInfo` (colours, emblem 414979, style 73), `C_GuildInfo.GetGuildTabardInfo("player")` (the same as a table) and `SetLargeGuildTabardTextures` all exist.
  - [x] `GetGuildRosterMOTD` works; the guild's message is 167 characters and holds a web address, so the link fallback has something to find. (The length limit of the guild info text can't be probed without writing to it: test by hand when the link editor is built.)
  - [x] `Menu.ModifyMenu`, `C_PartyInfo.InviteUnit` (the plain `InviteUnit` is gone), `ChatFrameUtil.SendTell` and `TooltipDataProcessor.AddTooltipPostCall` exist. Still to try by hand: a whisper and an invite to a name with a surname.
  - [x] Item level: `GetAverageItemLevel` works (53.5 overall, 50.8 equipped). Spec: on a hunter, `C_SpecializationInfo` reports one spec, id 1485, named "Hunter", so Forever's spec is just the class and adds nothing. What a member put points into would have to be read from the trait system (`C_ClassTalents.GetActiveConfigID` answers).
  - [x] Recipes, for 0.8 (`/gt probe recipes`, three runs on build 71309): with no profession window opened since login `GetAllRecipeIDs` gives nothing; with one open it lists that profession only. The findings and what was built on them are under 0.8.
- [x] **`Members.lua`**, the member record (built; checked against a mock of the game, and in game the snapshot saved all 36 members with level, class and last-online time):
  - Reads the roster (today `Moderation.lua` does its own read for ranks: it asks `Members` instead, so there is one reader).
  - Merges the roster row with the crew card from `Crew.lua`; leaves a slot for the companion's data (0.7).
  - Asks the game for a fresh roster every 15 seconds or so while the window is open, every few minutes otherwise.
  - Saves a small snapshot per guild in `GuildTalesDB.roster`: level, rank, class, when we last saw them online, when we first saw them, the addon version they last said hello with.
  - Parses the `GT ...:` lines of the guild info text in one place (officers, block, and the new links).
  - `Members.List()`, `Members.Get(name)`, `Members.OnChange(fn)`.
  - `Members.OnRoster(fn)` hands over what changed in each read (joins, leaves, level-ups, rank changes); stage 3's `Lookout.lua` turns those into tales.
- [x] **Rules for a trustworthy read:** never compare against a roster that is empty, partly loaded or holds a secret value; a member only counts as gone after two full reads without them; snapshots are per guild.

### Stage 2: the Roster page and the profile window

Built and run against a mock of the game (every page built, filters, sorting, menus and the profile window driven by fake clicks, with and without the game's templates). A ticked box below means that; the list after it is what still needs eyes in the game.

- [x] **Roster replaces the Crew tab** (`RosterUI.lua`; `/gt roster`, and `/gt crew` keeps working and opens it). One list of members instead of two.
- [x] **Guild header** above the list: crest (drawn by the game's `SetLargeGuildTabardTextures`; the fishing icon if that draws nothing), guild name, members, online now, how many run Guild Tales, the message of the day (hover for all of it), and link buttons.
- [x] **Columns:** online dot (green, away, busy, offline), name in class colour, level, rank, zone, professions (icons, when a card or the companion knows them), last seen, and a mark with the Guild Tales version for members who have it. Click a column heading to sort.
- [x] **Filters:** search (name, class, rank, zone, note, profession), class buttons, Online only, Near my level, With Guild Tales / Without.
- [x] **Near my level:** a filter that keeps members within a set number of levels of you (3, 5 or 10, in Settings; default 5), nearest first.
- [x] **Hover tooltip:** name, level, class, rank, zone, last seen, notes, then whatever the card adds (professions with skill, later spec and item level), with a line saying how old the card is.
- [x] **Profile window** (`ProfileUI.lua`, `/gt profile Name`): the old Crew detail (gear, 3D model, professions) moved into its own window that anything can open: a roster row, a tale, a trophy row, the right-click menu. A member without a card shows the roster facts and "No Guild Tales". It has Whisper and Invite buttons, and uses the spare room for trophy places and recent tales.
- [x] **Right-click a member** (`MemberMenu.lua`; `MenuUtil.CreateContextMenu`, confirmed on Forever): View profile, Whisper, Invite, Copy name (a small box to copy from: addons can't write to the clipboard), and for officers Block or Unblock and "Remove everything from them", each asking first.
- [x] **"View profile" and "Copy name" on the game's own menus** for a guildmate (chat names, unit frames, the guild window), through `Menu.ModifyMenu`.
- [x] **Links:** lines in the guild info text, readable with no officer online:
  ```
  GT discord: https://discord.gg/...
  GT softres: https://...
  GT addon: https://...
  ```
  Web addresses in the message of the day are picked up as a fallback. Each link is a button that opens a box to copy the address from (the game can't open a browser).
- [ ] **An Edit button for the links**, for members who may edit the guild info: it rewrites only the `GT` link lines and leaves the rest of the text alone. Not built yet; until then an officer types the lines into the guild info by hand. The same editor could set the guild's names (below).
- [x] **The guild's own names:** `GT feed:` names the feed's page (default **Guild News**) and `GT cheer:` its cheer button (default **Grats!**), for every member, from the guild info. The tab, the heading, the guild window's tab, the minimap and help text, toasts and chat lines all follow; counts and trophies say "cheers". Names are cleaned of colours and codes and kept short (24 and 20 bytes, never cut through a letter). Settings has a Guild tab showing the names in use and how to set them. Passes the mock, not yet seen in game.
  - [ ] In game: add the two lines to the guild info and check the tab resizes for a long name, and the cheer button for a long cheer.
  - [ ] Other fishing words stay for now: "Crew online", "top angler this week" and the Master Angler board.
- [x] **Who has the addon:** the version from each hello is saved, so the roster shows it for members who are offline too. No separate tab: a column, a filter and the count in the header.

Still to check in the game (the mock can't show any of these):

- [ ] How the page looks: column widths, the header card, long zone and rank names, the class buttons.
- [ ] The crest draws, with the guild's colours.
- [ ] Whisper and Invite reach a member whose name has a surname.
- [ ] The Guild Tales entries appear on the game's menus (right-click a guildmate's name in chat, and in the guild window), and only for guildmates.
- [ ] The 3D model in the profile window still works as it did on the Crew page.

### Stage 3: level-ups for everyone, and "While you were away"

Built and run against the mock of the game, like stage 2. Not yet seen in the game.

- [x] **`Lookout.lua`** turns what `Members.lua` finds between two roster reads into tales.
- [x] **Live level-ups:** a member's level rose since the last read, so a level tale is told locally, with a toast and chat line like any other. It works for members without the addon. With no window open the roster is now asked for once a minute (it was every five), so these arrive soon.
  - These "seen" tales are worked out by each client from the game's own roster. They are never sent, and never passed on in catch-up, so they can't be forged or relayed.
  - Every client gives a seen tale the same id, so "Nice catch!" and an officer's removal still reach everyone who has it.
  - A member with the addon also tells their own level-up. The two are matched by name and level so the feed shows one: their own tale takes the seen one's place (keeping its cheers), with no second toast.
  - After 15 minutes without a complete roster read (a long dungeon, say), what is found goes in the feed without toasts.
- [x] **While you were away:** at login, once the roster is complete, the snapshot from your last session is compared with now:
  - who levelled, from what to what,
  - who joined, who left, who changed rank,
  - who is back after 30 days or more (measured up to your last session, so being away yourself for a month doesn't make everyone look returned).
  - Shown as one toast ("While you were away: 6 level-ups, 2 new members") that opens a panel at the top of the Daily Catch. Not a burst of toasts, because nobody knows when each one happened. The changes also go quietly in the lists under a "While you were away" heading of their own (level-ups on the Feed tab, one card each even across several levels; the rest on the Guild tab), with a blue mark and no time; their tooltip gives the span between the two sessions. Joins and leaves take no cheers. The panel lists the guild news only (joined, left, changed rank, back): the level-ups are right under it in the Feed tab's list, while the rest would otherwise be a click away on the Guild tab.
  - Members who left are added to the panel about a minute after login, when a second roster read agrees they are gone.
  - The panel stays until you close it, survives a `/reload`, and is forgotten after a day. `/gt away` brings a closed one back.
  - A gap under five minutes (a `/reload`) isn't "away": its changes are told as ordinary tales.
  - The first login with 0.6 only takes the snapshot; there is nothing to compare with.
- [x] **Settings**, on a new Alerts tab of the Settings page: "Level-up alerts": every level, every 5, every 10, off. A second switch for the away summary. The step applies to toasts, chat lines and the away summary; the feed still lists every level-up, and its own filter hides them.
- [x] **Joins, leaves, promotions and returns as live tales**, from the same comparison (new tale kinds, local only). They are news about the guild rather than something a member did, so the Daily Catch lists them on a **Guild tab** beside Feed. They stay out of the feed, its "tales today" count, the minimap button's unread count and the guild window's tab; a member's profile still lists their own.
  - A join gets a toast but no chat line, and a leave gets neither: the game prints its own line for both.
  - Only promotions are tales. A demotion is listed in the away summary as a rank change and is otherwise not announced.

Still to check in the game:

- [ ] A guildmate without the addon gains a level while you are on: the tale, the toast, and how long it takes to show.
- [ ] A guildmate with the addon gains a level: the feed shows it once.
- [ ] Log out, have someone level or join, log back in: the toast, the panel and its layout above the list.
- [ ] The Guild tab on the Daily Catch: someone joins, leaves or is promoted while you are on.
- [ ] The icons picked for joins, leaves, promotions and returns (`/gt icons` can find better ones).

### Stage 4: alts

Built and checked against the mock of the game; not yet looked at in game.

- [x] **Group a member's alts under their main** on the roster: the **Alts** button beside the filters (off by default, remembered). An alt moves to right under its main, set in a little; one whose main is filtered out stays where the sort put it. Searching for a main finds its alts.
- [x] **With the addon:** the saved data is account-wide, so the addon knows your characters in this guild (each is noted when it logs in with 0.6). Nothing is shared until you pick **My main** in Settings; your crew card then carries the main and the list of your characters in one new message (`K`), which older versions ignore. Setting it back to "Not set" tells the guild too.
- [x] **Both ends must agree:** an alt's card naming a main only counts when the main's own card names itself and lists that alt, so nobody can call themselves the guild master's alt. The cost: guildmates see the grouping only after the main has logged in once since the alt was added.
- [x] **Without the addon:** a guild note of the form `alt of Name`, `alt: Name`, `alt - Name`, `Name's alt` or `Name alt`, matched against the roster (a first name is enough when only one member has it, or only one of those who share it is a known main: "Pookie alt" finds Pookie Pal among Pookie Pal, Pookie Pebbles and Pookie Pox). A card beats a note; an alt of an alt belongs to the main at the end of the chain; notes that point at each other group nobody.
  - [ ] Later, if it comes up: a shared first name with no known main among those who have it (nobody in that family runs the addon) still groups nobody. A note can be trusted to mean "an alt", so the main could be worked out from the notes: of the members with that first name, the one whose own note doesn't say it is an alt. Only when exactly one is left; "Pookie Whatever" with no alt note would make two, and then nobody.
- [x] **"Alt of Name" / "Alts: A, B"** on the roster tooltip and in the profile window.

**To check in game:**

- [ ] The filter row still fits with the Alts button on it (search box, class buttons, three buttons, then the With/Without switch on the right). With ten classes present it is tight.
- [ ] The Settings page still fits now that the Roster card has a second row.
- [ ] Log in on two characters, pick a main, and have a guildmate confirm both appear grouped.
- [ ] How the guild's real notes are written: add the shape to `NoteMain` in `Members.lua` if they use another.

### Files

| File | Change |
| --- | --- |
| `Members.lua` | New: roster reads, snapshot, merged member records, guild info lines |
| `RosterUI.lua` | New: the Roster page and guild header |
| `ProfileUI.lua` | New: the profile window; takes the gear, model and profession code from `CrewUI.lua`, which goes |
| `MemberMenu.lua` | New: the right-click menu for a member, the copy box, and the entries added to the game's own menus |
| `FeedUI.lua`, `TrophyUI.lua` | A click on a tale or a trophy row opens that member's profile |
| `Lookout.lua` | New: tales from roster changes, the away summary |
| `Toast.lua`, `FeedUI.lua` | A toast can open something of its own; the away panel and the Guild tab |
| `Moderation.lua` | Gets ranks and info-text lines from `Members`; officer actions join the right-click menu |
| `Feed.lua` | Locally seen tales, matching them with a member's own tale, the level-up step |
| `Crew.lua` | Your characters and your main; the `K` message |
| `Companion.lua` | New (the first piece of 0.7): reads the companion app's data, keeps a sheet per member |
| `Relay.lua` | New (0.7): shares those sheets with the guild |
| `Comms.lua` | Never serves locally seen tales in catch-up; saves each peer's version |
| `UI.lua`, `Core.lua`, `SettingsUI.lua`, `Probe.lua`, `GuildTales.toc`, `README.md` | The tab, commands, new settings, new probes, new files |

### Testing

- [ ] The mock harness: fake rosters fed through `Members` and `Lookout` for each case (level up, level skipped past a step, join, leave, rank change, partial read, secret value, first run, a second guild). Done for `Members` (stage 1), the stage 2 windows, `Lookout` with the away summary (stage 3), alts (stage 4) and the companion's data.
- [ ] In game: the probe report; the roster against the game's own guild window; whisper and invite on a member with a surname; a guildmate without the addon gaining a level; logging out, having someone level, logging back in.

### To confirm

| Question | Assumed |
| --- | --- |
| Does Roster replace the Crew tab? | Yes |
| Does the level-up step hide level-ups from the feed too, or only quieten alerts? | Alerts only |
| Is "All Hands" the name? | Yes |
| May the addon rewrite the `GT` lines of the guild info for officers? | Yes, on a button press |

## 0.7 "Harbour Master": the companion's data in the addon

The companion app itself is a separate project (see below). This is the addon's half.

- [x] **Read the companion's data** at login (`Companion.lua`, built during 0.6): the app writes an addon folder `GuildTales_Data` holding one table, `GuildTalesCompanionData` (format in the companion project's `docs/data-format.md`). Guild Tales lists it as an optional dependency, checks it the way it checks a message from a stranger, and merges it into the member record as the third source. The member running the app sees it straight away, with no relay. `/gt companion` says what was loaded, or why nothing was.
  - A member's sheet stands in for a crew card when there is none, or when Blizzard says the member has played since their card was last heard. Their own card wins whenever it is at least as new, and yours always does.
  - Spec comes from the sheet either way (the game's own API has no spec on Forever).
  - [ ] In game: does the game load `GuildTales_Data` (tick "Guild Tales Data" in the addon list), and do the API's race numbers match the game's, so the profile model draws the right race?
  - Known recipes (`recipes`, with `recipeNames`) are read and shared: see the crafting directory under 0.8.
  - Item level (`ilvl`) is left out on purpose: the companion's format notes say the API rarely gives it for Forever, and not reliably.
- [x] **Per-character sheets with revisions** (`Companion.lua`), for the companion's data: each member's sheet is kept as one line of text with a revision (when that picture was first fetched) and a hash. A later sync that finds the same gear, level and professions is the same sheet, so it keeps its revision and is not sent again. Crew cards have revisions too now (below), recipes with them; trophy counts don't yet.
- [x] **Relay to the guild** (`Relay.lua`; five new message kinds, `D N I W Y`, which older versions ignore). Nothing is sent that wasn't asked for:
  - A trusted member says in one message how many sheets they hold and a hash of all of them (40 to 70 seconds after logging in, and 20 to 40 seconds after anyone else does).
  - A member to whom that is news asks for the list (18 characters per sheet), then for exactly the sheets that are missing or newer. Sheets arrive in pieces of 200 bytes at about one message a second, behind tales and crew cards.
  - It all goes to the whole guild, so one answer serves everyone missing the same thing, and a member who hears someone else ask doesn't ask again. A list that held nothing new is remembered and never asked about again.
  - A lost piece is asked for again (three more times at most); a sheet that arrives whole and fails its checks is not.
  - Run against the real data file through the mock: 36 members took 115 messages (23 KB) and 190 seconds for a member who had nothing; the next login cost one message. With known recipes and their names (0.8) the same file takes 271 messages (55 KB) and 360 seconds.
- [x] **Trust:** sheets are taken only from ranks the guild chooses: `GT companion: N` in the guild info (0 switches sharing off), the officer ranks without that line. The sender's rank is looked up on the roster, as for moderation. A trusted member who received the sheets serves them too. A shared sheet is marked "shared by Name", never replaces a member's own crew card, is hidden if whoever shared it is blocked, and is refused when it is for someone off the roster, on the private line, or dated ahead of the receiver's clock. A member who leaves the guild loses their sheet.
- [x] **Cards for offline members** through the same exchange (`Crew.lua`, `Relay.lua`), so a member's own crew card, recipes included, reaches guildmates who were offline when it was sent. Built and passes the mock, not yet seen in game.
  - **A card is kept whole.** Its messages, from the `R` to a new closing message `F`, are kept as one line of text exactly as they were sent (the transcript). `1 F id revision hash` says when the card last changed and gives the hash of that text. A guildmate who heard every message works out the same hash and from then on holds a copy that can be passed on. A card that says what the last one said keeps its revision, so logging in again isn't news.
  - **Passing on** uses the relay's own messages (`D N I W Y`) and the same trusted ranks, because a card someone else hands over can't be checked. Cards are a list of their own with a digest of their own, since they change far more often than sheets. Their offer waits 70 seconds longer after a hello, so the cards of members who are online go round by themselves first and only the rest is asked for.
  - **Reading one** runs the transcript through the very handlers that read a live card, so there is one set of checks. A copy is marked with who passed it on, is dated when it last changed, and gives way to the member's own card the moment that is heard.
  - **Refused:** a card from a rank that isn't trusted, one that doesn't match its hash, one dated ahead of the clock, one for someone off the roster, blocked, or wiped by an officer since, one for your own character, and one older than what the member was last heard saying. A copy passed on by someone who was blocked afterwards is hidden and replaced by anyone else's.
  - **A message lost on the way** leaves a card without a revision: it is shown but not passed on. The `F` still says which card was meant, and that one is fetched from a trusted member who has it whole.
  - Members who log in within five minutes of each other used to miss the cards of everyone who had just re-sent theirs. An officer now answers for those, their own card included.
  - Not covered: trophy counts (they change too often to ride along), and a guild with no trusted member online when the card went out. Without a trusted rank (`GT companion: 0`) nothing is passed on.
  - [ ] In game, with two guildmates: one changes gear and logs off; the other logs in later and sees the card "passed on by" you. `/gt companion` on both sides says how many cards are held whole.
  - [ ] Later: on a hello, send only the `F` and let whoever lacks that revision ask for it, instead of every member sending their whole card again.
- [ ] **To check in game:**
  - [ ] A guildmate without the app sees gear and professions for a member without the addon, marked "shared by" you. `/gt companion` on both sides.
  - [ ] It keeps to its pace while other traffic is going (tales, crew cards), and in a fight or a dungeon where the game holds addon messages back.
  - [ ] A second officer serves the sheets while you are offline.
- [x] **Leaving members out:** `GT private: Name1, Name2` in the guild info. Every addon drops companion data for those names (built), and the app leaves them out when it is told the list. A character whose Blizzard account has "Community Sites and Apps" switched off is never fetched in the first place.
- [x] **Profile window and roster:** spec, gear and professions for members without the addon, marked "from Blizzard's site" with their age. (Item level still to show.)
- [ ] **Guild crest from the API**, if the game can't draw it.

## 0.8 "Company Store"

- [x] **Crafting directory** (`Crafts.lua`, `CraftUI.lua`; the Crafting tab, `/gt crafting`, `/gt crafting fishing`). Built, passes the mock and the real data file (12 professions, 690 recipes), not yet seen in game.
  - **Professions** on the left with how many members have each. Picking one ranks its members by skill, highest first, with places (ties share one), a bar and "292 / 300". "All professions" shows who is highest in each.
  - **Recipes** on the right for the picked profession (or all): who can make each, online first; a click offers a whisper to any of them. The search box matches a recipe's name or a member's name (shift-click a member to fill it in).
  - Skill comes from the member's own crew card or the companion's sheet, whichever is higher. Recipes come from the companion's sheets and from each member's own addon (below), joined by name within a profession.
  - **How recipes travel:** a member's known recipes ride inside their sheet (`profession:ids`, the ids in order as base-36 steps), so they share its revision and trust rules. The API's recipe ids are its own, not the game's spell ids, so their names come along too, as lists of 250 neighbouring ids (`#0`, `#1` ...) that pass through the relay like a sheet. A recipe whose name hasn't arrived shows as "Recipe 123".
  - [ ] In game: the page at 100% and 130% (do long recipe names and two crafters fit a row?), the whisper menu, and the ranking against what members say their skill is.
  - [x] **Each addon shares its own character's recipes** (`Recipes.lua`; `/gt recipes`), for guilds where nobody runs the app and for recipes learned since the last sync. Built and passes the mock, not yet seen in game.
    - **Reading.** A profession is read when its window opens (`TRADE_SKILL_SHOW`, `TRADE_SKILL_LIST_UPDATE`, `TRADE_SKILL_DATA_SOURCE_CHANGED`, half a second after the last of them): every recipe it lists is kept, and those with `learned` are the known ones. A linked or guild window is skipped, and so is a profession the character doesn't have. `NEW_RECIPE_LEARNED` adds one as it is learned. Twelve seconds after login the kept lists are checked against the spellbook (`IsPlayerSpell`), which catches a recipe learned or a profession dropped while the addon wasn't running. The spellbook only counts once it has confirmed a recipe already on the list, so a client where it can't see recipes without the window empties nothing.
    - **Kept** per character: `GuildTalesCharDB.recipes[202] = { name, ids, all, at }`, the number being the profession's (202 Engineering), the same one Blizzard's site uses.
    - **Sending:** one new message kind, `B`, after the crew card's own: `1 B id flag profession name steps`. The steps are the game's recipe numbers in order, each as its distance from the one before in base 36. Flag 2 starts the whole set, 0 a profession, 1 carries one on. 86 Engineering recipes are one message. Older versions ignore the kind. A member keeps at most 12 professions of 800 recipes for a guildmate.
    - **Joining the two sources.** Every client names a recipe number itself (`C_Spell.GetSpellName`), so no names are sent. The directory files a recipe as a name within a profession, which is where the game's numbers and the site's meet; a member on both lists is counted once. A recipe reported by an addon also brings the item it makes (`GetRecipeOutputItemData`), which the tooltips use.
    - A member's own addon sharing its recipes is not stopped by the `GT private` line, which is about Blizzard's site; a block is obeyed.
    - [ ] In game: open each crafting window once and check the "noted" line and `/gt recipes`; learn a recipe; relog and see nothing is lost; with a guildmate, their recipes on the Crafting page and on tooltips.
    - [ ] Run `/gt probe recipes` once more straight after a full restart, before opening any window: its sample lines now say whether `IsPlayerSpell` answers then. If it doesn't, the login check does nothing and a profession is only brought up to date when its window is next opened.
    - [x] Recipes ride on the crew card, so they reach members who were offline through cards for offline members (0.7).
    - [ ] Names are the client's own, so a guild with members on different game languages would see the two sources side by side instead of joined. English only for now.
    - [x] **`/gt probe recipes`** (written, passes the mock). It reports: whether a profession window has been opened since the addon loaded; what `GetAllRecipeIDs` and `GetRecipeInfo` give, by profession; whether the spellbook knows a recipe as a spell; what the client calls a recipe, and one early recipe from each profession the character may not have; how the game's numbers and names compare with the companion's sheet for this character; and what the learned recipes would cost to send.
    - [x] **Run it** (build 71309, a character with Engineering and Mining; one run before any window, one with each window open). What it found:
      - Before any profession window: `GetAllRecipeIDs` gives no recipes, and `GetRecipeInfo(id).learned` is false even for a recipe the character knows. With a window open: that profession's whole list (Engineering 275 listed, 86 learned; Mining 18 and 12), and `learned` is right for it only.
      - `IsPlayerSpell` and `C_SpellBook.IsSpellKnown` agreed with `learned` on every recipe (86 of 86 and 0 of 189; 12 of 12 and 0 of 6). `IsSpellKnown`, `IsSpellKnownOrOverridesKnown` and `C_SpellBook.IsSpellInSpellBook` said no to all of them. Not yet asked before any window was opened.
      - A recipe from any profession can be named without a window: `C_Spell.GetSpellName(id)` and `GetRecipeInfo(id).name`. `GetTradeSkillLineForRecipe(id)` gives its line, name and parent (2946, "Mining", 186), the parent being the profession's number on the site too. `GetRecipeOutputItemData(id).itemID` gives the item it makes.
      - The site's recipe numbers are not the game's (none the same), but the names are (86 of 86, 12 of 12).
      - Events that exist: `TRADE_SKILL_SHOW`, `TRADE_SKILL_CLOSE`, `TRADE_SKILL_LIST_UPDATE`, `TRADE_SKILL_DATA_SOURCE_CHANGING` and `_CHANGED`, `NEW_RECIPE_LEARNED`, `SKILL_LINES_CHANGED`, `SPELLS_CHANGED`, `LEARNED_SPELL_IN_SKILL_LINE`. Gone: `TRADE_SKILL_UPDATE`, `CRAFT_SHOW`, `CRAFT_UPDATE`, and the old `GetNumTradeSkills`, `GetTradeSkillInfo`, `GetCraftInfo`, `GetSpellInfo`.
      - Cost: 86 Engineering recipes are 198 bytes, 12 Mining 36. Forever's own recipes are numbered up to about 1,319,165.
  - [x] **What a recipe makes and takes**, on its tooltip on the Crafting page: the game's own tooltip of the item it makes (stats and all), then "Makes 5" where it makes more than one, the reagents with their icons and counts (`GetRecipeSchematic`, optional reagents left out), and who knows it. A recipe that makes no item (an enchant) shows its description instead. A reagent the client hasn't loaded is asked for and the tooltip redrawn when it comes. Passes the mock, not yet seen in game.
    - Works for every recipe the game has a number for: those a guildmate's addon shared, and those known only from the site that are in one of your own professions (matched by name against the profession's full list, saved when its window opens). The rest say they'll show once someone who knows the recipe shares it with Guild Tales.
    - [x] In game: `/gt probe recipes` lists each sample recipe's schematic, and it gives reagents for professions the character doesn't have (Leatherworking, Tailoring, Blacksmithing, Alchemy, Enchanting); a reagent's name can be missing until the item is loaded. Hovering a recipe shows the item and its reagents.
    - [x] Each recipe in the list shows its own icon (the item it makes, else the recipe's spell, else an item of its name the client has seen) instead of the profession's.
  - [ ] Reagents for recipes known only from the site, in professions you don't have: the companion would fetch each recipe's crafted item and reagents from the API's recipe endpoint (`/data/wow/recipe/{id}`), if Forever's namespace has it.
  - [ ] Search by the item a recipe makes, or by a reagent.
  - [x] **From a profession to its ranking:** the profession icons on a roster row and the profession rows in the profile window are buttons. Hovering one says the skill and the member's place in the guild; a click opens the Crafting page on that profession with the member's line marked and scrolled into view (the main window comes to the front of the profile window). Right-clicking a roster icon still opens the member menu.
    - [ ] In game: are the 16-pixel icons on a roster row easy enough to hit, and does the row's own tooltip come back cleanly when the mouse moves off one?
- [x] **Item tooltips** (`Tooltips.lua`; the "Item tooltips" setting, `/gt tooltips`). Built and passes the mock, not yet seen in game. "Can be crafted in guild by: Name, Name +3" on an item a guildmate can make, online first in green, three names at most; "Known in guild by: ..." on a recipe to learn. Nothing is added in a fight, on a name the game hides from addons, or on tooltips other than the main one and the chat-link one.
  - A recipe that a member's own addon reported is matched **by the item it makes** (the game says which, see `Recipes.lua` above). The rest are matched **by name**: the sheets carry the web API's recipe ids, which the game doesn't use. In the real data file 617 of 690 recipes are named after what they make. A bar finds its "Smelt" recipe; an enchant has no item, so it shows only on its formula ("Formula: Enchant ..."). English names only.
  - It hooks `TooltipDataProcessor` where the client has it, the tooltip's `OnTooltipSetItem` script otherwise. An error switches the lines off for the session rather than repeating on every item.
  - [ ] In game: which of the two hooks this client has (`/gt probe` lists `TooltipDataProcessor.AddTooltipPostCall`); where the line lands on a recipe's tooltip, which the game fills in twice; bags, the auction house, chat links and the profession window.
  - [ ] A line on a recipe nobody in the guild knows yet ("Nobody in the guild knows this"). Needs the names of recipes no member knows, which the companion doesn't fetch.
- [ ] **Craft requests:** a board where members post what they need and crafters pick it up.
- [ ] **Guild goals:** a shared target such as "500 fish this week", with a progress bar and a tale when it's reached.
- [ ] **Officer tools:** granting titles, adjusting numbers, checks for impossible numbers. *Suggested to defer.*
- [ ] **Fishing extras:**
  - [ ] Personal fishing log (what you caught and where)
  - [ ] Rare catches as tales in the feed
  - [ ] Reminder before fishing tournaments

## Going public

Releasing Guild Tales beyond Pagle Fishing Co: on GitHub, then CurseForge and Wago. The addon keeps being built around this guild; the README says so, so other guilds know not every request will be added.

- [ ] **GitHub:** push the repository and make a release with the zip from `package.ps1`.
- [ ] **CurseForge and Wago listings:** check that both list WoW: Forever as a game version, and whether either wants a `_Camelot.toc` flavour file (see "Before the guild gets it" below). The packagers want a project id in the TOC (`## X-Curse-Project-ID`, `## X-Wago-ID`) once the pages exist.
- [x] **Licence:** MIT, in `LICENSE` and the TOC.
- [x] **README** written for strangers: what it does, install, the guild-info lines, commands, what is shared. No version history.
- [x] **TOC:** notes, author Charmware, website charmware.dev, category.
- [x] **Neutral wording:** the feed and its stat strip, the trophy boards and the help no longer assume a fishing guild ("crew", "angler", "Deckhand" and so on). Master Angler stays, since it counts fish.
- [ ] **Later: let a guild rename the trophy boards and stat labels** (board titles such as Adventurer or Veteran, "tales today", "top storyteller this week"), the same way `GT feed:` and `GT cheer:` rename the feed and the cheer. Deferred on purpose: neutral names for now.
- [x] **Developer commands behind `/gt debug`:** `/gt test`, `/gt test send`, `/gt remove tests`, `/gt probe` and `/gt icons` do nothing and stay out of the help until it is on.
- [ ] **Load test for a big guild:** roster news, cards and recipes for a guild of several hundred, with many members online at once (send queue, catch-up, the relay's offers).
- [ ] **A long play session with BugSack** running, fights included, to catch anything else that is blocked in combat (as `GetGuildInfoText` was).
- [ ] **Other game languages:** say "English clients" in the listings (done in the README), or localize the strings and match recipes by id instead of name.
- [ ] **An editor for the guild-info lines:** an Edit button in Settings (Guild) for officers, so nobody has to type `GT feed:` by hand.
- [ ] **The open in-game checks** under "Before the guild gets it".
- [ ] **Companion app:** release later, code-signed. Deferred; the addon works without it.

## Before the guild gets it

- [x] **Restrict or remove `/gt test send`.** Done in 0.4.1: test tales travel as their own kind (`X`), so receivers mark them as tests, drop them at reload and never re-share them. Clients on 0.4.0 ignore them.
- [ ] **Make a release zip**, so members install a known version and we can roll back. (The folder is under git since 0.5; nothing is pushed anywhere yet.)
- [ ] **Finish the open in-game tests:**
  - [ ] Crew model when you target another member
  - [x] Crew model of a member of another race (offline): their race and gear on your body
  - [x] On build 71346, `/gt probe models` panel F showed a male Human wearing the test item, using a male Night Elf target.
  - [ ] After a reload with nobody around, the hint under the model suggests targeting a player of the right gender. The preview updates when one appears.
  - [x] Build 71346, after briefly targeting a male player and clearing the target, the profiles still showed the correct genders after 20 seconds and the hint stayed hidden.
  - [ ] Model swaps to the member's real one when they come near, and stays after they leave
  - [ ] Crew model in the dressing room scene: framing per race, left-drag turns, wheel zooms,
        right-drag pans, hover buttons (zoom, turn, reset view), no leftover model when switching races
  - [ ] Adventurer (quests) board ticks up on a quest turn-in
  - [x] Fresh `/gt probe` MODEL section: can the newer model system draw other races? **Yes**, via `SetModelByUnit`'s race argument (see Crew below).
- [ ] **Packaging:** check whether Forever wants a `_Camelot.toc` flavour file.
- [x] **README:** add the Guild tab to the roadmap section.
- [ ] **Look at 0.5 in game with the plain stand-ins**, if a client ever lacks one of the game's window pieces (so far only checked against a mock of the game).

## Daily Catch (feed)

- [ ] **More kinds of tale:** boss and dungeon first kills, Exalted reputations, new mounts, rare fish, deaths.
- [ ] **Champion tales:** a tale when someone takes first place on a weekly board.
- [ ] **Roster tales:** joins, leaves, promotions and welcome-backs (0.6, stage 3).

## Roster and profiles (after 0.6)

- [ ] **"Up for" flags:** a member with the addon marks themselves up for a dungeon, questing or fishing; the roster shows it and can filter on it. Says what people want to do now, which a level range can't.
- [ ] **Things to do together:** for members near your level, suggest dungeons and zones. Needs a hand-kept table of Forever's level ranges.
- [ ] **"In your zone" and "3 guildmates in Stranglethorn"** lines, straight from the roster.
- [ ] **Profile links in chat:** a clickable `[Guild Tales: Name]` that opens the profile.
- [ ] **Private notes** on guildmates, kept on your own computer.
- [ ] **Item level on the crew card**, for the tooltip and the profile. Spec is just the class on Forever (see the stage 1 probe); showing where a member's talent points went needs the trait system looked into first.
- [ ] **A nudge:** a button that whispers the addon's download link to a member without it. One press, one whisper; never automatic.
- [x] **Real models for other races** (built: the Crew model is now a ModelScene actor).
  Probe result (build 71037): **works** through `ModelSceneActor:SetModelByUnit("player", ..., customRaceID)`
  (7th argument, added in retail 11.2.5; the in-game shop uses it). Panel D drew a Human wearing the tried-on
  item. The body keeps the source unit's sex. Face and hair can differ from the member's.
  Dead ends: `SetCustomRace` is gone from both model types, and a bare race body by display ID
  (`SetDisplayInfo(50)`) comes out untextured. Undressed NPC bodies (Forever displays 139629-139656, one
  per race and sex) load fully textured in the right race and sex, but `TryOn` reports success and shows
  nothing: their skin is pre-baked, so armour can't be drawn on. `Undress` doesn't strip an NPC's own gear.
- [x] **Match the gender on offline profiles.** On build 71346 the same race override worked with
  another player as the source. In `/gt probe models`, D used the viewer and gave Human female
  (1000764). E used the target and gave Night Elf male (974343). F used that target with race 1
  and gave Human male (1011653), including the chest piece. Loading the file after the player in A
  distorted the head. Humans, Night Elves and Skyborne share the same `player` actor in scene
  596, so reusing that actor can erase a previous model. The profile now keeps five separate
  actors for the opposite sex, one for each race on your side. They last until logout or a UI
  reload. A visible member still takes priority over a preview.
- [ ] **Portrait booth:** a button that photographs your own character on a plain background with
  `Screenshot()` (available; the client saves jpeg at quality 3 by default) and records where the model sat,
  so the companion app can crop it and share a true portrait (face, hair, transmog) with the guild.
  The web API's character renders may do the same job with no button; only members running the app
  would see either, since pictures can't travel over the addon channel.
- [ ] **"Transmogged" line** on gear tooltips.
- [ ] **Remember the profile model's zoom**, or start it closer: it opens small.

## Trophies

- [ ] **Derbies:** weekly or officer-set competitions.
- [ ] **Titles** for champions, possibly shown in chat.
- [ ] **More boards:** rarest catch, Angler of the Week, levels gained this week, dungeons cleared, gold looted.
- [x] **Notice Board:** guild events. Built as a page of its own: see Events below. (The message of the day moves to the roster header in 0.6.)

## Events

The guild's events from the game's calendar, on an Events tab after Trophies (`Events.lua`, `EventsUI.lua`; `/gt events`). Built and run against a mock of the calendar; not yet seen in game. Where the tab sits is not settled.

- [x] **Only the guild's own:** the calendar's guild events (with sign-ups) and guild announcements. Holidays, raid resets, the game's other entries and invitations sent to single players are left out.
  - [ ] An officer who invites the guild to an invite-only event (instead of making a guild event) puts it on each member's calendar as a personal invitation, which is left out. If the guild does that, the kinds are one table in `Events.lua` (`GUILD_KINDS`).
- [x] **Nothing is sent between addons.** Every member's game already holds the guild's calendar, so each client reads its own: `C_Calendar.GetNumDayEvents` and `GetDayEvent`, a month at a time, as the game's calendar window does. Months are counted from the one the game's calendar shows, so each read works that out and never turns the game's calendar. A month that can't be read (a value hidden in a fight) keeps what it last showed.
- [x] **The page:** one month under a heading for each day ("Today, Thursday 10 December", "in 8 days"), each event with its time, kind (raid, dungeon, PvP, meeting, other, announcement), who posted it and your own answer (signed up, tentative, not signed up...). Arrows turn the month, one back and twelve ahead; Today returns to this month at the first day still to come, with earlier days dimmed above it.
- [x] **Descriptions**, as a line under the event (cut to fit) and whole on its tooltip. The game's list of a day's events has none: it gives a description only once the event is opened. So the events of the month on screen are opened one at a time with nothing shown (`C_Calendar.OpenEvent`, then `GetEventInfo` on `CALENDAR_OPEN_EVENT`, then `CloseEvent`).
  - Read again when the game says its list of events changed, and each time the page is opened if the last read is 30 seconds old or more.
  - Left alone while the game's calendar window is up, since opening an event would change what the player is looking at, and in a fight. It carries on within two seconds of both being over, so a description edited in the calendar shows once the calendar is closed.
  - Calendar news that arrives during a read or within two seconds of one counts as the read's own echo, and at most 60 events are opened in two minutes, so it can't feed itself.
  - [ ] In game: does a description show a moment after the page opens, and follow an edit once the calendar window is closed? Does the event window stay shut when the calendar is opened afterwards? `/gt probe calendar` says how many were read and how many went unanswered.
- [x] **A click opens the event in the game's calendar**, where it can be read in full and signed up for; "Open calendar" opens the calendar itself. Neither is tried in a fight.
- [x] **`/gt probe calendar`** (written): which calendar functions and events exist, what each month's entries look like, the game's own guild event list, and what `Events.lua` made of them.
- [ ] **In game:**
  - [ ] Run `/gt probe calendar` with a guild event and an announcement on the calendar. Does `calendarType` say `GUILD_EVENT` and `GUILD_ANNOUNCEMENT`, and do months two or more ahead answer without the calendar window being turned to them?
  - [ ] Does the list arrive by itself a few seconds after login, and follow an event being made, changed or removed while the page is open?
  - [ ] A click opens the right event, also for a month the calendar wasn't showing.
  - [ ] Times are the realm's, and follow the game's 12 or 24 hour clock.
  - [ ] The icons picked for each kind of event (`/gt icons` can find better ones).
- [ ] **Later:**
  - [ ] Making an event from the page (the game wants a key press or click for that, so it needs trying first).
  - [ ] How many have signed up, and who. The game says once an event is opened, which the descriptions now do: `GetNumInvites` and `EventGetInvite` could be read then (the list may come a moment later, with `CALENDAR_UPDATE_INVITE_LIST`).
  - [ ] A reminder toast before an event you signed up for, and today's events on the feed page.

## Window and look

0.5 left room for more: each page has a tab strip that holds one tab today.

- [ ] **More page tabs:** for example Feed / While you were away / Notice Board on the Daily Catch, Boards / Derbies on Trophies.
- [ ] **Settings in their own window**, once there are enough of them to need it.

## Moderation

Lets officers remove wrong or malicious data. Verification comes from the game itself: the server
reports who sent every addon message (it can't be faked), and the guild roster gives each sender's
rank, so a removal is only obeyed if the sender's rank qualifies.

Gaps today: live tales, crew cards and trophy counts are always filed under the real sender, but
catch-up answers carry their own name field for each tale (`Comms.lua`), so a tampered addon could
relay tales credited to anyone. Nothing can be deleted, and catch-up would bring a cleared tale back.

- [ ] **Hide members who've left the guild:** tales, cards and counts for characters no longer on the roster are hidden. Kicking someone cleans up their data everywhere. (Easy once `Members.lua` exists.)
- [ ] **Record who relayed each caught-up tale**, so an officer can remove everything a bad actor passed along.
- [ ] **Disowning tales:** if your addon sees a tale credited to you that it never told, it tells the guild and everyone drops it.
- [x] **Officer actions**, checked against the sender's rank (0.4.1, `Moderation.lua`):
  - [x] Remove one tale (right-click it)
  - [x] Remove everything from a member (tales, card, counts): `/gt mod wipe Name`
  - [ ] Reset a member's trophy counts on their own (today only as part of a wipe)
  - [x] Block a member (their future messages are ignored): `/gt mod block Name`
  - [ ] Right-click menu on members (0.6, stage 2; today: `/gt mod` commands)
- [x] **Remembered deletions:** each client keeps a list of what was removed, so catch-up can't bring it back. Officers' addons share the list when someone logs in, like crew cards.
- [x] **Blocklist in the guild info text** (e.g. `GT block: Name1, Name2`): only allowed ranks can edit it and everyone can read it, so it works with no officer online. Can also hold the officer-rank setting.
- [x] **Moderation log:** every action shows which officer took it (`/gt mod log`, chat only for now).
- [x] **Probe first:** confirmed on Forever (client 1.60.1): `GetGuildInfoText`, `CanEditGuildInfo`, 0-based roster rank indexes,
  `C_GuildInfo.GuildControlGetRankFlags` (flag 8 = remove member: ranks 0-2 have it) and `MenuUtil.CreateContextMenu`.
  Roster names carry the surname ("Lkma Thefirst"), and an online guildmate's addon name matches the roster
  ("Puppy Rock", rank index 6), so officer checks can find senders.
- [ ] **In-game test with a guildmate on 0.4.1:** an officer right-clicks a tale and removes it for everyone; a non-officer's
  removal stays local; `/gt mod block` and `unblock`; a removed tale stays gone after `/gt sync`.

Rule: a removal only counts when it comes straight from an officer, never relayed by another member,
or a bad actor could forge removals and wipe real data.

Who counts as an officer (pick one):

- [ ] Guild Master only
- [x] Ranks up to a cutoff set in the guild info text (`GT officers: N`, default 2: Guild Master and the rank below).
  Decided: Pagle Fishing Co keeps the default; Master Angler (rank 3) is not an officer even though it can remove members in-game.
- [ ] Anyone the game allows to kick members (needs a rank-permissions function confirmed on Forever)

Limits: an officer's account becomes trusted; members can still lie about their own counts (this cleans
up afterwards, it doesn't prevent it); until an officer is online or the info text is updated, members
who haven't heard about a removal still see the data.

## Companion app

A separate project, `GuildTalesCompanion`, beside this one. The addon must keep working fully
without it. The app path is never live: its data is as fresh as your last login or `/reload`.

- [x] **Renamed with the addon.** The app is Guild Tales Companion and writes the `GuildTales_Data` folder, the `GuildTalesCompanionData` table and the title "Guild Tales Data". It carries its settings over from the old name and removes the `FishTales_Data` folder it wrote. The addon still reads both names. Only the project's folder keeps the old name.

### Version one (being built)

One member, or a few, runs it. It needs no server.

- [ ] **Rust, in the Windows system tray**, with a "Start with Windows" switch. Small footprint; idle until a sync is due.
- [ ] **Pulls from Blizzard's web API** with an API client the person running it registers themselves: the guild roster and crest, then each member's profile, gear, professions and spec. Once a day by default, or on "Sync now".
- [ ] **Writes the `GuildTales_Data` addon folder** for the game to read. Never writes to the game's saved data and never touches the Guild Tales folder.
- [ ] **Leaves members out:** a list in the app; a profile the API refuses (below level 10, never logged out, or the account's "Community Sites and Apps" setting off) counts as opted out.
- [ ] **Finds out what the API really offers for Forever.** What is known so far comes from community probing in November 2026, not from Blizzard: the `profile-forever-{region}` namespace, characters addressed as `name-surname` with no realm, an app key with no player sign-in. Whether it lists each character's known recipes is the open question that matters most for the crafting directory.

### Later

- [ ] **Daily Catch to Discord:** the app reads the addon's saved data and posts tales to a channel. A reason for more members to run it.
- [ ] **Updater:** installs the addon from GitHub releases, keeps a backup of the previous version, says when a game restart is needed, and updates itself with a code-signed installer.
- [ ] **Portraits:** character renders from the API, or the portrait booth's screenshots, written into the data folder.
- [ ] **A guild service** (Cloudflare Worker with a D1 database), only if the guild wants a web page, long feed history or sign-in with Discord:
  - Discord sign-in, optionally limited to a role; admin rights from a Discord role
  - Push ("my changes") and pull ("changes since my last sync") endpoints
  - Per-category consent switches in the app, all off by default; an "Allow guild storage" setting that travels with each member's card
  - Export and delete-my-data; rate limits, plus size and schema checks on every upload
- [ ] **More than Windows**, if anyone plays on a Mac.

### Open questions

| Question | Answer |
| --- | --- |
| App language: Rust or C#? | Rust |
| Does the API list known recipes per character on Forever? | The companion session will find out |
| Which ranks may relay companion data to the guild? | The officer ranks, unless the guild info says `GT companion: N` (assumed; built that way) |
| Will the GitHub repository be public? | |
| Does anyone play on Mac? | Version one is Windows only |
| If there is ever a service: a Discord role or just server membership? How long are tales kept? | |

## Suggested order

1. 0.6 All Hands, stages 1 to 3 (stage 4 if it fits)
2. Before the guild gets it: release zip, the open in-game tests
3. Companion app, version one (in parallel, its own project)
4. 0.7 Harbour Master: read the companion's data, then revisions, relay and cards for offline members
5. Moderation gaps: hide departed members, record relayers, disowning tales
6. 0.8 Company Store
