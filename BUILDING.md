# 构建与测试

需要 Windows x64、Node.js 22 或更高版本、Visual Studio C++ x64 工具链以及 Windows 上的 .NET Framework C# 编译器。游戏本体用于实机运行验证。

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

$out = Join-Path $PWD 'dist\PhantomToast-Native-1.0.11'
$scripts = Join-Path $out 'Mods\PhantomToastNative\Scripts'
New-Item -ItemType Directory -Path $scripts -Force | Out-Null
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
& $csc /nologo /target:winexe /platform:x64 /optimize+ /reference:System.IO.Compression.dll /reference:System.IO.Compression.FileSystem.dll "/out:$out\together.exe" native\launcher\Program.cs native\launcher\SaveIsolation.cs
if ($LASTEXITCODE -ne 0) { throw '启动器构建失败' }

Copy-Item -Path native\Mods\PhantomToastNative\Scripts\*.lua,native\Mods\PhantomToastNative\Scripts\*.js,native\Mods\PhantomToastNative\Scripts\*.png -Destination $scripts
Copy-Item -LiteralPath native\net\obj\phantomnet.dll -Destination $scripts
Copy-Item -LiteralPath native\UE4SS_v4.0.0.zip,native\使用方法.md,native\联机玩法规则.md,native\联机梵诡与酒诡效果对照.html -Destination $out
Copy-Item -LiteralPath Licenses -Destination $out -Recurse
```

将 `dist/PhantomToast-Native-1.0.11` 内的文件压成 ZIP，使 `together.exe`、`Mods` 和 `UE4SS_v4.0.0.zip` 位于压缩包根目录。用已安装的 Steam 原版游戏测试。

## 回归测试

```powershell
node --test --test-isolation=none test/engine.test.mjs
$scripts = (Resolve-Path -LiteralPath native\Mods\PhantomToastNative\Scripts).Path.Replace('\', '/')
$dll = (Resolve-Path -LiteralPath native\net\obj\phantomnet.dll).Path.Replace('\', '/')
$lua = '.\native\net\obj\lua.exe'

& $lua native/net/test.lua $dll "$scripts/rooms.lua" "$scripts/match-rules.js"
& $lua native/net/test-match.lua $dll "$scripts/rooms.lua" "$scripts/match-rules.js"
& $lua native/net/test-steam-rooms.lua $dll $scripts "$scripts/match-rules.js"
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
