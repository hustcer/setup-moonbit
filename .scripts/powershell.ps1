#!/usr/bin/env pwsh
# The published irm | iex command evaluates the installer in the caller's scope.
& {
  $oldErrorActionPreference = $ErrorActionPreference
  $oldPreference = $ProgressPreference
  $ErrorActionPreference = "Stop"
  $ProgressPreference = "SilentlyContinue"
  $installLock = $null
  $stageRoot = $null
  $stagingPaths = @()
  $publishingPath = $null
  $installationFailure = $null

  function Wait-MoonBitInstallationFailure {
    # -NonInteractive also applies when the process has a console. PowerShell
    # accepts abbreviated parameter names such as -NonI.
    $nonInteractive = @([System.Environment]::GetCommandLineArgs() | Where-Object {
      $_.Length -ge 5 -and "-NonInteractive".StartsWith($_, [System.StringComparison]::OrdinalIgnoreCase)
    }).Count -gt 0
    if ($nonInteractive -or $env:CI -or $Host.Name -ne "ConsoleHost" -or
        [Console]::IsInputRedirected -or [Console]::IsOutputRedirected) {
      return
    }

    Write-Warning "The installer has stopped. This window will stay open so you can read and copy the error message."
    Read-Host "Press Enter to finish the installer (a temporary PowerShell window may then close)" | Out-Null
  }

  # The installation lock gives one installer exclusive use of these scratch paths.
  function Remove-MoonBitStagingFiles([string[]]$Paths) {
    foreach ($path in $Paths) {
      if (-not (Test-Path -LiteralPath $path)) { continue }
      $item = Get-Item -LiteralPath $path -Force -ErrorAction Stop
      if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
        $item.Delete()
      } else {
        Remove-Item -LiteralPath $path -Force -Recurse -ErrorAction Stop
      }
    }
  }

  function Assert-MoonBitBackupIdle([string]$Backup) {
    $oldBin = Join-Path $backup 'bin'
    if ([IO.Directory]::Exists($oldBin)) {
      foreach ($image in Get-ChildItem -LiteralPath $oldBin -Recurse -File -Force -ErrorAction Stop) {
        if ($image.Extension -notin @('.exe', '.dll')) { continue }
        # A mapped executable denies write access. For a read-only file,
        # probe for other readers without modifying its attributes.
        if ($image.IsReadOnly) {
          [IO.File]::Open($image.FullName, 'Open', 'Read', 'None').Dispose()
        } else {
          [IO.File]::Open($image.FullName, 'Open', 'Write', 'ReadWrite, Delete').Dispose()
        }
      }
    }
  }

  function Remove-RetiredMoonBitInstallations([string]$StageRoot) {
    # A backup without its commit marker may hold the only copy for rollback.
    foreach ($marker in Get-ChildItem -LiteralPath $StageRoot -File -Filter 'backup-*.committed' -Force -ErrorAction Stop) {
      if ($marker.Name -notmatch '^backup-[0-9a-f]{32}\.committed$') { continue }
      $backup = Join-Path $StageRoot $marker.BaseName
      try {
        if ([IO.Directory]::Exists($backup)) {
          if ([IO.File]::GetAttributes($backup) -band [IO.FileAttributes]::ReparsePoint) { continue }
          # After commit, discard the rollback copies even while old binaries are running.
          foreach ($name in 'lib', 'include', 'share') {
            $path = Join-Path $backup $name
            try { Remove-MoonBitStagingFiles $path }
            catch { Write-Verbose "Retaining ${path} for a later cleanup: $_" }
          }
          Assert-MoonBitBackupIdle -Backup $backup
          Remove-Item -LiteralPath $backup -Recurse -Force -ErrorAction Stop
        }
        # A failed deletion leaves the marker in place for the next installer.
        Remove-Item -LiteralPath $marker.FullName -Force -ErrorAction Stop
      }
      catch {
        Write-Verbose "Retaining ${backup} for a later cleanup: $_"
      }
    }
  }

  function Expand-MoonBitArchive([string]$Uri, [string]$Archive, [string]$Destination) {
    Invoke-WebRequest -Uri $Uri -OutFile $Archive
    # Expand-Archive interprets brackets in DestinationPath as wildcards.
    Push-Location -LiteralPath $Destination
    try { Expand-Archive -LiteralPath $Archive -DestinationPath . }
    finally { Pop-Location }
  }

  function Merge-MoonBitBin([string]$MoonBin, [string]$NewBin, [string]$MergedBin) {
    if ([System.IO.Directory]::Exists($MoonBin)) {
      # Preserve user-installed tools and let the new package overwrite matching names.
      Copy-Item -LiteralPath $MoonBin -Destination $mergedBin -Recurse -Force
      Get-ChildItem -LiteralPath $newBin -Force |
        Copy-Item -Destination $mergedBin -Recurse -Force
      Remove-Item -LiteralPath $newBin -Recurse -Force
      [System.IO.Directory]::Move($mergedBin, $newBin)
    }

    # Both fresh installs and upgrades need moonx.exe linked to the new moon.exe.
    $newMoonx = Join-Path $newBin "moonx.exe"
    if (Test-Path -LiteralPath $newMoonx) {
      Remove-Item -LiteralPath $newMoonx -Force
    }
    Push-Location -LiteralPath $newBin
    try { New-Item -ItemType HardLink -Path 'moonx.exe' -Value 'moon.exe' | Out-Null }
    finally { Pop-Location }
  }

  function Restore-MoonBitToolchain([Collections.Stack]$RollbackMoves, [string]$BackupRoot) {
    # Enumerating a stack reverses the order of the completed moves.
    foreach ($move in $RollbackMoves) {
      [IO.Directory]::Move($move.From, $move.To)
    }
    # A complete rollback leaves this backup empty.
    [IO.Directory]::Delete($backupRoot)
  }

  try {
    if ($env:PROCESSOR_ARCHITECTURE -ne "AMD64" -and $env:PROCESSOR_ARCHITECTURE -ne "ARM64") {
      throw "MoonBit for Windows is currently only available for x86 64-bit && ARM 64-bit Windows."
    }

    if ($env:MOONBIT_INSTALL_VERSION) {
      $Version = $env:MOONBIT_INSTALL_VERSION
    }
    else {
      $Version = "latest"
    }
    $Version = $Version -replace '\+', '%2B'

    $InstallRoot = if ($env:MOON_TOOLCHAIN_ROOT) { $env:MOON_TOOLCHAIN_ROOT }
      elseif ($env:MOON_HOME) { $env:MOON_HOME }
      else { Join-Path $HOME '.moon' }
    $provider = $drive = $null
    $InstallRoot = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath(
      $InstallRoot, [ref]$provider, [ref]$drive)
    if ($provider.Name -ne 'FileSystem') { throw 'The toolchain installation directory must be a filesystem path.' }
    if (-not [IO.Directory]::GetParent($InstallRoot)) { throw 'Choose a toolchain directory below the filesystem root.' }
    $MoonBin = Join-Path $InstallRoot 'bin'

    $CLI_MOONBIT = "https://cli.moonbitlang.com"
    if ($env:MOONBIT_INSTALL_DEV) {
      $MoonbitUri = "$CLI_MOONBIT/binaries/$Version/moonbit-windows-x86_64-dev.zip"
    }
    else {
      $MoonbitUri = "$CLI_MOONBIT/binaries/$Version/moonbit-windows-x86_64.zip"
    }
    $CoreUri = "$CLI_MOONBIT/cores/core-$Version.zip"

    [void][System.IO.Directory]::CreateDirectory($InstallRoot)
    try {
      $installLock = [System.IO.File]::Open(
        (Join-Path $InstallRoot ".install.lock"),
        [System.IO.FileMode]::OpenOrCreate,
        [System.IO.FileAccess]::ReadWrite,
        [System.IO.FileShare]::None
      )
    }
    catch [System.IO.IOException] {
      throw "Another MoonBit installation is already running."
    }

    # Keep scratch and backups on the installation volume so directory moves stay local.
    $stage = [IO.Directory]::CreateDirectory((Join-Path $InstallRoot '.install'))
    if ($stage.Attributes -band [IO.FileAttributes]::ReparsePoint) {
      throw "The installation staging directory must not be a reparse point."
    }
    $stageRoot = $stage.FullName
    $newRoot = Join-Path $stageRoot 'new'
    $mergedBin = Join-Path $stageRoot 'merged-bin'
    $moonbitArchive = Join-Path $stageRoot 'moonbit.zip'
    $coreArchive = Join-Path $stageRoot 'core.zip'
    $stagingPaths = @($newRoot, $mergedBin, $moonbitArchive, $coreArchive)
    Remove-MoonBitStagingFiles $stagingPaths
    [void][IO.Directory]::CreateDirectory($newRoot)

    Write-Output "Downloading moonbit ..."
    Expand-MoonBitArchive -Uri $MoonbitUri -Archive $moonbitArchive -Destination $newRoot

    $newBin = Join-Path $newRoot "bin"
    $newLib = Join-Path $newRoot "lib"
    $newInclude = Join-Path $newRoot "include"
    $newMoon = Join-Path $newBin "moon.exe"
    if (
      -not [System.IO.File]::Exists($newMoon) -or
      -not [System.IO.File]::Exists((Join-Path $newBin 'moonc.exe')) -or
      -not [System.IO.Directory]::Exists($newLib) -or
      -not [System.IO.Directory]::Exists($newInclude)
    ) {
      throw "The downloaded MoonBit archive is incomplete."
    }

    Write-Output "Downloading core ..."
    Expand-MoonBitArchive -Uri $CoreUri -Archive $coreArchive -Destination $newLib

    $newCore = Join-Path $newLib "core"
    if (-not [System.IO.Directory]::Exists($newCore)) {
      throw "The downloaded MoonBit core archive is incomplete."
    }

    Merge-MoonBitBin -MoonBin $MoonBin -NewBin $newBin -MergedBin $mergedBin

    $rollbackMoves = [Collections.Stack]::new()
    $backupRoot = Join-Path $stageRoot ("backup-" + [guid]::NewGuid().ToString("N"))
    [void][IO.Directory]::CreateDirectory($backupRoot)
    try {
      # Withdraw bin first and publish it last. Old processes may keep running
      # from the backup while the new commands become visible at the public paths.
      $managedDirectories = @("bin", "lib", "include")
      if ([IO.Directory]::Exists((Join-Path $newRoot 'share')) -or
          [IO.Directory]::Exists((Join-Path $InstallRoot 'share'))) {
        $managedDirectories += 'share'
      }
      foreach ($name in $managedDirectories) {
        $publishingPath = Join-Path $InstallRoot $name
        if ([IO.File]::Exists($publishingPath)) {
          throw "Cannot replace file '$publishingPath' with a directory."
        }
        if ([IO.Directory]::Exists($publishingPath)) {
          $backup = Join-Path $backupRoot $name
          [IO.Directory]::Move($publishingPath, $backup)
          $rollbackMoves.Push([pscustomobject]@{ From = $backup; To = $publishingPath })
        }
      }
      foreach ($name in @("lib", "include", "share", "bin")) {
        $publishingPath = Join-Path $InstallRoot $name
        $staged = Join-Path $newRoot $name
        # Older releases have no share directory. Retire it on downgrade.
        if ($name -eq 'share' -and -not [IO.Directory]::Exists($staged)) { continue }
        [IO.Directory]::Move($staged, $publishingPath)
        $rollbackMoves.Push([pscustomobject]@{ From = $publishingPath; To = $staged })
      }
      $publishingPath = $null

      # Windows services can keep recently executed files open and block
      # moving bin. Run from the final paths while rollback is still possible.
      $installedMoon = Join-Path $MoonBin 'moon.exe'
      $installedCore = Join-Path $InstallRoot 'lib/core'
      Write-Output "Bundling core ..."
      $oldMoonHome = $env:MOON_HOME
      $oldToolchainRoot = $env:MOON_TOOLCHAIN_ROOT
      Push-Location -LiteralPath $installedCore
      try {
        # Let the installed moon find the SDK relative to its own executable.
        $env:MOON_HOME = $null
        $env:MOON_TOOLCHAIN_ROOT = $null
        & $installedMoon bundle --warn-list -a --all
        if ($LASTEXITCODE -ne 0) {
          throw "Failed to bundle MoonBit core."
        }
        & $installedMoon bundle --warn-list -a --target wasm-gc --quiet
        if ($LASTEXITCODE -ne 0) {
          throw "Failed to bundle MoonBit core for the wasm-gc target."
        }
      }
      finally {
        $env:MOON_HOME = $oldMoonHome
        $env:MOON_TOOLCHAIN_ROOT = $oldToolchainRoot
        Pop-Location
      }

      # Retire the backup only after both bundle commands succeed.
      [IO.File]::Create("$backupRoot.committed").Dispose()
    }
    catch {
      $publishFailure = $_
      Restore-MoonBitToolchain -RollbackMoves $rollbackMoves -BackupRoot $backupRoot
      throw $publishFailure
    }

    Get-ChildItem -LiteralPath $newRoot -Force -ErrorAction Continue |
      Copy-Item -Destination $InstallRoot -Force -ErrorAction Continue

    Write-Output "To verify the downloaded binaries, check https://www.moonbitlang.com/download#verifying-binaries for instructions."

    if ($env:MOON_HOME -or $env:MOON_TOOLCHAIN_ROOT) {
      Write-Output "MoonBit executable: $(Join-Path $MoonBin 'moon.exe')"
      return
    }

    if ($env:Path -split ';' -notcontains $MoonBin) {
      $currentPath = [System.Environment]::GetEnvironmentVariable("PATH", [System.EnvironmentVariableTarget]::User)
      [System.Environment]::SetEnvironmentVariable("PATH", "$MoonBin;$currentPath", [System.EnvironmentVariableTarget]::User)
      Write-Output "Added ~/.moon/bin to the PATH."
      Write-Output "Please restart your terminal to use moonbit."
    }
    else {
      Write-Output "Moonbit installed successfully."
    }

    Write-Output "To know how to add shell completions, run 'moon shell-completion --help'"
  }
  catch {
    $installationFailure = $_
    Write-Output "Install Failed:"
    if ($publishingPath) { Write-Output "Could not replace '$publishingPath'." }
    Write-Output $_.Exception.Message
    # Only Windows sharing and lock violations establish that a file is in use.
    $cause = $_.Exception.GetBaseException()
    if ($cause -is [IO.IOException] -and ($cause.HResult -band 0xffff) -in @(32, 33)) {
      Write-Output "Close any program using the affected file or directory and try again."
    }
  }
  finally {
    $ErrorActionPreference = $oldErrorActionPreference
    $ProgressPreference = $oldPreference
    if ($installLock) {
      try {
        Remove-MoonBitStagingFiles $stagingPaths
        if ($stageRoot) { Remove-RetiredMoonBitInstallations $stageRoot }
      }
      catch { Write-Warning "Could not clean up the installation staging directory: $_" }
      finally { $installLock.Dispose() }
    }
  }

  if ($installationFailure) {
    # Cleanup and lock release must finish before waiting. Unlike exit, throw
    # stops an irm | iex installation without closing the user's current shell.
    # An unhandled exception still gives powershell/pwsh -File an exit code of 1.
    Wait-MoonBitInstallationFailure
    throw $installationFailure
  }
}
