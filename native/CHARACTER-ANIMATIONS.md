# Multiplayer character animations

## Development build, protocol 20: player imports

Click "Import Character" under "Multiplayer" on the title screen. Add media for Idle, Cheers, Normal Drink, Strong Drink, Knocked Out, Overkill and Eliminated, at least one file each. Enter a name of 1–16 characters and click "Save Character". Back in a Casual Hall tavern, pick the character under "Choose Character", where it is shown by its idle image or the first frame of its idle clip.

- Supports PNG, JPG, JPEG, BMP and H.264 MP4. Files can be up to 128 MiB, and clips must be longer than 0 and at most 6 seconds. You can select up to 16 files at a time, and each state holds up to 32 after duplicates are removed. Each trigger plays a random file from its group and keeps that choice for the whole action. This doesn't use the match's random numbers.
- Still images use the length of Femme's matching clip, which is timed in the background. Idle and Eliminated images stay on screen, and looping clips replay. Imported characters appear at the table. You still see yourself in first person.
- Saving only writes to `Characters` in this PC's multiplayer data folder. Preview PNGs and clips are stored by the SHA-256 of their content. `roles.txt` stores names, media groups, lengths and display bounds. Each of the seven groups is sorted and deduplicated to make a 24-character ID, so renaming or reordering files within a group doesn't change it. Character names and local file paths aren't sent. A re-encoded clip that looks the same can still have a different fingerprint.
- Guest and Drunkard rooms over Steam P2P in the Casual Hall sync each seat's selected character, including one remembered from last time. The host passes on media between other players. Stills are sent as the locally converted PNG, animations as the full original MP4, which may contain audio and metadata. Only use media you are willing to share. The Refereed Hall, LAN, cloud relays and Femme Mode's fixed characters don't send media.
- Protocol 20's ART1 extension makes the character ID from the original hashes of the seven groups. It only answers seated players who ask for the current character. Chunks are up to 12 KiB with a window of 8. A set can send up to 128 MiB after duplicates are removed. Receiving a set and making its previews is capped at 256 MiB, and each room at 512 MiB and 32 downloads. A transfer stops after 45 seconds without a response. If a transfer isn't finished, isn't supported by an older version or fails verification, a locally installed character with the same ID is used, or Femme if there isn't one.
- Received media is verified in its own temporary folder, and the preview PNG, length and display bounds are rebuilt in the background. It is only shown at this room's table, is removed after you leave once nothing uses it, and isn't added to the character list. If the process crashes, some cache may be left behind.
- Green screens are detected on import, and the previews of images and first frames get a transparent background. Green-screen clips reuse the original `MI_Fam_Movie → BaseM_ChromaKey → Chroma_Key_Alpha`. Besides the first frame, up to four more are sampled across the clip and their foreground bounds are combined, so the whole clip uses one scale and shakes less. Complex backgrounds and extreme framing still need checking one by one.

[File picker and decoding](net/character_files.cpp) · [Character library](Mods/PhantomToastNative/Scripts/character_library.lua) · [Character previews](Mods/PhantomToastNative/Scripts/portraits.lua) · [Portrait sizes](Mods/PhantomToastNative/Scripts/world_portraits.lua) · [Character library tests](net/test-character-library.lua)

## Development build, protocol 20: waiting tavern

[bar_scene.lua](Mods/PhantomToastNative/Scripts/bar_scene.lua) picks one of the original seven Paper2D souls by host name and seat, facing the local player. They are scaled evenly to 2/3 of the original art, 66.12 wide, and hover around the player's Z plus 34 with an amplitude of 6. Names use a screen-space widget that follows the actual movement and cancels out the soul's bobbing each frame. The fallback projection uses the same fixed relative height. Names at the table are drawn below the dice window.

## Developer registration (kept from v1.0.11, protocol 18)

This is for characters registered with the program. Players importing their own don't need to edit scripts. The room syncs the character ID, and each PC reads its own files. Players always see themselves in first person.

### Adding a character

Register it once in [character_animations.lua](Mods/PhantomToastNative/Scripts/character_animations.lua) before the module returns, for example `characters.registerFiles("guest01", "New Guest")`. An ID starts with a lowercase English letter, followed by lowercase letters or digits, up to 24 characters in total. `fam` is reserved for the original character. You can use an existing still portrait's ID to add animations to it. For new IDs, every PC must use the same registry.

