<#
.SYNOPSIS
  Installe (ou met à jour) la tâche planifiée Windows "SR64 worktree cleanup" qui lance sr64-worktree-cleanup.ps1
  toutes les 10 minutes et à l'ouverture de session, sans fenêtre (conhost --headless).
  Idempotent ; -Uninstall retire la tâche. À lancer depuis le checkout principal (le chemin du script y est figé).

.EXAMPLE
  .\scripts\install-cleanup-task.ps1
  .\scripts\install-cleanup-task.ps1 -Uninstall
#>
param([switch]$Uninstall)

$ErrorActionPreference = 'Stop'
$taskName = 'SR64 worktree cleanup'

if ($Uninstall) {
  Unregister-ScheduledTask -TaskName $taskName -Confirm:$false -ErrorAction SilentlyContinue
  Write-Host "Tâche '$taskName' retirée."
  return
}

# Toujours le script du checkout principal (à tenir à jour par pull), même lancé depuis un worktree.
$root = (Resolve-Path (Split-Path -Parent (git -C $PSScriptRoot rev-parse --path-format=absolute --git-common-dir))).Path
$script = Join-Path $root 'scripts\sr64-worktree-cleanup.ps1'
if (-not (Test-Path $script)) { throw "Script absent du checkout principal ($script) : y merger/puller la PR d'abord." }
$pwsh = (Get-Command pwsh).Source
# conhost --headless : pas de fenêtre qui clignote toutes les 10 minutes. -Confirm:$false : sans confirmation (automatisé).
$action = New-ScheduledTaskAction -Execute 'conhost.exe' -Argument "--headless `"$pwsh`" -NoProfile -NonInteractive -File `"$script`" -Confirm:`$false" -WorkingDirectory $root
$triggers = @(
  New-ScheduledTaskTrigger -AtLogOn -User $env:USERNAME
  New-ScheduledTaskTrigger -Once -At (Get-Date) -RepetitionInterval (New-TimeSpan -Minutes 10) -RepetitionDuration (New-TimeSpan -Days 3650)
)
$principal = New-ScheduledTaskPrincipal -UserId $env:USERNAME -LogonType Interactive
$settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable `
  -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Minutes 15)
Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $triggers -Settings $settings -Principal $principal `
  -Description 'Supprime les worktrees SR64 (script et T3) dont la PR est mergée ou fermée, arrête leur Rojo et libère Studio.' -Force | Out-Null
Write-Host "Tâche '$taskName' installée (toutes les 10 minutes et à l'ouverture de session)."
