# Changelog

This is a translation of the original project's changelog. The English build notes come first. Everything below them describes the original releases, whose downloads are in Chinese.

## English translation of v2.0.0

- Translated the menus, cards, rules, messages, launcher, updater and documents into English. The rules and protocol 20 are unchanged.
- Chinese text from the public server and from hosts on the original version is translated on arrival (`english.lua`).
- Labels shrink or wrap when the English text is longer than the original layout (`text_fit.lua`).
- The separate updater is now called `Check for Updates.exe`. Updates still come from the original project and install its Chinese version.

## Phantom Toast v2.0.0, official release

- Guest Mode supports 2–4 players, with 3 lives in Normal and 1 in Fast.
- Added Drunkard Mode, with a random first player and clockwise turns, and no dice, souls or cards.
- Added the two-player Femme Mode. Choose roles in the Casual Hall, with separate coins and two endings.
- Added a separate `Check for Updates.exe`.

**About sharing custom portraits**

Guest and Drunkard rooms over Steam P2P in the Casual Hall automatically sync the seven media groups of your current character to the table, including a selection remembered from last time and the original MP4 files. The host passes them on to other players. Only use media you are willing to share. Others don't need to import anything, and received media isn't added to their library. Cloud relays still need the same media installed on each PC. The Refereed Hall and Femme Mode use fixed portraits.

**Installing and compatibility**

Everyone at the table should update to v2.0.0 (protocol 20). You need the original game on Steam and to be signed in. Download PhantomToast-Native-2.0.0.zip, extract all of it to a new folder with a short path (such as D:\Games\Toast200), keep your old version and saves, and run together.exe. A long path can make updates fail. The .sig file is the signature used by the updater.

**What was tested**

Femme Mode's two endings and custom portrait syncing haven't been fully tested between two PCs yet.

## Phantom Toast v1.3.2

The mod's official name is now "PUKEY GODDESS SHOT TRICK Phantom Toast" (酒鬼女神的酒诡 朋友的酒). This version stays on protocol 20 with the same match rules.

- Rebuilt chat input for the tavern and matches. Press T or Enter to open chat. Movement and the camera are locked while you type. Enter sends and Esc closes.
- Chat now uses the Windows input method. Switch with Win + Space and paste with Ctrl + V. Changed how Chinese candidates are confirmed and how backspace works.
- Adjusted the space between nicknames and messages, so short nicknames are covered less often. The chat box and emote wheel are now on the in-game cursor layer.

Committing candidates in some Chinese input methods and the in-game cursor still need testing in the real game. If you can't type Chinese directly, paste it with Ctrl + V.

## Phantom Toast v1.3.1

- The emote wheel can turn pages with A / D, matching the `<` and `>` on screen. While the wheel is open these keys don't reach the character or the original menus.
- Fixed input method focus for Chinese in 3D tavern and match chat, so the Windows IME candidate window appears at the chat input line.
- Protocol 20, match rules, chat emotes and room status are the same as v1.3.0. Everyone at the table should update together.

## Phantom Toast v1.3.0

### Tavern and match chat

- Press T or Enter while exploring the 3D tavern or during a match to open chat. Enter sends and Esc closes. It shows five lines, the mouse wheel scrolls back, and the mouse still controls the game.
- Nicknames use the intoxication bar colors. When chat is closed, new messages from others appear briefly at the middle left.
- Click the smiley next to Send for chat emotes. Hold E for the emote wheel, move to an emote and release E to show it over your character's head. The arrows turn the page. A short press of E still interacts while exploring.
- There are 12 emotes on two pages. They are included, so you don't need the digital artbook.

### Room status in the lobby

- Rooms you can join are listed first. Public and casual rooms that have started show a gold "In Game". You can't join them, and Quick Match skips them.
- Original players can still reconnect. Private rooms stay hidden. For direct Steam casual rooms, the host also needs 1.3.0 to stay listed during a match.

### Installing and updating

- Protocol 20. We recommend that the whole table upgrades to 1.3.0. If your version supports updates, choose "Check Updates" in the main menu.
- To install by hand you only need PhantomToast-Native-1.3.0.zip. Extract all of it to a new folder and run together.exe. Keep your old folder and saves. The original game must be installed from Steam.
- Supports the original game's builds 27229662, 27263398 and 27430232 (original 1.0.3).

