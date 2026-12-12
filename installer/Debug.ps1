#Requires -Version 5.1
[CmdletBinding()]
param([string]$GamePath, [string]$LoaderArchive, [switch]$NoShortcut)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$root = Join-Path $env:LOCALAPPDATA 'BuckshotRouletteVR-Debug'
$setup = Join-Path $PSScriptRoot 'setup'
$version = (Get-Content -LiteralPath (Join-Path $setup 'release.json') -Raw | ConvertFrom-Json).version
if ($version -notmatch '^\d+\.\d+\.\d+$') { throw 'Invalid version.' }
$stage = Join-Path $root "versions\$version"
& (Join-Path $setup 'Install.ps1') -GamePath $GamePath -Destination $root -LoaderArchive $LoaderArchive -NoShortcut
if (!$?) { throw 'Base installation failed.' }

$config = Join-Path $stage 'override.cfg'
$text = [IO.File]::ReadAllText($config)
$profile = 'config/custom_user_dir_name="BuckshotVR-Private-Review-XR"'
$text = $text.Replace('config/custom_user_dir_name="BuckshotRouletteVR"', $profile)
$offline = 'GlobalSteam="*res://tests/offline_steam.gd"'
if (!$text.Contains($offline)) { $text = $text.Replace('[autoload]', "[autoload]`r`n$offline") }
if (!$text.Contains($profile) -or !$text.Contains($offline)) { throw 'Cannot isolate Debug VR Mod.' }
[IO.Directory]::CreateDirectory((Join-Path $stage 'tests')) | Out-Null
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'offline_steam.gd') -Destination (Join-Path $stage 'tests\offline_steam.gd') -Force
[IO.File]::WriteAllText($config, $text, [Text.UTF8Encoding]::new($false))
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'Local-RetailQA.zip') -Destination (Join-Path $stage 'mods\Local-RetailQA.zip') -Force
$launchers = @{
    'Debug VR Mod' = '--xr-mode on -- --buckshot-vr'
    'Debug Desktop' = '--xr-mode default --rendering-method forward_plus --windowed --resolution 960x540 --max-fps 120 -- --buckshot-vr --review-desktop'
}
foreach ($name in $launchers.Keys) {
    $launch = Join-Path $root "Start $name.cmd"
    $batch = @('@echo off', ('cd /d "%~dp0versions\{0}" || exit /b 1' -f $version),
        'if not exist "mods\Local-RetailQA.zip" exit /b 1',
        ('"Buckshot Roulette.exe" ' + $launchers[$name]), 'if errorlevel 1 pause', '') -join [Environment]::NewLine
    [IO.File]::WriteAllText($launch, $batch, [Text.Encoding]::ASCII)
    if (!$NoShortcut) {
        $desktop = [Environment]::GetFolderPath('DesktopDirectory')
        $shell = New-Object -ComObject WScript.Shell
        $link = $shell.CreateShortcut((Join-Path $desktop "Buckshot Roulette - $name.lnk"))
        $link.TargetPath = $launch
        $link.WorkingDirectory = $stage
        $link.IconLocation = (Join-Path $stage 'Buckshot Roulette.exe') + ',0'
        $link.Save()
    }
    Write-Host "Ready. Start with $launch"
}
