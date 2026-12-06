# Une branche = un worktree worktrees/sr64-<slug>/ = un `rojo serve` sur son propre port.
# Usage (depuis n'importe quel checkout du dépôt) :
#   .\scripts\sr64-worktree.ps1 feature/12-camera            crée/réutilise le worktree et lance Rojo
#   .\scripts\sr64-worktree.ps1 feature/12-camera -Base x    nouvelle branche depuis une autre base (défaut : origin/main)
#   .\scripts\sr64-worktree.ps1 feature/12-camera -NoUp      sans démarrer Rojo
#   .\scripts\sr64-worktree.ps1 feature/12-camera -Stop      arrête Rojo (et libère Studio s'il le tenait)
#   .\scripts\sr64-worktree.ps1 feature/12-camera -Remove    arrête Rojo et supprime le worktree (branche gardée)
#
# Studio partagé : une seule fenêtre Studio sert tous les worktrees, les tâches se la relaient par un verrou
# (worktrees/.run/studio.lock, dans le checkout principal, quel que soit le worktree qui lance le script).
#   .\scripts\sr64-worktree.ps1 <branche> -AcquireStudio                réserve Studio, ou sort en code 2 avec le détenteur
#   .\scripts\sr64-worktree.ps1 <branche> -AcquireStudio -WaitStudio 20 attend jusqu'à 20 min qu'il se libère
#   .\scripts\sr64-worktree.ps1 <branche> -ReleaseStudio                libère (aussi fait par -Stop et -Remove)
#   .\scripts\sr64-worktree.ps1 -StudioStatus                           détenteur, port connecté, dernier état du plugin
# Rojo qui ne vient pas du script : checkout principal = branche `main` (port 34972) ; tâche déléguée par T3 = n'importe
# quel nom de branche avec `-Port 34973`.
#
# Auto-connexion : plugin Rojo « CSGO autoconnect » multi-projets (installé une fois par poste par
# CSGO_surf_combat\tools\rojo-plugin\install.ps1, doc dans son README). La réservation publie le port du worktree dans
# worktrees/.run/studio.target, inscrit SR64 au registre commun (%LOCALAPPDATA%\RojoAutoconnect\projects\sr64.json, place
# 100258808260106), s'assure que le serveur de commande répond (port 34870) et attend que la fenêtre SR64 se connecte ;
# les fenêtres des autres projets ne sont pas touchées. La libération renvoie Studio sur 34972 si le Rojo du checkout
# principal répond, sinon le déconnecte.
param(
	[Parameter(Position = 0)][string]$Branch,
	[string]$Base = "origin/main",
	[int]$Port = 0,
	[switch]$NoUp,
	[switch]$Stop,
	[switch]$Remove,
	[switch]$AcquireStudio,
	[int]$WaitStudio = 0,
	[switch]$ReleaseStudio,
	[switch]$StudioStatus
)

$ErrorActionPreference = "Stop"
$BasePort = 34972 # checkout principal ; 34973 est réservé à la tâche déléguée par T3, les worktrees du script prennent 34974+
# Racine du checkout principal, même si le script est lancé depuis la copie d'un worktree.
$CommonDir = git -C $PSScriptRoot rev-parse --path-format=absolute --git-common-dir
$Root = (Resolve-Path (Split-Path -Parent $CommonDir)).Path
$RunDir = Join-Path $Root "worktrees\.run"
New-Item -ItemType Directory -Force $RunDir | Out-Null

# Place Roblox de SR64 : la fenêtre Studio d'une autre place (autre projet) ne suit pas les cibles de ce script.
$PlaceIds = @("100258808260106")
$StudioLock = Join-Path $RunDir "studio.lock"
$StudioTarget = Join-Path $RunDir "studio.target"
$StudioStateFile = Join-Path $RunDir "studio.status"
# Serveur de commande partagé entre les projets du poste ; ROJO_AUTOCONNECT_DIR : autre dossier (tests).
$ControlPort = 34870
# Version du protocole attendue : tout serveur de version >= est gardé (il sert aussi les fenêtres des autres projets).
$ControlVersion = 3
$ControlDir = if ($env:ROJO_AUTOCONNECT_DIR) { $env:ROJO_AUTOCONNECT_DIR } else { Join-Path $env:LOCALAPPDATA "RojoAutoconnect" }
$ConnectWait = 15 # secondes d'attente de la connexion signalée par le plugin après une réservation
$LockMaxHours = 4 # une réservation plus ancienne est reprise d'office (agent disparu dont le Rojo tourne encore)