In the multiplayer user data folder, put the preview image for the picker at `Portraits\guest01.png` and the seven clips in `Portraits\guest01\`. The player uses the original character plane and chroma key material. Keep the character's base position and canvas consistent, and make looping clips join up. Transparent edges, proportions and eye line still need to be checked with real character files.

| File | Trigger | Playback |
| --- | --- | --- |
| idle.mp4 | Present, not eliminated, no other action | Loops |
| cheer.mp4 | Actually drank at least one glass at settlement | Once per settlement |
| drink.mp4 | This glass settled below 5° | Once per glass |
| strong.mp4 | This glass settled at 5° or more | Once per glass |
| drunk.mp4 | Knocked out, less than 10 over the max | Once |
| overkill.mp4 | 10 or more over the max | Once, instead of the normal knockout |
| eliminated.mp4 | No lives left, after earlier actions finish | Loops across rounds until the match ends or the player leaves |

Each settlement shows up to two glasses. You can also use `characters.register(id, name, paths)` with the seven keys above (without file extensions). Each value is the name of an MP4 in the character's folder, or a `/Game/…` MediaSource package path in the installed game. The registry rejects missing states, extra actions, duplicate IDs, network addresses and directory traversal. If loading fails, the still image is kept where available. Old PNGs that aren't registered look as before and borrow the original animations for Knocked Out, Overkill and Eliminated. New characters don't use Femme's voice, Deception proposals, expressions or victory clips.

An isolated four-player test in the real game used a test ID with clips from the installed game, and confirmed that they play independently next to the original character. Missing slots, invalid paths, switching between normal and strong drinks, the eliminated loop and more are covered by [automated tests](net/test-original-scene.lua). Separate MP4 files still need to be tested with a finished new character.

## Femme

[Selection tables and audio](Mods/PhantomToastNative/Scripts/fam_animations.lua) · [Seat playback](Mods/PhantomToastNative/Scripts/original_scene.lua)

Femme keeps her own selector. The original CT_MovieSource_Fam_V3 picks actions by stage, intoxication and whether the round is a multiple of ten. Guest Mode has no story stage, so multiplayer uses the loop table of stage five. These are the usual multiplayer triggers. Cheers and drinks use the value before drinking, and drink reactions use the value after settlement.

| Round and intoxication | Idle | Propose / confirm | Cheers | Normal / strong | Normal / strong reaction |
| --- | --- | --- | --- | --- | --- |
| Not a multiple of ten, 0–18 | I01 | S01 / Y01 | C01 | D02 / D03 | R04 / R01 |
| Not a multiple of ten, 19–35 | I03 | S01 / Y01 | C01 | D02 / D03 | R04 / R01 |
| Not a multiple of ten, 36–54 | I19 | S02 / Y02 | C03 | D06 / D07 | R05 / R02 |
| Not a multiple of ten, ≥ 55 | I18 | S03 / Y03 | C03 | D06 / D07 | R06 / R03 |
| Multiple of ten, 0–35 | I21 | I23 / I24 | C04 | D04 / D05 | R06 / I25 |
| Multiple of ten, ≥ 36 | I20 | I23 / I24 | C04 | D04 / D05 | R06 / I25 |

- I26 is no longer played anywhere. The normal drink reaction in rounds that are multiples of ten is now R06. I25 for strong drinks in those rounds plays only once. Knockouts take priority over drink reactions. After P04 or P06, an eliminated player loops I25. A winner with lives left plays W01.
- The first explanation of a Deception triggers the proposal, and accepting it triggers the confirmation. Every visible Femme who is present and not eliminated responds together. Reading the help again or resuming a confirmed round doesn't replay it. Normal rounds use category page turns, and two Deceptions can be combined. If the assets aren't available, T01 is tried.
- `original.playFamEvent(scene, seat, event)` sends a Femme-only action to a visible character. It supports the original match event names, such as `Bow`, `Shuffle`, `Cheers.1frame`, `Idle.Blink`, `Puke`, `FinalCheers`, `FinalDrink`, `FinalResult` and `Win.A`. The seat only chooses who plays it. Nothing is forced to play without a matching story event. The glass shuffle on the table is driven separately by the original glass paths.
- Voice is separate from the clips. Following the original drinking script, D02, D03, D06, D07, D04 and D05 trigger at 1.8, 2.2, 2.6, 2.6, 3.2 and 3.4 seconds. Voices within a group rotate by round and glass. Seats share one sound for each proposal, cheers, glass and knockout, played by the first valid action to reach its trigger. Skipping past settlements, leaving and closing clean up their playback without blocking settlement. The creation of audio components and trigger logs were checked in the real game, but sound and mixing weren't reviewed.