## Phantom Toast v1.2.5

### Rules and interface

- Demon's Liver reduces the intoxication gained from each glass, down to 0. Water's −3 sobering effect is kept.
- The card guide leaves room for line breaks and margins in long rules, so text isn't covered by the frame or the controls below.
- The rules engine, the client's rules, the card guide and the comparison are kept in sync by one generator check.

### Quick Match

- Registering a quick room now backs off when it hits a rate limit, instead of creating rooms again and again. Failed directory queries and registrations wait before retrying.
- Quick rooms still wait in the multiplayer lobby, and start when everyone agrees or at four players.

### Updating and installing

Supports the original game 1.0.3 on 64-bit Windows, still on protocol 20. Everyone at the table should update to v1.2.5. To install by hand you only need PhantomToast-Native-1.2.5.zip. Extract all of it to a new folder and run together.exe.

## Phantom Toast v1.2.4

### Quick Match

- Click "Quick Match" in the Refereed Hall or Casual Hall to join a quick room in the current hall, or another room with space. If there is none, a "Quick Room" in Normal Mode is created automatically. You can also join one from the list.
- Players in a quick room wait in the multiplayer lobby. When a second player joins, everyone sees "Match Found", the number of players and the votes to start. "Start 1/3", for example, means 1 of 3 players has agreed.
- The match starts when all 2–3 players agree, or at 4 players. While waiting, click "Leave Room" or press Esc to leave. Your vote is removed, and the temporary room closes if its host leaves while waiting.
- Standard rooms still wait in the 3D tavern, and the host starts the match.

### Updating and installing

Supports the original game 1.0.3 on 64-bit Windows, still on protocol 20. Everyone at the table should update to v1.2.4. Older clients can't see quick rooms.

If you have v1.2.3, click "Check Updates" in the main menu. To install by hand you only need PhantomToast-Native-1.2.4.zip. Extract all of it to a new folder and run together.exe. Keep your old folder, because a manual install doesn't move data from older versions.

## Phantom Toast v1.2.3

Fixes the old launcher saying that the game version isn't supported, and not starting, after Steam updated the original game to 1.0.3 (build 27430232).

- Builds 27229662 and 27263398 are still supported. Still protocol 20, and it plays the same as v1.2.2.
- A compatibility preview on the original 1.0.3 ran one isolated host and 3 simulated seats on one PC through a 10-round Fast match, and all four seats settled the same. Steam multiplayer between different locations hasn't been tested yet.

**If your old version won't start, download PhantomToast-Native-1.2.3.zip by hand**, extract all of it to a new folder and run together.exe. Keep your old folder, because a manual install doesn't move data from older versions. If you can still reach the main menu, click "Check Updates". You only need the ZIP to install by hand.

## Phantom Toast v1.2.2

Supports the original Steam game on 64-bit Windows, 2–4 players, protocol 20. Everyone at the table should update together.

- Added custom nicknames to the main menu, up to 16 characters. Saving it empty brings back your Steam name. Fixed typing room names in several languages.
- After an elimination is revealed, the intoxication panel shows blood, and spectators' hands are emptied. Votes to skip card animations only count players still in: 3, 2 and 1 votes with four, three and two players.
- Femme's Blessing lowers the max by the difference in ABV drunk, up to 13. Pukey Kiss passes intoxication along in the order played.
- Double-Fist gives an extra Check at settlement and a chance of a Demon's Liver Lv.1. Check's chance to see another glass is now 0%, 20%, 40% or 60%.
- Halved the weight of the Cursed Souls as a group, and Fast Mode only has I. The update window now matches the game's dialogs.

If you have v1.2.1, click "Check Updates" in the main menu. To install by hand, download PhantomToast-Native-1.2.2.zip, extract all of it to a new folder and run together.exe. Keep your old folder, because a manual install doesn't move data from older versions.

Known issue: in one four-seat Fast test on a single PC, the host quit early in round 8. The cause isn't known yet.

## 1.2.1 · 2026-12-16

**Protocol 20. Everyone at the table should update together.** If you have v1.0.11, download the ZIP by hand first, extract all of it to a new folder, then run `together.exe`. You need 64-bit Windows and the original game installed from Steam.

