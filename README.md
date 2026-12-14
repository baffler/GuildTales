# Guild Tales

A guild addon for World of Warcraft: Forever. Guild Tales keeps a shared feed of what
your guildmates are up to (loot, level-ups, profession milestones), and adds a full
roster, profile windows, a crafting directory, weekly trophies and the guild's events.

Each member's addon notices its own character's moments and tells the rest of the guild
over the guild's hidden addon channel. There is no server, account or website involved:
everything stays between members of your guild who run the addon.

[What's new in Guild Tales](CHANGELOG.md)

## Made for one guild

Guild Tales was made for **Pagle Fishing Co**, a small guild on the US servers
(normal ruleset). It is shared in case other guilds enjoy it too, but features are
chosen and shaped around what that guild needs. Suggestions and bug reports are
welcome; just know that not every request will be added, since each one has to make
sense for a smaller guild like ours.

## Features

- **Guild News.** A feed of tales: rare or better loot, every level-up, professions
  (Fishing included) reaching 75, 150, 225 and 300, and Legacy challenges. Search by
  member, item or profession and filter by kind and loot quality. Hover over a loot
  row to see the item. **Shift-click** to link it in an open chat box or **Ctrl-click**
  to try it on in the dressing room. Guildmates can cheer a tale with **Grats!**
  Three or more rare items in quick succession share one line. For example, if a
  guildmate loots three items, you'll see the newest one and **+2 more**. Both shortcuts
  work on that newest item. Click the row to pick from all three, then **Hide items**
  to fold the list back up.
  Epics always get their own line, and Craftsman's Writs and Sealed
  Writs are left out.
- **Catch-up.** Log in and a guildmate who is online fills in the tales you missed, up to
  a week back.
- **Toasts and chat alerts** for guildmates' tales, both optional.
- **News about everyone.** From the guild roster, Guild Tales also notes level-ups,
  members joining or leaving, promotions, and someone coming back after 30 days or more,
  for every member, with or without the addon. When you log in, a "While you were away"
  summary lists what changed since you last played.
- **Roster.** Every member of the guild, sortable and searchable by name, class, rank,
  zone, note or profession, with filters for class, online, near your level and who runs
  the addon. Alts can be listed under their main. The guild's crest, message of the day
  and links sit at the top.
- **Profiles.** A member's gear, a 3D preview, their professions, trophies and latest
  tales. The preview shows their gear on a model of their race and gender. If there's
  a prompt under the model, target or mouse over a nearby player of the indicated
  gender. For a guild tabard, use a guildmate of that gender and any race. The
  preview leaves the tabard off a stranger's model to avoid showing the wrong crest.
  Guild Tales can reuse the model until you log out or reload. Face and hair may
  differ until the member is nearby and the game can show their real character.
- **Crafting.** The guild's professions ranked by skill, every recipe the guild knows and
  who can make it, online members first. Click a recipe to whisper a crafter.
- **Item tooltips.** Hover an item a guildmate can make and its tooltip says
  "Can be crafted in guild by:" with their names. A recipe to learn says
  "Known in guild by:".
- **Trophies.** Ten boards, each ranked this week and all time: fish caught, tales told,
  cheers received and given, rare loot, Legacy points, quests, deaths, level and total
  profession skill. The week turns over on Tuesday 15:00 UTC. Numbers are self-reported,
  so the boards are for fun, not proof.
- **Events.** The guild's events and announcements from the game's calendar, a month at
  a time under a heading for each day, each with its description and your own sign-up.
  Holidays and the game's other calendar entries are left out. Click an event to open
  it in the game's calendar, where events are made and signed up for.
- **A Guild Tales tab** on the game's Guild & Communities window, with the latest tales
  and who is online.
- **Officer moderation.** Officers can remove a tale for everyone, remove everything from
  a member, or block a member.

## Install

Get Guild Tales from CurseForge or Wago, or download the zip from the releases on
GitHub. To install by hand, unzip it into the game's AddOns folder so that the path is

```
World of Warcraft\_forever_\Interface\AddOns\GuildTales\GuildTales.toc
```

then restart the game. Every member who wants to share tales needs the addon; members
without it still show up on the roster and in the roster news.

## Using it

Click the scroll button on the minimap, or type `/gt`. You can also give it a key, in
Settings or in the game's Key Bindings under AddOns; none is set unless you pick one.
The tabs along the bottom of the window switch between Guild News, Roster, Crafting,
Trophies and Events, and the cog in the top right opens Settings. Drag the window by its title bar;
Escape closes it.

Guild News shows times in your local time zone. To switch from **3:45 PM** to **15:45**,
open **Settings → General → Feed and roster** and choose **24-hour** under **Feed time format**.

Right-click a tale to remove it from your own feed (guildmates keep theirs). Click a
member anywhere for their profile, or right-click for a menu to whisper, invite or copy
their name.

The game only lists a profession's recipes while its window is open, so open each of
your crafting windows once per character. Chat confirms it ("Engineering: 86 recipes
noted"), and from then on new recipes are added as you learn them. `/gt recipes` says
which windows are still to open.

### Alts

The **Alts** button on the roster lists each alt right under its main. By default,
if the main or any visible alt is online, the whole group appears with the online
players. Online alts come first under the main.

Guild Tales learns who is whose alt in two ways:

- **With the addon:** pick **My main** in Settings (General). Each click picks the next
  of your characters in this guild; a character joins that list the first time it logs
  in with the addon.
- **Without the addon:** a guild note such as `alt of Name`, `alt: Name` or `Name's alt`.
  A first name is enough when only one member has it, or when only one of the members
  who share it is a known main.

## Setting it up for your guild

Guild Tales needs no setup. Officers can adjust it for the whole guild by adding lines
to the guild info text (Guild & Communities window, Guild Information). Every member's
addon reads them, so they work without an officer online.

| Line | What it does |
| --- | --- |
| `GT officers: 2` | How many of the top ranks count as officers for moderation (default 2: the Guild Master and the rank below) |
| `GT block: Name1, Name2` | Members whose messages are ignored and whose data is hidden |
| `GT feed: Daily Catch` | The feed's name (default **Guild News**, up to 24 characters) |
| `GT cheer: Nice catch!` | The cheer button's word (default **Grats!**, up to 20 characters) |
| `GT discord: https://...` | A link button on the roster's guild card; any word works (`GT softres:`, `GT addon:`) |
| `GT private: Name1, Name2` | Members left out of data from the companion app |
| `GT companion: 2` | How many top ranks may pass on character cards and companion data (default: the officer ranks; `0` turns passing on off) |

The game can't open a web browser, so a link button shows the address in a box to copy.
Settings (Guild) shows the names in use.

### Moderation

Officers remove a tale for everyone by right-clicking it, and use `/gt mod` for the
rest. Each member's addon obeys only when the guild roster shows the real sender holds
an officer rank, so nobody can forge or relay a removal. Removals are remembered, so a
catch-up can't bring them back.

## Commands

| Command | What it does |
| --- | --- |
| `/gt` | Open or close the window |
| `/gt roster`, `/gt trophies`, `/gt events`, `/gt settings` | Open that page |
| `/gt crafting` | Open the Crafting page; `/gt crafting fishing` opens one profession |
| `/gt profile Name` | Open a guildmate's profile (your own without a name) |
| `/gt away` | Show the "While you were away" summary again |
| `/gt recipes` | Which of your professions' recipes have been noted |
| `/gt tooltips` | Turn the item tooltip lines on or off |
| `/gt chat`, `/gt toasts` | Turn chat alerts or toasts on or off |
| `/gt loot rare` / `/gt loot epic` | Lowest loot quality to show |
| `/gt scale 130` | Window size in percent (80 to 200) |
| `/gt minimap` | Show or hide the minimap button |
| `/gt who` | Guildmates online with Guild Tales |
| `/gt sync` | Ask guildmates for the last week of tales again |
| `/gt clear` | Empty your copy of the feed |
| `/gt companion` | What companion data was found and who shared it |
| `/gt mod` | Moderation: who counts as an officer, who's blocked, and the officer commands |
| `/gt mod wipe Name` | Officers: remove a member's tales, card and trophy counts for everyone |
| `/gt mod block Name` / `unblock Name` | Officers: block or unblock a member |
| `/gt mod log` | What officers have removed, and who did it |

`/guildtales` works as well as `/gt`. Developer commands (sample tales and test messages)
are hidden until `/gt debug` turns them on.

## What is shared

Only with guildmates who run Guild Tales, over the guild's addon channel:

- your tales and the cheers you give,
- a card about each of your characters: level, race, class, equipped gear, professions,
  skill and known recipes,
- your trophy counts,
- which of the guild's characters are yours, if you pick a main.

Nothing leaves the game. Roster news (level-ups, joins and so on) is worked out by each
member's addon from the game's own guild roster and is never sent.

## Compatibility

- World of Warcraft: Forever (interface 16001).
- English game clients. Other languages may work in part, but recipe and profession
  names are matched in English.
- Guildmates should keep to the same version where they can. Older versions keep sharing
  tales, but may miss newer parts such as cheers or cards.

## Companion app

A separate Windows companion app, which fills in gear and professions for members
without the addon from Blizzard's website, is planned for release later. The addon
works fully without it.

## Credits and licence

Made by **Charmware** for Pagle Fishing Co. More at [charmware.dev](https://charmware.dev).

Released under the [MIT licence](LICENSE).

## For developers

`package.ps1` builds `dist\GuildTales-<version>.zip` from the last commit. The version in
`GuildTales.toc` has to match `ns.VERSION` in `Core.lua`. While developing, link this
folder into `Interface\AddOns\GuildTales` (a junction) so edits are live after a
`/reload`; a new file needs a full game restart. The zip leaves out `Probe.lua` and
`Icons.lua` (`/gt probe`, `/gt icons`), which are only for development.
[ROADMAP.md](ROADMAP.md) lists what is
planned.
