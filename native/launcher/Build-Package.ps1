[CmdletBinding()]
param([string]$Destination=(Join-Path $PSScriptRoot '..\..\output\packages\preview'))
$ErrorActionPreference='Stop'
$native=(Get-Item -LiteralPath (Join-Path $PSScriptRoot '..')).FullName
$node=Join-Path $native '..\runtime\node.exe'
if(!(Test-Path -LiteralPath $node -PathType Leaf)){$node=(Get-Command node.exe -CommandType Application -TotalCount 1).Source}
& $node (Join-Path $native 'net\make-match.mjs') --check
if($LASTEXITCODE -ne 0){throw 'Multiplayer rules and documentation check failed'}
$build=Join-Path $native ('.sandbox\package-'+[Guid]::NewGuid().ToString('N'))
& (Join-Path $PSScriptRoot 'Build-Launcher.ps1') -Destination $build
$exe=Get-Item -LiteralPath "$build\together.exe"
$updater=Get-Item -LiteralPath "$build\Check for Updates.exe"
$version=$exe.VersionInfo.ProductVersion
if ($updater.VersionInfo.ProductVersion -ne $version -or $updater.VersionInfo.FileVersion -ne "$version.0") {throw 'Invalid updater version'}
if ($version -notmatch '^\d+\.\d+\.\d+$' -or $exe.VersionInfo.FileVersion -ne "$version.0") {throw 'Invalid launcher version'}
Add-Type -AssemblyName System.IO.Compression.FileSystem
$output=(New-Item -ItemType Directory -Path $Destination -Force).FullName
$target=Join-Path $output "PUKEY GODDESS SHOT TRICK Phantom Toast v$version.zip"
if(Test-Path -LiteralPath $target){throw "Package already exists: $target"}

# The release is an explicit inventory. Never copy a profile, a game installation or a whole development tree.
$mod='Mods/PhantomToastNative'
$scripts="$mod/Scripts"
$modules=@(
    'bar_drink','bar_scene','chat','chat_ui','character_animations','character_library','cloud','directory','english','fam_animations',
    'glass_shuffle','lobby_ui','main','match_ui','meter_meshes','meter_state','original_scene','peer_portraits','portraits',
    'private_relay','rooms','seat_layout','status_icons','steam_rooms','tavern','text_fit','trick_catalog','world_light',
    'world_meter','world_portraits','world_table'
)
$assets=@('asta','bell','blood','decree','favor1','hammer','last')
$files=@(
    'UE4SS_v4.0.0.zip','USER-GUIDE.md','MULTIPLAYER-RULES.md','EFFECTS-COMPARISON.html',
    'Licenses/UE4SS-LICENSE','Licenses/QuickJS-LICENSE','Licenses/Lua-License-and-Readme.html',
    "$mod/enabled.txt","$scripts/match-rules.js","$scripts/phantomnet.dll","$scripts/title.png"
)
$files+=@(1..12 | ForEach-Object{"$scripts/chat_art/e$_.png"})
$files+=@('slice.png','selected.png','wine.png','smile.png','frames.lua' | ForEach-Object{"$scripts/chat_art/$_"})
$files+=@($modules|ForEach-Object{"$scripts/$_.lua"})
$files+=@($assets|ForEach-Object{"$scripts/status/$_.png"})
$paths=[ordered]@{'together.exe'=$exe.FullName;'Check for Updates.exe'=$updater.FullName}
foreach($rel in $files){
    $base=if($rel -like 'Licenses/*'){Split-Path -Parent $native}else{$native}
    $item=Get-Item -LiteralPath (Join-Path $base $rel)
    if(!$item.Length -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw "Invalid input: $rel"}
    $paths.Add($rel,$item.FullName)
}
$loader=(Get-FileHash -LiteralPath $paths['UE4SS_v4.0.0.zip']).Hash
if($loader -ne '251AD0D1381A241750E036F5918CBF2B5D7EC58EBC608CB2DD09D459D0C81E45'){throw 'Unexpected UE4SS hash'}
foreach($doc in $files.Where({$_ -match '\.(md|html)$' -and $_ -notlike 'Licenses/*'})){
    if(!(Select-String -LiteralPath $paths[$doc] -Encoding UTF8 -SimpleMatch $version -Quiet)){throw "Stale document: $doc"}
}
$temp=Join-Path $build 'candidate.zip'
$archive=[IO.Compression.ZipFile]::Open($temp,'Create')
try {
    foreach($rel in $paths.Keys) {
        [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive,$paths[$rel],$rel,'Optimal')
    }
} finally {$archive.Dispose()}
$archive=[IO.Compression.ZipFile]::OpenRead($temp)
try {
    if($archive.Entries.Count -ne $paths.Count){throw 'Unexpected file count'}
    foreach($rel in $paths.Keys){
        $stream=$archive.GetEntry($rel).Open()
        try {$hash=(Get-FileHash -InputStream $stream).Hash} finally {$stream.Dispose()}
        if ($hash -ne (Get-FileHash -LiteralPath $paths[$rel]).Hash){throw "Failed verification: $rel"}
    }
} finally {$archive.Dispose()}
[IO.File]::Move($temp,$target)
[pscustomobject]@{Package=$target;Version=$version;Files=$paths.Count;Bytes=(Get-Item $target).Length;SHA256=(Get-FileHash -LiteralPath $target).Hash}