# Cette fonction permet de lire un entier dans un fichier lorsqu'il existe (port, pid) ; 0 sinon.
function Read-Int([string]$Path) {
	if (Test-Path -LiteralPath $Path) { $v = 0; if ([int]::TryParse((Get-Content -LiteralPath $Path -Raw).Trim(), [ref]$v)) { return $v } }
	return 0
}

# Cette fonction permet d'écrire un fichier d'état en UTF-8 sans BOM, par un temporaire puis un remplacement,
# lorsque le plugin ou un autre script peut le lire au même moment ; nouvelles tentatives si le fichier est occupé.
function Write-Text([string]$Path, [string]$Text) {
	New-Item -ItemType Directory -Force (Split-Path -Parent $Path) | Out-Null
	$tmp = "$Path.$PID.tmp"
	[IO.File]::WriteAllText($tmp, $Text, [Text.UTF8Encoding]::new($false))
	for ($i = 1; $i -le 10; $i++) {
		try { Move-Item -LiteralPath $tmp -Destination $Path -Force; return } catch { Start-Sleep -Milliseconds 100 }
	}
	Remove-Item -Force -ErrorAction SilentlyContinue $tmp
	throw "$Path occupé : écriture abandonnée."
}

# Cette fonction permet de savoir si un processus écoute sur un port local, sans attendre le refus de connexion (~2 s sous Windows).
function Test-PortListening([int]$P) {
	[bool](Get-NetTCPConnection -LocalPort $P -State Listen -ErrorAction SilentlyContinue)
}

# Cette fonction permet de renvoyer le code HTTP d'une URL lorsqu'on teste un serveur Rojo, ou $null si rien ne répond.
function Get-UrlCode([string]$Url) {
	try { return [int](Invoke-WebRequest -Uri $Url -UseBasicParsing -TimeoutSec 3).StatusCode } catch { return $null }
}

# Cette fonction permet d'exécuter une action sous un mutex système lorsque deux agents touchent au même verrou en même temps.
function Invoke-Mutexed([string]$Name, [scriptblock]$Action, [int]$TimeoutMs = 60000) {
	$m = [System.Threading.Mutex]::new($false, "Local\$Name")
	try {
		$owned = try { $m.WaitOne($TimeoutMs) } catch [System.Threading.AbandonedMutexException] { $true }
		if (-not $owned) { throw "Mutex $Name occupé depuis $($TimeoutMs / 1000) s." }
		try { & $Action } finally { $m.ReleaseMutex() }
	} finally { $m.Dispose() }
}

# Cette fonction permet de lire le verrou Studio (branche, port, depuis) lorsqu'on veut savoir qui utilise Studio ; $null si libre.
function Get-StudioLock {
	if (-not (Test-Path -LiteralPath $StudioLock)) { return $null }
	try { return Get-Content -LiteralPath $StudioLock -Raw | ConvertFrom-Json } catch { return $null }
}

# Cette fonction permet de décrire en une ligne le détenteur du verrou Studio lorsqu'on l'affiche.
function Format-StudioLock($Lock) { "'$($Lock.branch)' (port $($Lock.port), depuis $($Lock.since))" }

# Cette fonction permet de trouver le pid du processus qui écoute sur un port lorsqu'on note le Rojo du détenteur dans le
# verrou ou qu'on vérifie que c'est toujours le même ; 0 si personne n'écoute.
function Get-PortOwnerPid([int]$P) {
	$c = Get-NetTCPConnection -LocalPort $P -State Listen -ErrorAction SilentlyContinue | Select-Object -First 1
	if ($c) { return [int]$c.OwningProcess }
	return 0
}

