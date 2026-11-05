param([switch]$Once)

$ErrorActionPreference = "Stop"

$audioDirectory = $PSScriptRoot
$indexPath = Join-Path $audioDirectory "index.json"
$subAudioDirectory = Join-Path $audioDirectory "Sub"
$subIndexPath = Join-Path $subAudioDirectory "index.json"
$supportedExtensions = @(".mp3", ".ogg", ".wav", ".m4a", ".aac")
$eventSources = @(
  "AudioIndex.Created",
  "AudioIndex.Changed",
  "AudioIndex.Deleted",
  "AudioIndex.Renamed"
)

function Test-SupportedAudioFile {
  param([string]$Name)

  return $supportedExtensions -contains [System.IO.Path]::GetExtension($Name).ToLowerInvariant()
}

function Write-AudioIndex {
  param(
    [string]$Path,
    [string[]]$Files
  )

  $json = ConvertTo-Json -InputObject $Files
  [System.IO.File]::WriteAllText(
    $Path,
    $json + [Environment]::NewLine,
    (New-Object System.Text.UTF8Encoding $false)
  )
}

function Update-AudioIndex {
  $mainFiles = @(
    Get-ChildItem -LiteralPath $audioDirectory -File |
      Where-Object { Test-SupportedAudioFile $_.Name } |
      Select-Object -ExpandProperty Name |
      Sort-Object
  )
  if (-not (Test-Path -LiteralPath $subAudioDirectory -PathType Container)) {
    New-Item -ItemType Directory -Path $subAudioDirectory | Out-Null
  }
  $minorFiles = @(
    Get-ChildItem -LiteralPath $subAudioDirectory -File |
      Where-Object { Test-SupportedAudioFile $_.Name } |
      Select-Object -ExpandProperty Name |
      Sort-Object
  )
  Write-AudioIndex -Path $indexPath -Files $mainFiles
  Write-AudioIndex -Path $subIndexPath -Files $minorFiles
  Write-Host "Updated audio/index.json with $($mainFiles.Count) main audio file(s)."
  Write-Host "Updated audio/Sub/index.json with $($minorFiles.Count) minor audio file(s)."
}

$watcher = New-Object System.IO.FileSystemWatcher
$watcher.Path = $audioDirectory
$watcher.Filter = "*"
$watcher.IncludeSubdirectories = $true
$watcher.NotifyFilter = [System.IO.NotifyFilters]::FileName -bor [System.IO.NotifyFilters]::LastWrite

foreach ($eventName in @("Created", "Changed", "Deleted", "Renamed")) {
  Register-ObjectEvent -InputObject $watcher -EventName $eventName -SourceIdentifier "AudioIndex.$eventName" | Out-Null
}

try {
  Update-AudioIndex
  if ($Once) {
    return
  }

  $watcher.EnableRaisingEvents = $true
  Write-Host "Watching $audioDirectory for audio file changes."

  while ($true) {
    $notification = Wait-Event -Timeout 1
    if ($null -eq $notification) {
      continue
    }

    Start-Sleep -Milliseconds 250
    $shouldUpdate = $false
    $pendingEvents = @(Get-Event | Where-Object { $eventSources -contains $_.SourceIdentifier })
    foreach ($pendingEvent in $pendingEvents) {
      $eventArgs = $pendingEvent.SourceEventArgs
      $names = @($eventArgs.Name)
      if ($eventArgs -is [System.IO.RenamedEventArgs]) {
        $names += $eventArgs.OldName
      }
      if ($names | Where-Object { $_ -and (Test-SupportedAudioFile $_) } | Select-Object -First 1) {
        $shouldUpdate = $true
      }
      Remove-Event -EventIdentifier $pendingEvent.EventIdentifier
    }

    if ($shouldUpdate) {
      Update-AudioIndex
    }
  }
}
finally {
  $watcher.EnableRaisingEvents = $false
  foreach ($eventSource in $eventSources) {
    Unregister-Event -SourceIdentifier $eventSource -ErrorAction SilentlyContinue
  }
  $watcher.Dispose()
}
