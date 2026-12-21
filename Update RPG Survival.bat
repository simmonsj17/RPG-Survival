@echo off
rem Update RPG Survival: downloads the latest "play" build of the mod from GitHub and
rem installs it into Scrap Mechanic's Mods folder. Worlds and characters are not touched.
title Update RPG Survival
powershell -NoProfile -ExecutionPolicy Bypass -Command "$s = Get-Content -LiteralPath '%~f0' -Raw; $i = $s.IndexOf('#PS' + 'START'); Invoke-Expression $s.Substring($i)"
echo.
pause
exit /b

#PSSTART
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$url = 'https://github.com/simmonsj17/RPG-Survival/archive/refs/heads/play.zip'
$localId = '24e93916-ee54-4aa7-b04b-11f7ccc1cf47'

function Stop-Update( $message ) {
	Write-Host ''
	Write-Host $message -ForegroundColor Red
	exit 1
}

try {
	Write-Host 'RPG Survival updater' -ForegroundColor Yellow
	Write-Host ''

	if ( Get-Process -Name 'ScrapMechanic' -ErrorAction SilentlyContinue ) {
		Stop-Update 'Scrap Mechanic is running. Close the game, then run this again.'
	}

	$root = Join-Path $env:APPDATA 'Axolot Games\Scrap Mechanic\User'
	$users = @( Get-ChildItem -LiteralPath $root -Directory -Filter 'User_*' -ErrorAction SilentlyContinue )
	if ( $users.Count -eq 0 ) {
		Stop-Update 'Could not find Scrap Mechanic''s user folder. Start Scrap Mechanic once (to the main menu), close it, then run this again.'
	}
	$user = $users[0]
	if ( $users.Count -gt 1 ) {
		Write-Host 'More than one Steam account has played Scrap Mechanic on this PC:'
		for ( $n = 0; $n -lt $users.Count; $n++ ) { Write-Host ( '  {0}) {1}' -f ( $n + 1 ), $users[$n].Name ) }
		$pick = Read-Host 'Type the number of yours and press Enter'
		$index = 0
		if ( -not [int]::TryParse( $pick, [ref]$index ) -or $index -lt 1 -or $index -gt $users.Count ) {
			Stop-Update 'That is not one of the numbers.'
		}
		$user = $users[$index - 1]
	}

	$mods = Join-Path $user.FullName 'Mods'
	$dest = Join-Path $mods 'RPG Survival'
	if ( Test-Path -LiteralPath ( Join-Path $dest '.git' ) ) {
		Stop-Update "$dest is a development copy (it has a .git folder). Not touching it."
	}

	$temp = Join-Path $env:TEMP ( 'rpg-survival-update-' + [guid]::NewGuid().ToString( 'N' ) )
	New-Item -ItemType Directory -Path $temp | Out-Null
	try {
		Write-Host 'Downloading the latest version...'
		[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
		$zip = Join-Path $temp 'play.zip'
		Invoke-WebRequest -Uri $url -OutFile $zip -UseBasicParsing
		Expand-Archive -LiteralPath $zip -DestinationPath $temp
		$new = Get-ChildItem -LiteralPath $temp -Directory | Select-Object -First 1
		$description = Join-Path $new.FullName 'description.json'
		if ( -not ( Test-Path -LiteralPath $description ) -or -not ( ( Get-Content -LiteralPath $description -Raw ) -match $localId ) ) {
			Stop-Update 'The download does not look like the RPG Survival mod. Nothing was changed.'
		}

		Write-Host "Installing into $dest"
		New-Item -ItemType Directory -Path $mods -Force | Out-Null
		if ( Test-Path -LiteralPath $dest ) {
			Remove-Item -LiteralPath $dest -Recurse -Force
		}
		Move-Item -LiteralPath $new.FullName -Destination $dest
	} finally {
		Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue
	}

	$build = Select-String -LiteralPath ( Join-Path $dest 'Scripts\RpgGame.lua' ) -Pattern '^RpgGame\.BUILD = "(.*)"' | Select-Object -First 1
	$version = if ( $build ) { $build.Matches[0].Groups[1].Value } else { 'unknown' }
	Write-Host ''
	Write-Host "Done. RPG Survival version: $version" -ForegroundColor Green
	Write-Host 'Both players should see the same version before playing together.'
} catch {
	Stop-Update ( 'Update failed: ' + $_.Exception.Message )
}