# Cette fonction permet de dire pourquoi le détenteur du verrou ne l'utilise plus lorsqu'une autre branche le demande :
# son Rojo n'écoute plus, un autre processus a pris son port (34973 est partagé par les tâches T3), ou la réservation a
# plus de $LockMaxHours h (agent disparu, Rojo resté lancé ; -AcquireStudio la renouvelle). $null si le détenteur est actif.
function Get-StudioLockStaleReason($Lock) {
	$owner = Get-PortOwnerPid ([int]$Lock.port)
	if ($owner -eq 0) { return "Rojo arrêté" }
	if ($Lock.rojoPid -and [int]$Lock.rojoPid -ne $owner) { return "port repris par un autre Rojo" }
	$at = if ($Lock.renewed) { $Lock.renewed } else { $Lock.since }
	$age = try { (Get-Date) - [datetime]::ParseExact("$at", "yyyy-MM-dd HH:mm", $null) } catch { $null }
	if ($age -and $age.TotalHours -gt $LockMaxHours) { return "réservation de plus de $LockMaxHours h" }
	return $null
}

# Cette fonction permet de lire le dernier état signalé par le plugin pour la place SR64 (rev, state, port) ; $null s'il manque.
function Get-StudioState {
	if (-not (Test-Path -LiteralPath $StudioStateFile)) { return $null }
	try { return Get-Content -LiteralPath $StudioStateFile -Raw | ConvertFrom-Json } catch { return $null }
}

# Cette fonction permet de lister les ports Rojo (principal, T3, worktrees) auxquels Studio est connecté en ce moment,
# lorsqu'il faut dire s'il faut faire Disconnect avant de se connecter ailleurs.
function Get-StudioConnectedPorts {
	$ports = @($BasePort, ($BasePort + 1)) + @(Get-ChildItem $RunDir -Filter "*.port" -File | ForEach-Object { Read-Int $_.FullName })
	# Côté client, seulement les connexions ouvertes par Studio (pas les sondes HTTP des autres agents).
	@(Get-NetTCPConnection -State Established -ErrorAction SilentlyContinue |
		Where-Object { $_.RemotePort -in $ports -and (Get-Process -Id $_.OwningProcess -ErrorAction SilentlyContinue).ProcessName -like "RobloxStudio*" } |
		Select-Object -ExpandProperty RemotePort -Unique | Sort-Object)
}

# Cette fonction permet d'inscrire SR64 au registre commun du serveur de commande (place, port principal, fichiers cible
# et état) lorsqu'une cible est publiée ; réécrite à chaque fois, elle suit le checkout.
function Register-AutoconnectProject {
	$entry = [ordered]@{ name = "sr64"; placeIds = $PlaceIds; mainPort = $BasePort; target = $StudioTarget; status = $StudioStateFile }
	try { Write-Text (Join-Path $ControlDir "projects\sr64.json") ([pscustomobject]$entry | ConvertTo-Json -Compress) }
	catch { Write-Warning "Inscription non mise à jour ($($_.Exception.Message)) : l'ancienne est gardée." }
}

# Cette fonction permet de publier le port Rojo que la fenêtre SR64 doit suivre lorsque le verrou change de main ;
# chaîne vide = déconnecter. Le plugin ne réagit qu'au changement de `rev`, renvoyée par la fonction.
function Set-StudioTarget([string]$TargetPort) {
	$rev = [string](Get-Date).Ticks
	Write-Text $StudioTarget ([pscustomobject][ordered]@{ port = $TargetPort; rev = $rev } | ConvertTo-Json -Compress)
	Register-AutoconnectProject
	return $rev
}

# Cette fonction permet de lire la version du serveur de commande lorsqu'il faut décider de le garder : -1 s'il ne répond
# pas, 0 s'il annonce un ancien protocole, sinon N de `rojo-control N`.
function Get-ControlVersion([int]$TimeoutSec = 3) {
	if (-not (Test-PortListening $ControlPort)) { return -1 }
	# 127.0.0.1 et pas localhost : le serveur n'écoute qu'en IPv4, et l'essai préalable de ::1 prend plus d'une seconde.
	try { $health = (Invoke-WebRequest "http://127.0.0.1:$ControlPort/health" -TimeoutSec $TimeoutSec -UseBasicParsing).Content } catch { return -1 }
	if ($health -is [byte[]]) { $health = [Text.Encoding]::UTF8.GetString($health) }
	if ("$health".Trim() -match '^rojo-control (\d+)$') { return [int]$Matches[1] }
	return 0
}

