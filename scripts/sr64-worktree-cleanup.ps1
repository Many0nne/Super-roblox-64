# Nettoie les worktrees créés par sr64-worktree.ps1 (worktrees/sr64-*) dont la PR est terminée.
# Usage (depuis n'importe quel checkout du dépôt) :
#   .\scripts\sr64-worktree-cleanup.ps1 -DryRun               affiche ce qui serait fait, ne fait rien
#   .\scripts\sr64-worktree-cleanup.ps1                       demande confirmation avant chaque suppression
#   .\scripts\sr64-worktree-cleanup.ps1 -Confirm:$false       sans confirmation (usage automatisé)
#   .\scripts\sr64-worktree-cleanup.ps1 -Branch feature/12-x  un seul worktree
#
# État de la PR de la branche (gh pr list --head <branche> --state all) :
#   mergée            arrête Rojo, libère Studio s'il le tenait, supprime le worktree puis la branche locale
#   fermée sans merge arrête Rojo, libère Studio, supprime le worktree ; la branche locale est gardée
#   ouverte ou absente rien
# Jamais de force : un worktree avec des modifications non commitées est refusé, de même qu'une branche mergée dont la
# pointe n'est plus celle de la PR (commits après le merge). L'arrêt, la libération et la suppression passent par
# sr64-worktree.ps1 (-Remove). Les worktrees hors worktrees/sr64-* (ceux de T3) ne sont pas concernés.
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

# Cette fonction permet de lister les worktrees de worktrees/sr64-* avec leur branche lorsqu'on cherche ceux à nettoyer ;
# la branche vient de git (le nom du dossier perd les « / »).
function Get-ManagedWorktree {
	$out = git -C $Root worktree list --porcelain
	if ($LASTEXITCODE -ne 0) { throw "git worktree list a échoué." }
	$items = @(); $cur = $null
	foreach ($line in @($out) + @("")) {
		if ($line -like "worktree *") { $cur = [ordered]@{ path = ($line.Substring(9) -replace "/", "\"); branch = $null; head = $null } }
		elseif ($cur -and $line -like "HEAD *") { $cur.head = $line.Substring(5) }
		elseif ($cur -and $line -like "branch refs/heads/*") { $cur.branch = $line.Substring(18) }
		elseif ($cur -and $line -eq "") { $items += [pscustomobject]$cur; $cur = $null }
	}
	$items | Where-Object { (Split-Path -Parent $_.path) -ieq $WorktreesDir -and (Split-Path -Leaf $_.path) -like "sr64-*" }
}

# Cette fonction permet de résumer la PR d'une branche (open, merged, closed, none) lorsqu'on décide du sort du worktree ;
# $null si gh échoue (la décision est alors reportée, une erreur n'est pas une absence de PR).
function Get-BranchPr([string]$Name) {
	Push-Location $Root
	try { $json = gh pr list --head $Name --state all --json "number,state,mergedAt,headRefOid" --limit 20 } finally { Pop-Location }
	if ($LASTEXITCODE -ne 0) { return $null }
	$prs = @($json | ConvertFrom-Json)
	if ($prs.Count -eq 0) { return [pscustomobject]@{ status = "none"; number = $null; headOid = $null } }
	$open = $prs | Where-Object { $_.state -eq "OPEN" } | Select-Object -First 1
	if ($open) { return [pscustomobject]@{ status = "open"; number = $open.number; headOid = $open.headRefOid } }
	$merged = $prs | Where-Object { $_.state -eq "MERGED" } | Sort-Object mergedAt -Descending | Select-Object -First 1
	if ($merged) { return [pscustomobject]@{ status = "merged"; number = $merged.number; headOid = $merged.headRefOid } }
	$closed = $prs | Select-Object -First 1
	return [pscustomobject]@{ status = "closed"; number = $closed.number; headOid = $closed.headRefOid }
}

$failed = 0
$worktrees = @(Get-ManagedWorktree)
if ($Branch) { $worktrees = @($worktrees | Where-Object { $_.branch -eq $Branch }) }
if ($worktrees.Count -eq 0) { Write-Host "Aucun worktree worktrees/sr64-* à examiner." }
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
	$dirty = @(git -C $wt.path status --porcelain)
	if ($dirty.Count -gt 0) { Write-Warning "$label : PR #$($pr.number) $($pr.status), mais $($dirty.Count) modification(s) non commitée(s) : refusé."; $failed++; continue }
	$deleteBranch = $pr.status -eq "merged"
	if ($deleteBranch -and $wt.head -ne $pr.headOid) {
		Write-Warning "$label : PR #$($pr.number) mergée, mais la branche a des commits postérieurs à la PR : refusé."; $failed++; continue
	}
	$plan = "arrêt de Rojo, libération de Studio, suppression du worktree" + $(if ($deleteBranch) { ", suppression de la branche locale" } else { " (branche gardée)" })
	if ($DryRun) { Write-Host "$label : PR #$($pr.number) $($pr.status) -> serait fait : $plan."; continue }
	if (-not $PSCmdlet.ShouldProcess("$label (PR #$($pr.number) $($pr.status))", $plan)) { continue }
	try {
		& $WorktreeScript $wt.branch -Remove
		if ($deleteBranch) {
			git -C $Root branch -D $wt.branch
			if ($LASTEXITCODE -ne 0) { throw "branche locale non supprimée." }
			Write-Host "Branche locale supprimée : $($wt.branch)"
		}
	} catch { Write-Warning "$label : $($_.Exception.Message)"; $failed++ }
}

# États de Rojo sans worktree (worktree supprimé à la main) : signalés, jamais supprimés ici.
if (Test-Path $RunDir) {
	$known = @(Get-ManagedWorktree | ForEach-Object { ($_.branch -replace "[/\\]", "-") })
	Get-ChildItem $RunDir -Filter "*.port" -File | Where-Object { $known -notcontains $_.BaseName } | ForEach-Object {
		Write-Host "État orphelin (aucun worktree) : worktrees/.run/$($_.BaseName).*"
	}
}
if ($failed -gt 0) { exit 1 }
