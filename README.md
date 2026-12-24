# PUKEY GODDESS SHOT TRICK Phantom Toast: multiplayer mod, English translation

An unofficial English translation of the Windows multiplayer mod for *Drunken Goddess Reflux*, made by 碳十一 (Carbon-11). The original Chinese project is [carbondioxidec3d2/pukey-link](https://github.com/carbondioxidec3d2/pukey-link).

The mod supports 2–4 players in Guest and Drunkard Mode, and a two-player Femme Mode in the Casual Hall. Guest and Drunkard rooms over Steam P2P in the Casual Hall automatically share the media of your selected custom character, including the original MP4 files. Only pick content you are willing to share.

## About this translation

- The menus, cards, rules, messages, launcher and documents are in English. The rules and the network protocol (20) are the same as in the original v2.0.0.
- The public server and hosts using the original mod send Chinese text. This version translates it on arrival, so you should be able to share a table with players on the original v2.0.0 (this still needs a real test). Player nicknames and room names chosen by players are left as they are. If you host, players on the original version see your card and rule text in English.
- Card, drink and soul names follow English guides for the original game, so they should match what you see in single-player.
- **There is no English release yet.** The release files of the original project are in Chinese. To play in English, sign in to GitHub and download the ZIP under Artifacts from the latest successful [Windows build](https://github.com/Djavidan17/pukey-link-english/actions/workflows/windows-build.yml), or build the package yourself with the [build guide](BUILDING.md).
- "Check Updates" and `Check for Updates.exe` still look at the original project's releases. Installing an update from there gives you the Chinese version.

## Installing

Extract the whole package to a new folder and run `together.exe`. **This is protocol 20, so everyone at the table should use v2.0.0.** You need Steam installed and signed in. The original game's builds 27229662, 27263398 and 27430232 (original 1.0.3) are supported. Choose "Multiplayer" in the main menu.

**Chat and emotes:** Press T or Enter while exploring the 3D tavern or during a match to open chat. Enter sends and Esc closes. Movement and the camera are locked while you type. Press Win + Space to switch the system input method and Ctrl + V to paste. Click the smiley next to Send for chat emotes. Hold E to open the emote wheel, pick one and release E to show it over your character's head. Press A / D to turn the page while the wheel is open. The 12 emotes are included.

**Room status:** You can click a green "Join". A gold "In Game" means the match has started, and no one can join even if there is a free seat. Private rooms stay hidden.

**Quick Match** tries quick rooms in the current hall first, and creates one if there is nothing to join. Players in a quick room wait in the lobby. The match starts when all 2–3 players agree, or at 4 players.

- [User guide](native/USER-GUIDE.md)
- [Multiplayer rules](native/MULTIPLAYER-RULES.md)
- [Comparison of Deceptions and cards](native/EFFECTS-COMPARISON.md)
- [Changelog](CHANGELOG.md)

## Development

`engine.mjs` and `rules.json` define the match. `native/launcher` is the C# launcher, `native/net` has the network module and regression tests, and `native/Mods` has the Lua interface and scene code that runs inside the original game. For tools, dependencies and packaging, see the [build guide](BUILDING.md).

`english.lua` translates text from the server and Chinese hosts. When you change a line in `engine.mjs` or `rules.json`, update its English side there too. `text_fit.lua` shrinks or wraps labels that don't fit the original layout.

For characters, see [character animations](native/CHARACTER-ANIMATIONS.md). Third-party licenses are in [Licenses](Licenses).
