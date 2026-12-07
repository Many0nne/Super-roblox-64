# Nettoie les worktrees du dépôt dont la PR est terminée : ceux du script (worktrees/sr64-*) et ceux de T3
# (<user>\.t3\worktrees\SuperRoblox64\t3-<id>-<hash>), découverts par `git worktree list`.
# Usage (depuis n'importe quel checkout du dépôt) :
#   .\scripts\sr64-worktree-cleanup.ps1 -DryRun               affiche ce qui serait fait, ne fait rien
#   .\scripts\sr64-worktree-cleanup.ps1                       demande confirmation avant chaque suppression
#   .\scripts\sr64-worktree-cleanup.ps1 -Confirm:$false       sans confirmation (usage automatisé)
#   .\scripts\sr64-worktree-cleanup.ps1 -Branch feature/12-x  un seul worktree
#
# État de la PR de la branche (gh pr list --head <branche> --state all) :
#   mergée            arrête Rojo, libère Studio s'il le tenait, supprime le worktree puis la branche locale
#   fermée sans merge arrête Rojo, libère Studio, supprime le worktree ; la branche locale est gardée
#   ouverte ou absente rien (un worktree sans PR peut être une tâche qui code encore : jamais touché)
# Garde-fous, jamais de force : PR mergée ou fermée exigée et rien d'autre, depuis au moins 30 min (l'agent peut encore
# travailler après son merge) ; refus si modifications non commitées ou si la
# pointe de la branche n'est plus celle de la PR (commits postérieurs : tâche reprise) ; HEAD détaché ignoré ; le
# worktree courant et le checkout principal ne sont jamais supprimés. Pour un worktree du script, l'arrêt, la libération
# et la suppression passent par sr64-worktree.ps1 (-Remove) ; pour un worktree T3, par git directement.
# Code de sortie : 0 si tout s'est passé comme prévu, 1 si un worktree a été refusé ou a échoué.
[CmdletBinding(SupportsShouldProcess, ConfirmImpact = "High")]
param(
	[string]$Branch,
	[switch]$DryRun
)

$ErrorActionPreference = "Stop"
# Racine du checkout principal, même si le script est lancé depuis la copie d'un worktree.
$CommonDir = git -C $PSScriptRoot rev-parse --path-format=absolute --git-common-dir
$Root = (Resolve-Path (Split-Path -Parent $CommonDir)).Path
$RunDir = Join-Path $Root "worktrees\.run"
$WorktreeScript = Join-Path $PSScriptRoot "sr64-worktree.ps1"
$WorktreesDir = Join-Path $Root "worktrees"
$GraceMinutes = 30 # délai entre la fin de la PR et la suppression du worktree
$T3WorktreesDir =Join-Path $HOME ".t3\worktrees\$(Split-Path -Leaf $Root)"

