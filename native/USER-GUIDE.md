# User Guide: PUKEY GODDESS SHOT TRICK Phantom Toast multiplayer mod v2.0.0

Multiplayer mod by 碳十一 (Carbon-11). Unofficial English translation.

**Everyone at the table should use 2.0.0.** This version uses multiplayer protocol 20 and can't play with 1.0.11 (protocol 18). The package only contains the multiplayer mod. You need the original game from Steam.

## Installing and starting

1. Install the original game from Steam on a Windows PC and stay signed in to Steam. Builds 27229662, 27263398 and 27430232 (original 1.0.3) are supported.
2. Extract the whole ZIP to a new folder and keep your old version and saves. `together.exe`, `Check for Updates.exe`, `UE4SS_v4.0.0.zip` and `Mods` must stay side by side. Don't extract the UE4SS archive inside.
3. Run `together.exe`. If it asks for the game folder, choose the original game's Steam install folder. The first start prepares a separate copy of about 1.2 GB.
4. Check that the top left of the title screen says 2.0.0, then click "Multiplayer" at the top right. When you create a room, scroll the list on the right to choose a mode. Guest and Drunkard Mode support 2–4 players, with 3 lives each in Normal and 1 in Fast. In Drunkard Mode a random player goes first and turns go clockwise. The drink menu is on the back of the score board, but it doesn't show which glass is which. Every third normal round adds a glass, with an equal chance of a 9 ABV drink or Water. There are no dice, souls, Deceptions or cards.
5. Femme Mode needs both players on v2.0.0.
   - **Room:** Go to Multiplayer → Casual Hall → Create Room, scroll down to "Femme Mode", choose the host's role, then "Public Room" or "Private Room". Public rooms can be joined from the Casual Hall list, private rooms by invite or room code. This mode doesn't support the Refereed Hall, cloud relay or Quick Match.
   - **Roles:** While waiting, press Esc and choose "Switch to Guest" or "Switch to Femme" where "Choose Character" normally is. Either player can swap both roles. Coins stay with the player.
   - **Coins:** Both players start at 0 with separate balances. Each gets the full drink menu reward, plus 1 coin per ABV point they drink. Water doesn't count.
   - **Guest:** One life. Chooses glasses first each round. Picks three of five souls at the start, then one of three after every three alcoholic glasses (Water doesn't count). Each soul can be chosen once, whatever its rank. With fewer than three left, you choose from what remains.
   - **Femme:** One life. Picks a Deception after every three glasses. The number of cards in the Guest's hand is shown at the bottom left. After Limit or Ban takes effect, click an active card in the Guest's hand and confirm, then choose the drink menu. Limit allows only that card type, Ban blocks only that type.
   - **Refreshing:** Femme can refresh the whole set of options as often as she can pay: 100 coins for Deceptions, 50 for drink menus. The Guest pays the listed price to refresh a Deception, or 50 coins for a drink menu. Only the chosen option is replaced, and Femme chooses again. A Cursed Soul swap costs 100 coins. Double and Triple raise only the Guest's costs, and buttons show the actual price.

## Chat and emotes

Chat works in the Refereed Hall and the Casual Hall. Everyone, including the host, should update to 2.0.0. The 12 emotes are included, so you don't need the digital artbook. The keyboard isn't used for chat during the original story scenes, the pause menu or drinks with Femme.

- Press T or Enter to open chat while exploring the 3D tavern or during a match. Enter sends and Esc closes. In a match you can also click the bottom left. While typing, keys go to the text, but the mouse still works. Chat doesn't pause the turn timer.
- Messages can have up to 60 characters. The window shows 5 lines, and you can scroll with the mouse over it. When chat is closed, new messages from others appear at the middle left for 6 seconds. The last 100 messages are kept only for this room, and are cleared when you leave.
- Names in chat use the intoxication bar colors. In two-player matches you are mint green and your opponent is pink. With three or four players, seats are mint green, pink, gold and light blue in order.
- Click the smiley next to Send to pick a chat emote from two pages. Hold E for about 0.32 seconds to open the emote wheel, then move the mouse and release E, or click a slice. Turn the page with the arrows in the middle or A / D. Esc cancels. A short press of E still interacts as usual while exploring.
- Emotes over your head have no text or frame. In first person, your own appear at the bottom right. Animated emotes on page one play once, and Victory plays three times. The still images on page two show for 1.5 seconds. Wait a moment if you send them too quickly.

## Nickname and elimination mark

Choose "Set Nickname" in the main menu and enter up to 16 characters. Saving it empty goes back to your Steam name. When a player is eliminated, their intoxication panel shows blood until the next match.

## Checking for updates

**This translation has no update channel of its own.** The update tools look at the original mod's GitHub releases, so an update installs the original Chinese version, not this English one.

**If the game won't start after a Steam update**, run `Check for Updates.exe`, next to `together.exe` in the mod folder. You don't need to start the game or choose the Steam folder. If a compatible release is found, click "Update and Start". If it says "No New Version", wait for a mod release that supports the current Steam version.

The launcher doesn't check for updates on its own. Click "Check Updates" under "Import Character" at the top right of the title screen. A separate window checks the latest GitHub release. If there is a new version, keep that window open, close the game normally, then click "Update and Start". You can close the window at any time and keep playing your current version.

If GitHub doesn't respond for 5 minutes or the update fails, the window shows the Quark Drive link from the release notes. If no new link can be read, it shows the last saved one, so check the file version. If there is no link, click "Retry" or open the GitHub release page. Files from Quark Drive must be installed by hand.

## Choosing a hall

| Hall | Rooms and how to join | Who runs the match |
| --- | --- | --- |
| Refereed Hall | Public rooms, from the list or Quick Match | The server. The host only sees their own hand |
| Casual Hall | Casual rooms, from the list or Quick Match | The host |
| Casual Hall | Femme Mode public rooms, two players, from the list | The host, over direct Steam. Not used by Quick Match |
| Casual Hall | Private rooms, by invite or room code, not listed | The host |

Rooms you can join are listed first. Public and casual rooms that have started appear below them as "In Game". You can't click them and Quick Match skips them. Seats aren't refilled during a match, even if someone leaves, but the original players can still reconnect. When a room returns to the tavern with a free seat, it shows "Join" again after a refresh. For direct Steam casual rooms, the host also needs this version to stay listed during a match.

### Quick Match

- "Quick Match" first tries quick rooms in the current hall, then other rooms you can join (including Drunkard Mode but not Femme Mode). If there is no space, it creates a temporary quick room in Normal Mode. You can also click a quick room in the list.
- Everyone in a quick room waits in the lobby. When a second player joins, everyone sees "Match Found". "Start 1/3", for example, means 1 of 3 players is ready. The match starts when all 2–3 players agree, or at 4 players.
- While waiting, click "Leave Room" or press Esc to leave. Your vote is removed, and votes are cleared when only one player is left. A quick room closes if its host leaves while waiting. Standard rooms still wait in the 3D tavern, and the host starts the match.

Femme Mode in the Casual Hall only works over direct Steam. Other modes try Steam first, then a cloud relay if the room can't be created. The relay can read room messages. Private relay rooms are joined by room code.

## Tavern and characters

- In the tavern you can see the other players move, with their names. When everyone is ready, the host clicks "Start Match".
- When you talk to Femme, the cursor appears and the view locks while there are buttons to use. After a drink and the closing lines you return to where you were, and can walk and look around at once. Talk to Femme again for another drink. Press Esc to leave early, or to open the game menu while exploring.
- In the waiting tavern, Femme's max is fixed at 4. Only one player can drink with her at a time, and she leaves after the room's 4th glass. Your own drinking isn't limited, and match rules don't change.
- After she leaves, anyone can go to her door and use the interaction key on screen to ask to enter, even if they didn't drink with her. Only one player gets in each time: the first valid request received by the Refereed Hall server or the Casual Hall host. Everyone else can keep exploring.
- Visits to her room are counted for each player. After your first two you can return to the bar and talk to her again. Everyone can ask again the next time she leaves.
- The 3rd time the same player enters her room in one multiplayer room, the "Drunk on You" (为你沉醉) ending plays. That player then leaves the room automatically. If it is a guest, the others can keep playing. If it is the host, the room closes. Everyone should use the same version.
- The default character is Femme. Use "Import Character" on the title screen to add media for all seven states. It supports PNG, JPG, BMP, and H.264 MP4 up to 6 seconds. After saving, switch under "Choose Character" in a Casual Hall tavern.
- Guest and Drunkard rooms over Steam P2P in the Casual Hall automatically send all seven sets of media for your selected character, including one remembered from last time, to everyone at the table. The host passes them on to other players. Only use media you are willing to share. Clips are sent as the original MP4 file. Others don't need to import anything, and received media isn't added to their library.
- Femme is shown while media is loading or if it fails verification. Older versions without sharing, and cloud relays, still need the same media installed on each PC. The Refereed Hall and Femme Mode use fixed portraits.

## During a match

- In the soul choice at the start, the Cursed Souls as a group appear about 6.93% of the time. In Normal Mode I, II and III are about 2.31% each. In Fast Mode only I appears. Their max bonuses and free swap haven't changed.
- When creating a room, type a name of 1–20 characters. You can mix languages and numbers, but not line breaks or angle brackets.
- Femme's Blessing lowers your max by the difference in total ABV between the marked player and other players who drank, up to 13. There is no loss if you drank the same, more, or nothing.
- Skippable card animations need votes from all but one of the players still competing: 3, 2 or 1 votes with four, three or two players. Spectators don't vote, and eliminated players have an empty hand. Cards played by others appear to the right of their name.
- Pukey Kiss passes on your change from drinking this round plus anything passed to you, in the order played, once per card. Say A drinks 9 ABV and B drinks 5. If A kisses B first, A gains 0 and B gains 14. If B then kisses A, A gains 14 and B gains 0. If B kisses C instead, who drank 1, then A and B gain 0 and C gains 15. Drink stats and card draws still use the glasses each player drank.
- Double-Fist gives an extra Check at settlement, and a 0%, 10%, 20% or 30% chance of a Demon's Liver Lv.1. Check's chance to see another glass is 0%, 20%, 40% or 60%.
- Demon's Liver only reduces the intoxication gained from each glass, down to 0. Plain Water still lowers intoxication by 3, down to 0.
- In Guest Mode you roll, then choose a soul or skip, and the highest roller picks the direction. In Drunkard Mode a random player goes first, then the next player clockwise each normal round. Each turn is 80 seconds in both modes. Click a glass to select or cancel it. Only "SHOWDOWN" submits it. To target a player, move the mouse to their portrait and click.
- In Guest Mode, click the question mark next to the Deception at the top left for details. If a player is marked, their name is on the last line. The icon follows the name over their head. If you are the target, or their head is off screen, the name and icon move above the Deception bar.
- Esc first goes back one step: it closes Deception details or the status page, cancels a swap or card, or clears glasses you haven't submitted. If there is nothing to cancel, it opens or closes the match menu. On the final results, Esc works like "OK". Leaving a match in progress still needs to be confirmed in the menu.
- Click "View Status" to see the score board. The drink menu can only be turned over in Guest Mode. After the results, the host can return to the same room.

See also the [multiplayer rules](MULTIPLAYER-RULES.md) and the [comparison of Deceptions and cards](EFFECTS-COMPARISON.html).

## Local files

The mod runs from `%LOCALAPPDATA%\PhantomToastNative\Versions\2.0.0`. The multiplayer save path is in `ModSavePath.txt` in that folder, and imported media is in `Characters`. After a manual install, data from older versions stays in its original folder. If it won't start, see `LauncherError.txt` and `NativeMod.log`.

The licenses for UE4SS, Lua and QuickJS are in the `Licenses` folder.
