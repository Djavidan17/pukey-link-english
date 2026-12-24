# 构建与测试

需要 Windows x64、Node.js 24、Rust 稳定版（MSVC x64 工具链，含 Cargo）、Visual Studio C++ x64 工具链以及 Windows 上的 .NET Framework C# 编译器。游戏本体用于实机运行验证。

## 准备依赖

- 将 [Lua 5.4.8](https://www.lua.org/ftp/) 解压到 `native/net/lua-5.4.8`，确认 `src/lua.h` 存在。
- 将 [QuickJS-NG 0.18.0](https://github.com/quickjs-ng/quickjs/releases/tag/v0.18.0) 的源码解压到 `native/net/deps/quickjs-0.18.0`，确认 `quickjs.h` 存在。
- 从 [UE4SS v4.0.0](https://github.com/UE4SS-RE/RE-UE4SS/releases/tag/v4.0.0) 下载正式版 `UE4SS_v4.0.0.zip` 到 `native/`。启动器会校验该文件，预期 SHA-256 为 `251ad0d1381a241750e036f5918cbf2b5d7ec58ebc608cb2dd09d459d0c81e45`。

## 构建

在源码目录用 PowerShell 运行，将下面的 `vcvars64.bat` 路径换成你本机安装的实际位置。网络模块和启动器均为 x64。

```powershell
node native/net/make-match.mjs
.\native\net\build.cmd 'C:\path\to\VC\Auxiliary\Build\vcvars64.bat'
if ($LASTEXITCODE -ne 0) { throw '网络模块构建失败' }

Copy-Item -LiteralPath native\net\obj\phantomnet.dll -Destination native\Mods\PhantomToastNative\Scripts
& .\native\launcher\Build-Package.ps1
```

构建脚本会先编译 Rust 通信库和 C/C++ 网络模块。打包时，脚本编译完整启动器，按清单收集客户端、图标、使用说明和许可，逐项核对后写入 `output/版本包/预览版/PUKEY GODDESS SHOT TRICK Phantom Toast v2.0.0.zip`。同名文件存在时可通过 `-Destination` 指定新目录。完整解压后运行 `together.exe`。

聊天输入由 native/net/chat_input.h 和 phantomnet.c 一起编译，运行时使用随源码提供的 chat_art 贴图和帧时长表。

本仓库包含 Windows 客户端和共享通信库。公开版的 `make-match.mjs --check` 校验客户端规则、图鉴和说明书，维护者另在完整开发目录核对裁度局的 Rust 规则。裁度局由线上服务提供。自行编译的 ZIP 可手动安装。启动器只接受通过内置公钥验证的正式更新包。

## 回归测试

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
```

在已载入 x64 编译工具的开发者命令提示符中，可单独验证 Steam 邀请回调。此项无需启动 Steam。

```bat
cd native\net
cl /nologo /std:c++17 /utf-8 /O2 /MT /Foobj\ test-steam-invite.cpp steam_invite.cpp /link /OUT:obj\test-steam-invite.exe
obj\test-steam-invite.exe
```


后续版本的 ZIP 和签名文件统一使用 PUKEY GODDESS SHOT TRICK Phantom Toast v<版本>.zip 与同名 .zip.sig。