# Cette méthode permet de normaliser un chemin (séparateurs, « \ » final) lorsqu'on compare deux dossiers.
function ConvertTo-CleanPath([string]$Path) { ($Path -replace "/", "\").TrimEnd("\") }

# Cette méthode permet de lister les worktrees gérés (worktrees/sr64-* et dossier T3) avec leur branche lorsqu'on cherche
# ceux à nettoyer ; la branche vient de git (le nom du dossier perd les « / »). `kind` vaut sr64 ou t3.
function Get-ManagedWorktree {
	$out = git -C $Root worktree list --porcelain
	if ($LASTEXITCODE -ne 0) { throw "git worktree list a échoué." }
	$items = @(); $cur = $null
	foreach ($line in @($out) + @("")) {
		if ($line -like "worktree *") { $cur = [ordered]@{ path = (ConvertTo-CleanPath $line.Substring(9)); branch = $null; head = $null } }
		elseif ($cur -and $line -like "HEAD *") { $cur.head = $line.Substring(5) }
		elseif ($cur -and $line -like "branch refs/heads/*") { $cur.branch = $line.Substring(18) }
		elseif ($cur -and $line -eq "") { $items += [pscustomobject]$cur; $cur = $null }
	}
	foreach ($wt in $items) {
		$parent = Split-Path -Parent $wt.path
		$leaf = Split-Path -Leaf $wt.path
		if ($parent -ieq (ConvertTo-CleanPath $WorktreesDir) -and $leaf -like "sr64-*") { $wt | Add-Member kind "sr64" -PassThru }
		elseif ($parent -ieq (ConvertTo-CleanPath $T3WorktreesDir) -and $leaf -like "t3-*") { $wt | Add-Member kind "t3" -PassThru }
	}
}

# Cette méthode permet de résumer la PR d'une branche (open, merged, closed, none) lorsqu'on décide du sort du worktree ;
# $null si gh échoue (la décision est alors reportée, une erreur n'est pas une absence de PR).
function Get-BranchPr([string]$Name) {
	Push-Location $Root
	try { $json = gh pr list --head $Name --state all --json "number,state,mergedAt,closedAt,headRefOid" --limit 20 } finally { Pop-Location }
	if ($LASTEXITCODE -ne 0) { return $null }
	$prs = @($json | ConvertFrom-Json)
	if ($prs.Count -eq 0) { return [pscustomobject]@{ status = "none"; number = $null; headOid = $null; endedAt = $null } }
	$open = $prs | Where-Object { $_.state -eq "OPEN" } | Select-Object -First 1
	if ($open) { return [pscustomobject]@{ status = "open"; number = $open.number; headOid = $open.headRefOid; endedAt = $null } }
	$merged = $prs | Where-Object { $_.state -eq "MERGED" } | Sort-Object mergedAt -Descending | Select-Object -First 1
	if ($merged) { return [pscustomobject]@{ status = "merged"; number = $merged.number; headOid = $merged.headRefOid; endedAt = [datetime]$merged.mergedAt } }
	$closed = $prs | Sort-Object closedAt -Descending | Select-Object -First 1
	return [pscustomobject]@{ status = "closed"; number = $closed.number; headOid = $closed.headRefOid; endedAt = [datetime]$closed.closedAt }
}

# Cette méthode permet de retirer un worktree T3 lorsque sa PR est terminée : arrête le Rojo qui tourne dans ce dossier ou
# tient le verrou Studio de la branche, libère Studio, puis `git worktree remove` sans force.
function Remove-T3Worktree($Wt) {
	$rojos = @(Get-CimInstance Win32_Process -Filter "Name = 'rojo.exe'" -ErrorAction SilentlyContinue |
		Where-Object { $_.CommandLine -and $_.CommandLine -like "*$($Wt.path)*" })
	$lockFile = Join-Path $RunDir "studio.lock"
	if (Test-Path $lockFile) {
		$lock = try { Get-Content -LiteralPath $lockFile -Raw | ConvertFrom-Json } catch { $null }
		if ($lock -and $lock.branch -eq $Wt.branch -and $lock.rojoPid) {
			$rojos += @(Get-CimInstance Win32_Process -Filter "ProcessId = $([int]$lock.rojoPid)" -ErrorAction SilentlyContinue | Where-Object { $_.Name -eq "rojo.exe" })
		}
	}
	foreach ($r in $rojos | Sort-Object ProcessId -Unique) {
		Stop-Process -Id $r.ProcessId -Force -ErrorAction SilentlyContinue
		Write-Host "Rojo arrêté (pid $($r.ProcessId))"
	}
	# Port de la tâche T3 : sans lui, la branche n'a pas de .port et le verrou ne serait pas retrouvé.
	& $WorktreeScript $Wt.branch -ReleaseStudio -Port 34973
	if ($LASTEXITCODE -ne 0) { throw "libération de Studio échouée : worktree gardé." }
	git -C $Root worktree remove $Wt.path
	if ($LASTEXITCODE -ne 0) { throw "worktree non supprimé (Rojo ou session encore dans le dossier ? modifications non commitées ?) : réessayé au prochain passage." }
	Write-Host "Worktree supprimé : $($Wt.path)"
}

$failed = 0
$worktrees = @(Get-ManagedWorktree)
if ($Branch) { $worktrees = @($worktrees | Where-Object { $_.branch -eq $Branch }) }
if ($worktrees.Count -eq 0) { Write-Host "Aucun worktree worktrees/sr64-* ni T3 à examiner." }
$here = (Get-Location).Path

foreach ($wt in $worktrees) {
	$name = Split-Path -Leaf $wt.path
	if (-not $wt.branch) { Write-Host "[$name] HEAD détaché : ignoré."; continue }
	$pr = Get-BranchPr $wt.branch
	if (-not $pr) { Write-Warning "[$name] gh pr list a échoué pour '$($wt.branch)' : ignoré."; $failed++; continue }
	$label = "[$name] '$($wt.branch)'"
	if ($pr.status -in "open", "none") {
		Write-Host "$label : PR $(if ($pr.status -eq 'open') { "#$($pr.number) ouverte" } else { 'absente' }), rien à faire."
		continue
	}
	# Le script ne supprime pas le dossier dans lequel il tourne (ni celui du shell appelant).
	if ($PSScriptRoot -like "$($wt.path)*" -or $here -like "$($wt.path)*") { Write-Host "$label : PR #$($pr.number) $($pr.status), mais c'est le worktree courant : ignoré."; continue }
	# Délai de grâce : l'agent merge puis continue parfois dans son worktree (doc, compte rendu) avant de fermer son thread.
	$age = (Get-Date) - $pr.endedAt.ToLocalTime()
	if ($age.TotalMinutes -lt $GraceMinutes) { Write-Host "$label : PR #$($pr.number) $($pr.status) il y a $([int]$age.TotalMinutes) min (< $GraceMinutes min) : repoussé."; continue }
	$dirty = @(git -C $wt.path status --porcelain)
	if ($dirty.Count -gt 0) { Write-Warning "$label : PR #$($pr.number) $($pr.status), mais $($dirty.Count) modification(s) non commitée(s) : refusé."; $failed++; continue }
	# Commits après la PR (mergée ou fermée) : la tâche a été reprise, le worktree sert encore.
	if ($wt.head -ne $pr.headOid) {
		Write-Host "$label : PR #$($pr.number) $($pr.status), mais la branche a des commits postérieurs à la PR : refusé (tâche reprise ?)."; continue
	}
	$deleteBranch = $pr.status -eq "merged"
	$plan = "arrêt de Rojo, libération de Studio, suppression du worktree" + $(if ($deleteBranch) { ", suppression de la branche locale" } else { " (branche gardée)" })
	if ($DryRun) { Write-Host "$label ($($wt.kind)) : PR #$($pr.number) $($pr.status) -> serait fait : $plan."; continue }
	if (-not $PSCmdlet.ShouldProcess("$label (PR #$($pr.number) $($pr.status))", $plan)) { continue }
	try {
		if ($wt.kind -eq "t3") { Remove-T3Worktree $wt } else { & $WorktreeScript $wt.branch -Remove }
		if ($deleteBranch) {
			git -C $Root branch -D $wt.branch
			if ($LASTEXITCODE -ne 0) { throw "branche locale non supprimée." }
			Write-Host "Branche locale supprimée : $($wt.branch)"
		}
	} catch { Write-Warning "$label : $($_.Exception.Message)"; $failed++ }
}

# États de Rojo sans worktree (worktree supprimé à la main) : signalés, jamais supprimés ici.
if (Test-Path $RunDir) {
	$known = @(Get-ManagedWorktree | Where-Object { $_.kind -eq "sr64" } | ForEach-Object { ($_.branch -replace "[/\\]", "-") })
	Get-ChildItem $RunDir -Filter "*.port" -File | Where-Object { $known -notcontains $_.BaseName } | ForEach-Object {
		Write-Host "État orphelin (aucun worktree) : worktrees/.run/$($_.BaseName).*"
	}
}
if ($failed -gt 0) { exit 1 }