[Quark Drive download](https://pan.quark.cn/s/98ebfd21b834)

### From v1.0.11 to v1.2.1

- Added the Refereed Hall and the Casual Hall. The server runs matches in the Refereed Hall. The Casual Hall has casual and private rooms. You can use Quick Match in the current hall, or join a private room with its code.
- You can explore the waiting tavern, talk to Femme and have a drink with her. She leaves after the table's 4th glass, and only the first player accepted each time can enter her room. Visits are counted for each player, and the 3rd one triggers "Drunk on You" (为你沉醉).
- You can import custom characters from the title screen and use images or short clips in the Casual Hall. Media is stored on your PC, and others need to import the same set to see it.
- **Turns are now 80 seconds instead of 60**, starting when the glasses land. Cards and glasses share the time. The last 10 seconds are red, and glasses are chosen for you when time runs out.
- Bell of Confusion no longer blocks cards. Each Breakthrough removes one glass you must choose. After using it you can only play more of them or choose your remaining glasses. At zero the turn passes on or the round settles.
- Deception details show the marked player's name, with a mark over their head. Esc can go back or cancel. Fixed the cursor and view after having a drink.

### How to check for updates

Click "Check Updates" under "Import Character" at the top right of the title screen. The game doesn't check when it starts. If GitHub doesn't respond for 5 minutes or the update fails, use the Quark link in the release notes to download by hand. If the first check can't connect and nothing is cached, try again.

To install by hand you only need the ZIP. `.zip.sig` is the signature the launcher uses to verify update packages. If you installed an early preview with the same version number, replace it by hand with the 80-second version from this page.

ZIP SHA-256 `6024471D9A49425E6A26AE411DB208F068BC48CEBE2F3FC4ADDD55D11129AF83`

## 1.0.11 · 2026-12-14

**The multiplayer protocol is now 18, so everyone at the table must update together.** Extract the new package to a new folder and start it with `together.exe`. Normal and Fast Guest Mode for 2–4 players are available. Femme 1v1 isn't open yet.

- From the main menu you can create or join rooms, choose a character, copy the room code and invite Steam friends. Friends should first open the title screen in the same version, then accept. While the host is online, a Steam player who drops out keeps their seat for 180 seconds by default, and can reconnect with the same account and room code. The room closes if the host leaves.
- The remaining glasses are shuffled before each player chooses, and Check results follow their glass. After the glasses land, cards and glasses share 60 seconds. The last 10 turn red, and when time runs out enough valid glasses are chosen at random.
- Adjusted the intoxication panel, its numbers, the drink menu on its back and the liquid colors. Nicknames follow the characters' heads. Added Femme's actions, voice and knockout scenes, and eliminated players keep an idle animation. Improved the Deception confirmation and Check transitions.
- Bell of Confusion rolls for each later player, with a 30%, 40%, 55% or 70% chance to hit. Doping gives a Demon's Liver for each glass drunk. Hangover turns one random card into Bad Buzz Lv.1.
- Added Ban, which stops the whole table from playing one card type this round, including new copies. Resetting Shot only replaces itself, and gives 0, 1, 2 or 3 extra Checks. Pukey Kiss now needs the max minus 8, 6, 4 or 2, and leaves only 2, 3, 4 or 5 Checks after settlement.
- Tested locally on build 27263398 with four seats over LAN and automated tests. Real Steam invites between locations, reconnecting, and two crashes reported by players still need testing.

## 1.0.10 · 2026-12-13

- After a knockout, the intoxication panel, Deception bar, original lines and hints sway with the dizziness. During the short blackout, the match and lines fade out together, but the wooden frame and "Leave Match" stay clear.
- An isolated four-seat LAN test in the real game on build 27263398 confirmed the dizziness, blackout and recovery for the player who was knocked out, and the blackout for the others.
- Normal rounds in Guest Mode still draw Deceptions independently at random, and they can repeat. Still protocol 17.

## 1.0.9 · 2026-12-13

- Changed how Unreal widgets are located and validated when Deception marks update, to reduce crashes in the first settlement of two-player Fast matches.
- A LAN test with two windows on one PC on build 27263398 finished five rounds and entered the sixth. It confirmed that marks follow the marked seat and clear at settlement. The crash didn't happen in this test.
- The multiplayer protocol is 17. The package starts with `together.exe`. Steam multiplayer between two accounts in different locations still needs testing.
