[CmdletBinding()]
param([string]$Destination=(Join-Path $PSScriptRoot '..\.sandbox\launcher-build'), [switch]$WithTests, [switch]$Development)
$ErrorActionPreference='Stop'
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$files = (Get-ChildItem -LiteralPath $PSScriptRoot -File -Filter '*.cs').FullName
$flags = @('/nologo','/platform:x64','/optimize+','/codepage:65001','/reference:System.IO.Compression.dll',
    '/reference:System.IO.Compression.FileSystem.dll','/reference:System.Runtime.Serialization.dll',
    '/reference:System.Drawing.dll','/reference:System.Windows.Forms.dll')
if ($Development) {
    $flags += "/define:JIUGUI_DEVELOPMENT"
    if (!$PSBoundParameters.ContainsKey('Destination')) {
        $Destination = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..\..')).Path
        $flags += "/define:JIUGUI_PROJECT_ROOT"
    }
}
New-Item -ItemType Directory -Path $Destination -Force | Out-Null
& $csc @flags /target:winexe /main:PhantomToast.Native.Program "/out:$Destination\together.exe" @files
if ($LASTEXITCODE -ne 0) { throw 'Launcher build failed.' }
& $csc @flags /target:winexe /main:PhantomToast.Native.StandaloneUpdater "/out:$Destination\Check for Updates.exe" @files
if ($LASTEXITCODE -ne 0) { throw 'Standalone updater build failed.' }
if ($WithTests) {
    & $csc @flags /target:exe /main:PhantomToast.Native.UpdaterTests "/out:$Destination\UpdaterTests.exe" @files (Join-Path $PSScriptRoot 'tests\UpdaterTests.cs')
    if ($LASTEXITCODE -ne 0) { throw 'Updater tests build failed.' }
}
