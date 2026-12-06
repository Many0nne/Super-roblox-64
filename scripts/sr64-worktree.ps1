# Une branche = un worktree worktrees/sr64-<slug>/ = un `rojo serve` sur son propre port.
# Usage (depuis la racine du checkout principal) :
#   .\scripts\sr64-worktree.ps1 feature/12-camera            crée/réutilise le worktree et lance Rojo
#   .\scripts\sr64-worktree.ps1 feature/12-camera -Base x    nouvelle branche depuis une autre base (défaut : origin/main)
#   .\scripts\sr64-worktree.ps1 feature/12-camera -NoUp      sans démarrer Rojo
#   .\scripts\sr64-worktree.ps1 feature/12-camera -Stop      arrête Rojo
#   .\scripts\sr64-worktree.ps1 feature/12-camera -Remove    arrête Rojo et supprime le worktree (branche gardée)
param(
	[Parameter(Mandatory = $true)][string]$Branch,
	[string]$Base = "origin/main",
	[switch]$NoUp,
	[switch]$Stop,
	[switch]$Remove
)

$ErrorActionPreference = "Stop"
$BasePort = 34972 # checkout principal ; 34973 est réservé à la tâche déléguée par T3, les worktrees du script prennent 34974+
$Root = Split-Path -Parent $PSScriptRoot
$Slug = $Branch -replace "[/\\]", "-"
$WorktreeDir = Join-Path $Root "worktrees\sr64-$Slug"
$RunDir = Join-Path $Root "worktrees\.run"
$PortFile = Join-Path $RunDir "$Slug.port"
$PidFile = Join-Path $RunDir "$Slug.pid"
$LogFile = Join-Path $RunDir "$Slug.log"
New-Item -ItemType Directory -Force $RunDir | Out-Null

# Cette fonction permet d'arrêter le serveur Rojo du worktree lorsque son pid est encore enregistré.
function Stop-Rojo {
	if (Test-Path $PidFile) {
		$rojoPid = [int](Get-Content $PidFile)
		$proc = Get-Process -Id $rojoPid -ErrorAction SilentlyContinue
		if ($proc -and $proc.ProcessName -eq "rojo") {
			Stop-Process -Id $rojoPid -Force
			Write-Host "Rojo arrêté (pid $rojoPid)"
		}
		Remove-Item $PidFile -Force
	}
}

# Cette fonction permet de réserver le premier port libre au-dessus du port principal lorsque le worktree n'en a pas encore ;
# un port est pris s'il figure dans un fichier .port d'un autre worktree.
function Get-WorktreePort {
	if (Test-Path $PortFile) { return [int](Get-Content $PortFile) }
	$used = @(Get-ChildItem $RunDir -Filter "*.port" | ForEach-Object { [int](Get-Content $_.FullName) })
	$port = $BasePort + 2
	while ($used -contains $port) { $port++ }
	Set-Content -Path $PortFile -Value $port
	return $port
}

if ($Stop -or $Remove) {
	Stop-Rojo
	if ($Remove) {
		if (Test-Path $WorktreeDir) {
			git -C $Root worktree remove $WorktreeDir
			if ($LASTEXITCODE -ne 0) { throw "worktree non supprimé (modifications non commitées ?)" }
		}
		Remove-Item $PortFile, $LogFile -Force -ErrorAction SilentlyContinue
		Write-Host "Worktree supprimé : $WorktreeDir (branche $Branch gardée)"
	}
	exit 0
}

if (-not (Test-Path $WorktreeDir)) {
	git -C $Root fetch origin --quiet
	git -C $Root show-ref --verify --quiet "refs/heads/$Branch"
	if ($LASTEXITCODE -eq 0) {
		git -C $Root worktree add $WorktreeDir $Branch
	} else {
		git -C $Root worktree add -b $Branch $WorktreeDir $Base
	}
	if ($LASTEXITCODE -ne 0) { throw "création du worktree échouée" }
}

# Réglages locaux de la session du worktree (non versionnés) : compte GitHub du dépôt.
$mainSettings = Join-Path $Root ".claude\settings.local.json"
$wtClaude = Join-Path $WorktreeDir ".claude"
if ((Test-Path $mainSettings) -and -not (Test-Path (Join-Path $wtClaude "settings.local.json"))) {
	New-Item -ItemType Directory -Force $wtClaude | Out-Null
	Copy-Item $mainSettings $wtClaude
}

$port = Get-WorktreePort
Write-Host "Worktree : $WorktreeDir"
Write-Host "Port Rojo : $port"
if ($NoUp) { exit 0 }

Stop-Rojo
$rojo = Join-Path $env:USERPROFILE ".rokit\bin\rojo.exe"
$proc = Start-Process -FilePath $rojo -ArgumentList "serve", "--port", $port -WorkingDirectory $WorktreeDir `
	-RedirectStandardOutput $LogFile -RedirectStandardError "$LogFile.err" -WindowStyle Hidden -PassThru
Set-Content -Path $PidFile -Value $proc.Id

$ok = $false
# Rojo met parfois plus de 10 s à répondre au premier lancement : on attend jusqu'à 45 s
foreach ($i in 1..90) {
	Start-Sleep -Milliseconds 500
	try {
		$r = Invoke-WebRequest -Uri "http://localhost:$port/api/rojo" -UseBasicParsing -TimeoutSec 2
		if ($r.StatusCode -eq 200) { $ok = $true; break }
	} catch { }
}
if ($ok) { Write-Host "Rojo [OK (200)] sur le port $port (pid $($proc.Id))" } else { throw "Rojo ne répond pas sur le port $port (journal : $LogFile)" }
