@echo off
setlocal
cd /d "%~dp0"
if "%~1"=="" (
  echo Pass the absolute location of vcvars64.bat.
  exit /b 2
)
call "%~1"
if errorlevel 1 exit /b 1
if not exist "obj" mkdir "obj"
if not defined CARGO_TARGET_DIR set "CARGO_TARGET_DIR=%~dp0..\.sandbox\rust-dev\target"
set "RUSTFLAGS=-C target-feature=+crt-static"
set "CARGO_PROFILE_RELEASE_OPT_LEVEL=s"
cargo build --locked --release --manifest-path ..\cloud\Cargo.toml -p jiugui-wire
if errorlevel 1 exit /b 1
set "LUA=lua-5.4.8\src"
if not exist "%LUA%\lua.h" exit /b 2
set "QJS=deps\quickjs-0.18.0"
if not exist "%QJS%\quickjs.h" exit /b 2
cl /nologo /std:c11 /utf-8 /O1 /GL /Gy /Gw /MT /D_GNU_SOURCE /D_CRT_SECURE_NO_WARNINGS /D_WIN32_WINNT=0x0601 /I"%QJS%" /Foobj\ /c "%QJS%\dtoa.c" "%QJS%\libregexp.c" "%QJS%\libunicode.c" "%QJS%\quickjs.c"
if errorlevel 1 exit /b 1
set "CORE="
for %%f in ("%LUA%\l*.c") do call :add "%%f"
cl /nologo /std:c++17 /utf-8 /W3 /O1 /GL /Gy /Gw /MT /Foobj\ /EHsc /I"%LUA%" /c steam_invite.cpp character_files.cpp
if errorlevel 1 exit /b 1
cl /nologo /std:c11 /utf-8 /W3 /O1 /GL /Gy /Gw /MT /LD /I"%LUA%" /I"%QJS%" /Foobj\ phantomnet.c directory.c relay.c match_runtime.c steam_transport.c %CORE% obj\steam_invite.obj obj\character_files.obj obj\dtoa.obj obj\libregexp.obj obj\libunicode.obj obj\quickjs.obj "%CARGO_TARGET_DIR%\release\jiugui_wire.lib" synchronization.lib crypt32.lib ntdll.lib userenv.lib advapi32.lib kernel32.lib winhttp.lib bcrypt.lib ws2_32.lib user32.lib comctl32.lib /link /LTCG /OPT:REF /OPT:ICF /OUT:obj\phantomnet.dll
if errorlevel 1 exit /b 1
cl /nologo /std:c11 /O2 /MT /I"%LUA%" /Foobj\ "%LUA%\lua.c" %CORE% /link /OUT:obj\lua.exe
exit /b %ERRORLEVEL%

:add
if /I "%~nx1"=="lua.c" exit /b 0
if /I "%~nx1"=="luac.c" exit /b 0
set CORE=%CORE% "%~1"
exit /b 0