# Cette fonction permet de lire la version d'un fichier control-server.luau (ligne VERSION) lorsqu'on décide de le lancer ; 0 sinon.
function Get-ControlFileVersion([string]$Path) {
	if (-not (Test-Path -LiteralPath $Path)) { return 0 }
	$m = Select-String -LiteralPath $Path -Pattern '^local VERSION = "rojo-control (\d+)"' | Select-Object -First 1
	if ($m) { return [int]$m.Matches[0].Groups[1].Value }
	return 0
}

# Cette fonction permet de s'assurer, sous le mutex commun aux projets du poste, que le serveur de commande répond
# (version >= 3, jamais arrêté s'il est assez récent : il sert les autres fenêtres), sinon de le lancer depuis la copie
# commune ; renvoie $true s'il est utilisable.
function Start-RojoControl {
	$mutex = if ($env:ROJO_AUTOCONNECT_DIR) { "rojo-autoconnect-control-test" } else { "rojo-autoconnect-control" }
	try {
		return Invoke-Mutexed $mutex {
			$running = Get-ControlVersion
			# Pas de réponse alors qu'un processus écoute : serveur peut-être lent, seconde chance de 10 s.
			if ($running -lt 0 -and (Test-PortListening $ControlPort)) { $running = Get-ControlVersion 10 }
			if ($running -ge $ControlVersion) { return $true }
			$shared = Join-Path $ControlDir "control-server.luau"
			if ((Get-ControlFileVersion $shared) -lt $ControlVersion) {
				Write-Warning "Serveur de commande du plugin absent ou ancien ($shared) : lancer une fois CSGO_surf_combat\tools\rojo-plugin\install.ps1, puis redémarrer Studio."
				return $false
			}
			$lune = (Get-Command lune -ErrorAction SilentlyContinue).Source
			if (-not $lune) { Write-Warning "lune introuvable : lancer ``rokit install`` dans $Root."; return $false }
			# Ancienne version (ou serveur bloqué) : le processus lune qui écoute est arrêté avant d'en lancer un.
			Get-NetTCPConnection -LocalPort $ControlPort -State Listen -ErrorAction SilentlyContinue | Select-Object -ExpandProperty OwningProcess -Unique |
				Where-Object { (Get-Process -Id $_ -ErrorAction SilentlyContinue).ProcessName -eq "lune" } | ForEach-Object { taskkill /PID $_ /T /F *> $null }
			$q = { param($s) "'" + ($s -replace "'", "''") + "'" }
			$log = Join-Path $ControlDir "control.log"
			$command = "& $(& $q $lune) run $(& $q $shared) $(& $q $ControlDir) *> $(& $q $log)"
			# Dossier de travail = racine du checkout principal (le shim Rokit de lune y trouve rokit.toml) : pas un worktree,
			# que le serveur bloquerait à sa suppression.
			$proc = Start-Process -FilePath (Get-Process -Id $PID).Path -WorkingDirectory $Root -WindowStyle Hidden -PassThru `
				-ArgumentList "-NoProfile", "-NonInteractive", "-Command", $command
			Write-Text (Join-Path $ControlDir "control.pid") "$($proc.Id)"
			# Mutex gardé jusqu'à la réponse (shim Rokit lent au premier lancement) : le script suivant ne le croit pas absent.
			for ($i = 0; $i -lt 40; $i++) {
				if ((Get-ControlVersion 1) -ge $ControlVersion) { return $true }
				Start-Sleep -Milliseconds 500
			}
			Write-Warning "Le serveur de commande du plugin ne répond pas sur $ControlPort : voir $log."
			return $false
		}
	} catch { Write-Warning $_.Exception.Message; return $false }
}

# Cette fonction permet d'attendre que le plugin signale la connexion de la place pour cette cible (même `rev`, même port)
# lorsque -AcquireStudio vient de la publier ; $false après le délai (Studio fermé ou en Play, place non ouverte, plugin officiel).
function Wait-StudioConnected([string]$Rev, [int]$P) {
	$deadline = (Get-Date).AddSeconds($ConnectWait)
	while ($true) {
		$s = Get-StudioState
		if ($s -and "$($s.rev)" -eq $Rev -and $s.state -eq "connected" -and "$($s.port)" -eq "$P") { return $true }
		if ((Get-Date) -ge $deadline) { return $false }
		Start-Sleep -Milliseconds 500
	}
}

# Cette fonction permet de libérer le verrou Studio tenu par la branche courante (fin de vérification, -Stop, -Remove) en
# renvoyant Studio sur le Rojo principal s'il répond, sinon en le déconnectant ; renvoie le port publié ('' = déconnexion), $null sans verrou.
function Release-StudioLock {
	Invoke-Mutexed "sr64-studio-lock" {
		$lock = Get-StudioLock
		if (-not ($lock -and $lock.branch -eq $Branch)) { return $null }
		Remove-Item -Force $StudioLock
		$mainUp = (Test-PortListening $BasePort) -and (Get-UrlCode "http://127.0.0.1:$BasePort/api/rojo") -eq 200
		$target = if ($mainUp) { "$BasePort" } else { "" }
		# Publication impossible (fichier occupé) : le verrou reste libéré, -Stop et -Remove continuent.
		try { [void](Set-StudioTarget $target) }
		catch { Write-Warning "Cible Studio non publiée ($($_.Exception.Message)) : Studio reste sur son port, à déconnecter à la main." }
		return $target
	}
}

# Cette fonction permet d'expliquer la connexion manuelle de Studio à un port (secours quand le plugin autoconnect ne
# s'est pas connecté seul) en signalant le port auquel Studio est déjà connecté.
function Write-ConnectHelp([int]$P) {
	$conn = @(Get-StudioConnectedPorts | Where-Object { $_ -ne $P })
	$from = if ($conn) { "Disconnect dans le plugin Rojo (connecté au port $($conn -join ', ')), puis " } else { "" }
	Write-Host "Connexion à la main (Studio en mode Edit, place $($PlaceIds -join ', ')) : $($from)plugin Rojo > port $P > Connect."
}

if ($StudioStatus) {
	$lock = Get-StudioLock
	if ($lock) {
		$stale = Get-StudioLockStaleReason $lock
		Write-Host "Studio réservé par $(Format-StudioLock $lock)$(if ($stale) { " : abandonné ($stale), sera repris à la prochaine réservation" })."
	} else { Write-Host "Studio libre." }
	$conn = Get-StudioConnectedPorts
	Write-Host $(if ($conn) { "Studio connecté au(x) port(s) Rojo : $($conn -join ', ')." } else { "Studio n'est connecté à aucun serveur Rojo de ce dépôt." })
	$state = Get-StudioState
	if ($state) { Write-Host "Plugin autoconnect, dernier état de la place SR64 : $(if ($state.state -eq 'connected') { "connectée au port $($state.port)" } else { $state.state })." }
	exit 0
}

if (-not $Branch) { throw "Branche manquante : .\scripts\sr64-worktree.ps1 <branche> [options] (seul -StudioStatus s'en passe)." }
$Slug = $Branch -replace "[/\\]", "-"
$WorktreeDir = Join-Path $Root "worktrees\sr64-$Slug"
$PortFile = Join-Path $RunDir "$Slug.port"
$PidFile = Join-Path $RunDir "$Slug.pid"
$LogFile = Join-Path $RunDir "$Slug.log"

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

# Cette fonction permet de réserver le premier port libre au-dessus du port de la tâche T3 lorsque le worktree n'en a pas encore ;
# un port est pris s'il figure dans un fichier .port d'un autre worktree.
function Get-WorktreePort {
	if (Test-Path $PortFile) { return [int](Get-Content $PortFile) }
	$used = @(Get-ChildItem $RunDir -Filter "*.port" | ForEach-Object { [int](Get-Content $_.FullName) })
	$port = $BasePort + 2
	while ($used -contains $port) { $port++ }
	Set-Content -Path $PortFile -Value $port
	return $port
}

# Cette fonction permet de trouver le port Rojo de la branche lorsqu'on réserve Studio : -Port s'il est donné, 34972 pour
# `main` (checkout principal), sinon le port enregistré par le script ; 0 si inconnu.
function Resolve-BranchPort {
	if ($Port -gt 0) { return $Port }
	if ($Branch -eq "main") { return $BasePort }
	return (Read-Int $PortFile)
}

if ($ReleaseStudio) {
	$released = Release-StudioLock
	if ($null -eq $released) { Write-Host "Studio n'était pas réservé par '$Branch'." }
	else { Write-Host "Studio libéré par '$Branch' : cible publiée $(if ($released) { "port $released (checkout principal)" } else { 'déconnexion' }) ; si Studio ne suit pas (plugin officiel, Studio fermé) : plugin Rojo > Disconnect$(if ($released) { " > port $released > Connect" })." }
	exit 0
}

if ($AcquireStudio) {
	$p = Resolve-BranchPort
	if ($p -le 0) { throw "Port Rojo de '$Branch' inconnu : lancer d'abord .\scripts\sr64-worktree.ps1 $Branch, ou passer -Port (main : $BasePort, tâche déléguée par T3 : $($BasePort + 1))." }
	# Sans Rojo, le verrou serait aussitôt considéré comme abandonné (et Studio n'aurait rien à suivre).
	if ((Get-UrlCode "http://localhost:$p/api/rojo") -ne 200) { throw "Rojo ne répond pas sur le port $p : le lancer d'abord (worktrees du script : .\scripts\sr64-worktree.ps1 $Branch)." }
	$deadline = (Get-Date).AddMinutes($WaitStudio)
	while ($true) {
		$result = Invoke-Mutexed "sr64-studio-lock" {
			$lock = Get-StudioLock
			$taken = $null
			if ($lock -and $lock.branch -ne $Branch) {
				$stale = Get-StudioLockStaleReason $lock
				if (-not $stale) { return @{ ok = $false; lock = $lock } }
				$taken = "verrou de $(Format-StudioLock $lock) repris ($stale)"
			}
			$now = Get-Date -Format "yyyy-MM-dd HH:mm"
			$since = if ($lock -and $lock.branch -eq $Branch) { $lock.since } else { $now }
			Write-Text $StudioLock ([pscustomobject]@{ branch = $Branch; port = $p; since = $since; renewed = $now; rojoPid = (Get-PortOwnerPid $p) } | ConvertTo-Json)
			# Déjà connecté à ce port (réservation répétée de la même tâche) : le plugin ne reconnecte pas et ne re-signale rien.
			$before = Get-StudioState
			$already = $before -and $before.state -eq "connected" -and "$($before.port)" -eq "$p"
			# Cible publiée sous le mutex : deux agents ne publient jamais dans le désordre de leurs réservations. Échec
			# (fichier occupé) : le verrou reste pris, connexion à la main.
			$rev = try { Set-StudioTarget "$p" } catch { Write-Warning "Cible Studio non publiée ($($_.Exception.Message)) : pas d'auto-connexion."; $null }
			return @{ ok = $true; taken = $taken; rev = $rev; already = [bool]$already }
		}
		if ($result.ok) { break }
		if ((Get-Date) -ge $deadline) {
			Write-Host "Studio occupé par $(Format-StudioLock $result.lock)."
			Write-Host "Continuer le travail sans Studio, puis relancer avec -AcquireStudio (ou -WaitStudio <minutes> pour attendre)."
			exit 2
		}
		Start-Sleep -Seconds 15
	}
	if ($result.taken) { Write-Host "Note : $($result.taken)." }
	Write-Host "Studio réservé pour '$Branch' (port $p). Libérer dès la vérification finie : -ReleaseStudio."
	$controlUp = $result.rev -and (Start-RojoControl)
	if ($controlUp -and ($result.already -or (Wait-StudioConnected $result.rev $p))) {
		Write-Host "Studio connecté au port $p (plugin Rojo autoconnect, place $($PlaceIds -join ', ')). Vérifier le port affiché par le plugin avant de tester."
	} else {
		if (-not $controlUp) { Write-Host "Pas d'auto-connexion : cible non publiée ou serveur de commande du plugin indisponible (avertissement ci-dessus)." }
		else { Write-Host "Studio ne s'est pas connecté seul en $ConnectWait s (Studio fermé ou en Play, place non ouverte, plugin officiel ? voir CSGO_surf_combat\tools\rojo-plugin\README.md)." }
		Write-ConnectHelp $p
	}
	exit 0
}

if ($Stop -or $Remove) {
	Stop-Rojo
	$released = Release-StudioLock
	if ($null -ne $released) { Write-Host "Studio libéré par '$Branch'." }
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
