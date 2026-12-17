# Set-PSDebug -Trace 1
	
[System.Net.ServicePointManager]::SecurityProtocol = [System.Net.ServicePointManager]::SecurityProtocol -bor [System.Net.SecurityProtocolType]::Tls12

# Set output encoding to UTF-8
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
# Set input encoding to UTF-8 (for reading user input with non-ASCII chars)
[Console]::InputEncoding = [System.Text.Encoding]::UTF8
  
$IsInteractive = $null -ne $Host.UI
$IsPowershellCore = $PSVersionTable.PSEdition -eq 'Core'
$IsWindowsTerminal = $null -ne $env:WT_SESSION
$IsWezTerm = $null -ne $env:WEZTERM_PANE

$profileDir = Split-Path $PROFILE
$moduleDir = Join-Path $profileDir 'Modules'

$IsElevated = ([Security.Principal.WindowsPrincipal] [Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
        
$ShellExecutable = if ($IsPowershellCore) {
	"pwsh.exe"
}
else {
	"powershell.exe"
}

# Force hydration of onedrive before the modules are scanned
if (Test-Path $moduleDir) {
	Get-ChildItem $moduleDir -Depth 1 -ErrorAction SilentlyContinue | Out-Null
}

# Find visual studio
if (Get-Command vswhere -ErrorAction SilentlyContinue) {
	$installationPath = vswhere.exe -latest -property installationPath
}

if ($null -ne $installationPath -and (Test-Path($installationPath))) {
	Import-Module "$installationPath\Common7\Tools\Microsoft.VisualStudio.DevShell.dll"
}

# Chocolatey profile
$ChocolateyProfile = "$env:ChocolateyInstall\helpers\chocolateyProfile.psm1"
if ($ChocolateyProfile -ne $null -and (Test-Path($ChocolateyProfile))) {
	Import-Module "$ChocolateyProfile"
}

if ($IsWindowsTerminal) {
	
	if (-not (Get-Module -ListAvailable Terminal-Icons -ErrorAction SilentlyContinue)) {
		Install-Module Terminal-Icons -Scope CurrentUser -Force
	}
	Import-Module Terminal-Icons
}

if (-not (Get-Module -ListAvailable Get-ChildItemColor -ErrorAction SilentlyContinue)) {
	Install-Module Get-ChildItemColor -Scope CurrentUser -Force
}
Import-Module Get-ChildItemColor

if (-not (Get-Module -ListAvailable git-completion -ErrorAction SilentlyContinue)) {
	Install-Module git-completion -Scope CurrentUser -Force
}
Import-Module git-completion

function New-DirectoryIfMissing($pathName) {
	if (!(Test-Path -Path $pathName)) {
		New-Item -ItemType directory -Path $pathName
	}
}

function Compress-Subfolders {
	param
	(
		[Parameter(Mandatory = $true)][string] $InputFolder,
		[Parameter(Mandatory = $true)][string] $OutputFolder
	)

	$subfolders = Get-ChildItem $InputFolder | Where-Object { $_.PSIsContainer }

	New-DirectoryIfMissing($outputfolder)

	ForEach ($s in $subfolders) {
		$path = $s
		$path
		Push-Location $path.FullName
		try {
			#Get all items 
			$items = Get-ChildItem

			$zipname = $path.name + ".zip"
			$zippath = Join-Path $OutputFolder $zipname
			Compress-Archive -Path $items -DestinationPath $zippath
		}
		finally {
			Pop-Location

		}
	}
}

Function New-DeterministicGuid {
	[CmdletBinding()]
	param (
		[parameter(Mandatory = $true, ValueFromPipeline = $true)]
		[string[]]$inputStrings
	)
	Write-Host "Generating GUID from $($inputStrings.Length) words"
	$enc = [system.Text.Encoding]::UTF8
	$sha = New-Object System.Security.Cryptography.SHA1CryptoServiceProvider
	$joinedStrings = $inputStrings -join "-"
	$joinedStringsByteArray = $enc.GetBytes($joinedStrings)
	$joinedStringsHash = [system.Convert]::toBase64String($($sha.ComputeHash($joinedStringsByteArray)))
	$joinedStringsHashTruncated = $joinedStringsHash.Substring(0, 16)
	$joinedStringsHashTruncatedByteArray = $enc.GetBytes($joinedStringsHashTruncated)
	$guid = [guid]::new($joinedStringsHashTruncatedByteArray)
	$guid.tostring()
}

Function  Get-ADGroups { 
	whoami /groups /fo list | select-string 'acl', 'rol' | select-string 'wrbaustralia', '-ent-' -raw | sort 
}

Function  Open-Mail {
	& maildev -w 19080 -s 19025 --ip localhost -v -o
}

Function  Open-DotnetRestore {
	& dotnet restore --no-cache
}

Function  Open-DotnetBuild {
	& dotnet build --no-incremental
}

Function  Open-DotnetMigrate {
	& dotnet run migrate
}

function New-Shell {
	param(
		[string]$WorkingDirectory = $PWD.Path
	)

	if ($IsWindowsTerminal) {
		wt -w 0 new-tab -d "$WorkingDirectory" $ShellExecutable -NoLogo
	}
	elseif ($IsWezTerm) {
		wezterm cli spawn --cwd "$WorkingDirectory" $ShellExecutable -NoLogo
	}
	else {
		Start-Process $ShellExecutable `
			-WorkingDirectory $WorkingDirectory `
			-ArgumentList "-NoLogo"
	}
}

Function Assert-Elevated {
	if (-not $IsElevated) {
		throw "Administrator privileges are required."
	}
}

Function Open-DotNetApp([string]$extraParams) {
	if ($extraParams -notmatch '\S') {
		& dotnet run
	}
	else {
		& dotnet run $extraParams
	}
}

Function Get-AllRepositories {
	@(
	) | Where-Object { Test-Path $_ }
}

Function Clean-Tags {

	Get-AllRepositories |
	ForEach-Object {
		Write-Host "Cleaning $_" -ForegroundColor Cyan            
		$remoteTags = git -C $_ ls-remote --tags origin `
		| ForEach-Object {
			($_ -split 'refs/tags/')[1]
		} `
		| ForEach-Object {
			$_ -replace '\^\{\}$', ''
		} `
		| Sort-Object -Unique

		$localTags = git -C $_ tag

		$localOnlyTags = $localTags | Where-Object { $_ -notin $remoteTags }

		foreach ($tag in $localOnlyTags) {
			Write-Host "Deleting tag $tag"
			git -C $_ tag -d $tag
		}
	}
}

Function Update-Dev {

	Get-AllRepositories |
	ForEach-Object {
		Write-Host "Fetching $_" -ForegroundColor Cyan
		git -C $_ fetch --all --tags # --force # use force if tags get out of sync, but only do this after a normal fetch
	}
}

Function Open-Dev {

	Get-AllRepositories |
	ForEach-Object { New-Shell $_ }
}

Function Enter-Day {
	Update-Dev
	Open-Dev
}

Function Install-OhMyPosh {
	Set-ExecutionPolicy Bypass -Scope Process -Force; Invoke-Expression ((New-Object System.Net.WebClient).DownloadString('https://ohmyposh.dev/install.ps1'))
}

Function Update-OhMyPosh {
	oh-my-posh upgrade
}

function Start-Prompt {
	param(
		[Parameter(Mandatory)]
		[string]$Command
	)
    
	if (Get-Command $Command -ErrorAction SilentlyContinue) { 
		$theme = @(
			"$env:OneDrive\Documents\PowerShell\$env:USERNAME.omp.jsonc"
			"$env:OneDriveCommercial\Documents\PowerShell\$env:USERNAME.omp.jsonc"
			"$env:OneDrive\Documents\WindowsPowerShell\$env:USERNAME.omp.jsonc"
			"$env:OneDriveCommercial\Documents\WindowsPowerShell\$env:USERNAME.omp.jsonc"
			"$env:POSH_THEMES_PATH\quick-term.omp.json"
		) | Where-Object { Test-Path $_ } | Select-Object -First 1

		if ($theme) {
			& $Command init pwsh --config $theme | Invoke-Expression
		}
		else {
			& $Command init pwsh | Invoke-Expression
		}
	}
}

function Start-OhMyPosh {
	Start-Prompt -Command 'oh-my-posh'
}

Function Start-Inshellisense {
	if ( Test-Path '~/.inshellisense/init/pwsh/init.ps1' -PathType Leaf ) { . ~/.inshellisense/init/pwsh/init.ps1 }
}

Function Register-Notepad-Replacement {
	Assert-Elevated
	
	New-Item `
		-Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\notepad.exe" `
		-Force

	Set-ItemProperty `
		-Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\notepad.exe" `
		-Name "Debugger" `
		-Value '"C:\Tools\Btspad3\Notepad3.exe"'
		
	# reg add "HKLM\Software\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\notepad.exe" /v "Debugger" /t REG_SZ /d "C:\Program Files\Notepad++\notepad++.exe -notepadStyleCmdline -z" /f
}

Function DeRegister-Notepad-Replacement {
	Assert-Elevated
	
	Remove-Item "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\notepad.exe"
	
	# reg delete "HKLM\Software\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\notepad.exe" /v "Debugger" /f
}

Function Edit-PsProfile {
	Start-Process notepad $PROFILE
}

Set-Alias ep Edit-PsProfile

Set-Alias uomp Update-OhMyPosh
Set-Alias posh Start-OhMyPosh
Set-Alias ud Update-Dev
Set-Alias od Open-Dev
Set-Alias d Enter-Day

Set-Alias dnr Open-DotnetRestore
Set-Alias dnb Open-DotnetBuild
Set-Alias dnm Open-DotnetMigrate

Set-Alias guid New-DeterministicGuid

Set-Alias groups Get-ADGroups

if ($IsPowershellCore) {
	Set-PSReadLineOption -PredictionSource None
}

Register-ArgumentCompleter -Native -CommandName dotnet -ScriptBlock {
	param($wordToComplete, $commandAst, $cursorPosition)
	dotnet complete --position $cursorPosition "$commandAst" | ForEach-Object {
		[System.Management.Automation.CompletionResult]::new($_, $_, 'ParameterValue', $_)
	}
}

Register-ArgumentCompleter -Native -CommandName az -ScriptBlock {
	param($commandName, $wordToComplete, $cursorPosition)
	$completion_file = New-TemporaryFile
	$env:ARGCOMPLETE_USE_TEMPFILES = 1
	$env:_ARGCOMPLETE_STDOUT_FILENAME = $completion_file
	$env:COMP_LINE = $wordToComplete
	$env:COMP_POINT = $cursorPosition
	$env:_ARGCOMPLETE = 1
	$env:_ARGCOMPLETE_SUPPRESS_SPACE = 0
	$env:_ARGCOMPLETE_IFS = "`n"
	$env:_ARGCOMPLETE_SHELL = 'powershell'
	az 2>&1 | Out-Null
	Get-Content $completion_file | Sort-Object | ForEach-Object {
		[System.Management.Automation.CompletionResult]::new($_, $_, "ParameterValue", $_)
	}
	Remove-Item $completion_file, Env:\_ARGCOMPLETE_STDOUT_FILENAME, Env:\ARGCOMPLETE_USE_TEMPFILES, Env:\COMP_LINE, Env:\COMP_POINT, Env:\_ARGCOMPLETE, Env:\_ARGCOMPLETE_SUPPRESS_SPACE, Env:\_ARGCOMPLETE_IFS, Env:\_ARGCOMPLETE_SHELL
}

if ($IsInteractive) {

	if (Get-Command oh-my-posh -ErrorAction SilentlyContinue) {
		Start-OhMyPosh
	}
	else {
		Install-OhMyPosh
	}
	if ($null -ne $installationPath -and (Test-Path($installationPath))) {
		Enter-VsDevShell -VsInstallPath $installationPath -SkipAutomaticLocation -StartInPath ($pwd).path
	}
}

# Set-PSDebug -Trace 0
