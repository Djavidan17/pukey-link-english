# Building and testing

You need Windows x64, Node.js 24, stable Rust (MSVC x64 toolchain, with Cargo), the Visual Studio C++ x64 toolchain, and the .NET Framework C# compiler on Windows. The game itself is needed to test in the real client.

## Dependencies

- Extract [Lua 5.4.8](https://www.lua.org/ftp/) to `native/net/lua-5.4.8`, and check that `src/lua.h` exists.
- Extract the source of [QuickJS-NG 0.18.0](https://github.com/quickjs-ng/quickjs/releases/tag/v0.18.0) to `native/net/deps/quickjs-0.18.0`, and check that `quickjs.h` exists.
- Download the release file `UE4SS_v4.0.0.zip` from [UE4SS v4.0.0](https://github.com/UE4SS-RE/RE-UE4SS/releases/tag/v4.0.0) to `native/`. The launcher verifies it. The expected SHA-256 is `251ad0d1381a241750e036f5918cbf2b5d7ec58ebc608cb2dd09d459d0c81e45`.

## Building

Run this in PowerShell from the source folder. Replace the `vcvars64.bat` path with the one on your PC. The network module and launcher are both x64.

```powershell
node native/net/make-match.mjs
.\native\net\build.cmd 'C:\path\to\VC\Auxiliary\Build\vcvars64.bat'
if ($LASTEXITCODE -ne 0) { throw 'The network module failed to build' }

Copy-Item -LiteralPath native\net\obj\phantomnet.dll -Destination native\Mods\PhantomToastNative\Scripts
& .\native\launcher\Build-Package.ps1
```

The build script compiles the Rust wire library first, then the C/C++ network module. The packaging script compiles the launcher, collects the client, icons, documents and licenses from a list, checks each of them, and writes `output/packages/preview/PUKEY GODDESS SHOT TRICK Phantom Toast v2.0.0.zip`. If that file already exists, use `-Destination` to choose a new folder. Extract the whole ZIP and run `together.exe`.

Chat input is compiled from native/net/chat_input.h and phantomnet.c. At run time it uses the chat_art textures and frame timing table included in the source.

This repository has the Windows client and the shared wire library. The public `make-match.mjs --check` verifies the client's rules, card guide and documents. After you change the rules or their documents and review them, record it with `make-match.mjs --reviewed`. The original author checks the Refereed Hall's Rust rules separately in the full development folder. The Refereed Hall is an online service. A ZIP you build yourself can be installed by hand. The launcher only accepts official update packages verified with its built-in public key, and those are the original Chinese releases.

## Building on GitHub

The [Windows build workflow](.github/workflows/windows-build.yml) does all of this on a GitHub Windows machine. It downloads the dependencies, checks their hashes, builds the package and runs the regression tests. It runs for every pull request and every change to `main`, and you can start it by hand under Actions → Windows build → Run workflow. When it passes, the ZIP is under Artifacts on the run's page, for 30 days. In a fork, you may first have to enable workflows on the Actions tab.

## Regression tests

```powershell
node --test --test-isolation=none test/engine.test.mjs
$scripts = (Resolve-Path -LiteralPath native\Mods\PhantomToastNative\Scripts).Path.Replace('\', '/')
$dll = (Resolve-Path -LiteralPath native\net\obj\phantomnet.dll).Path.Replace('\', '/')
$lua = '.\native\net\obj\lua.exe'

& $lua native/net/test.lua $dll "$scripts/rooms.lua" "$scripts/match-rules.js"
& $lua native/net/test-match.lua $dll "$scripts/rooms.lua" "$scripts/match-rules.js"
& $lua native/net/test-steam-rooms.lua $dll $scripts "$scripts/match-rules.js"
& $lua native/net/test-lobby.lua $scripts
& $lua native/net/test-chat.lua $dll "$scripts/rooms.lua" "$scripts/match-rules.js"
& $lua native/net/test-lobby-ui.lua $scripts
& $lua native/net/test-quick-title.lua $scripts
& $lua native/net/test-table.lua "$scripts/match_ui.lua"
& $lua native/net/test-original-scene.lua "$scripts/original_scene.lua"
& $lua native/net/test-meter.lua "$scripts/meter_state.lua"
& $lua native/net/test-english.lua $scripts
& $lua native/net/test-character-library.lua $dll $scripts
& $lua native/net/test-shared-bar.lua $dll "$scripts/rooms.lua" "$scripts/match-rules.js"
& $lua native/net/test-bar-drink.lua $scripts
& $lua native/net/test-bar-scene.lua $scripts
& $lua native/net/test-bar-transitions.lua $scripts
```

You can test the Steam invite callback on its own in a developer command prompt with the x64 tools loaded. Steam doesn't need to be running.

```bat
cd native\net
cl /nologo /std:c++17 /utf-8 /O2 /MT /Foobj\ test-steam-invite.cpp steam_invite.cpp /link /OUT:obj\test-steam-invite.exe
obj\test-steam-invite.exe
```

Release ZIPs are named PUKEY GODDESS SHOT TRICK Phantom Toast v<version>.zip, with a signature file of the same name ending in .zip.sig.
