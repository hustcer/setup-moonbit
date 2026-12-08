#!/usr/bin/env pwsh
$oldErrorActionPreference = $ErrorActionPreference
$oldPreference = $ProgressPreference
$oldPath = $env:Path
$oldMoonHome = $env:MOON_HOME
$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"
$installLock = $null
$stageRoot = $null
$safeToClean = $true
$replacingInstallation = $false
$blockedImage = $null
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

function Get-MoonBitInUseMessage([System.Exception]$Failure, [string]$FileName) {
  while ($Failure.InnerException) {
    $Failure = $Failure.InnerException
  }
  if ($Failure -isnot [System.IO.IOException] -and $Failure -isnot [System.UnauthorizedAccessException]) {
    return $null
  }
  $nativeError = $Failure.HResult -band 0xffff
  if ($nativeError -notin @(5, 32, 33)) { return $null }
  $isSharingViolation = $nativeError -in @(32, 33)

  # Directory moves can fail before we reach the per-image checks. Inspect paths
  # rather than process names so another MoonBit installation is not blamed.
  $installationPrefix = $MoonHome.TrimEnd([System.IO.Path]::DirectorySeparatorChar) + [System.IO.Path]::DirectorySeparatorChar
  $programNames = @(
    foreach ($process in @(Get-Process -ErrorAction SilentlyContinue)) {
      try {
        $imagePath = $process.Path
        if ($imagePath -and $imagePath.StartsWith($installationPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
          [System.IO.Path]::GetFileName($imagePath)
        }
      }
      catch {
        # Processes owned by other users may not expose their executable path.
      }
    }
  )
  # Windows can report access denied for a directory containing a locked image.
  # Probe the images without changing them to distinguish this from an ACL error.
  if (-not $isSharingViolation -and $programNames.Count -eq 0 -and $nativeError -eq 5) {
    foreach ($image in @(Get-ChildItem -LiteralPath $MoonBin -Recurse -File -ErrorAction SilentlyContinue)) {
      if ($image.Extension -ine ".exe" -and $image.Extension -ine ".dll") { continue }
      $probe = $null
      try {
        $probe = [System.IO.File]::Open($image.FullName, 'Open', 'Write', 'ReadWrite, Delete')
      }
      catch {
        $probeFailure = $_.Exception
        while ($probeFailure.InnerException) { $probeFailure = $probeFailure.InnerException }
        if (($probeFailure.HResult -band 0xffff) -in @(32, 33)) {
          $isSharingViolation = $true
          $programNames += $image.Name
        }
      }
      finally {
        if ($probe) { $probe.Dispose() }
      }
    }
  }
  if (-not $isSharingViolation -and $programNames.Count -eq 0) {
    return $null
  }
  if ($FileName) {
    $programNames += $FileName
  }
  $programNames = @($programNames | Sort-Object -Unique)
  $message = "Cannot update MoonBit in '$MoonHome' because files are in use."
  if ($programNames.Count -gt 0) {
    $message += " Close the following programs and run the installer again: $($programNames -join ', ')."
  }
  else {
    $message += " Close any programs using this installation and run the installer again."
  }
  if ($programNames -contains "moon-lsp.exe") {
    $message += " For moon-lsp, close all VSCode windows that have a MoonBit project open before running the installer again."
  }
  return $message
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

  if ($env:MOON_HOME) {
    $MoonHome = $env:MOON_HOME
  }
  else {
    $MoonHome = Join-Path $HOME ".moon"
  }
  $MoonHome = [System.IO.Path]::GetFullPath($MoonHome)
  $MoonBin = Join-Path $MoonHome "bin"
  $MoonExe = "${MoonBin}\moon.exe"
  $MoonxExe = "${MoonBin}\moonx.exe"

  $CLI_MOONBIT = "https://cli.moonbitlang.com"
  if ($env:MOONBIT_INSTALL_DEV) {
    $MoonbitUri = "$CLI_MOONBIT/binaries/$Version/moonbit-windows-x86_64-dev.zip"
  }
  else {
    $MoonbitUri = "$CLI_MOONBIT/binaries/$Version/moonbit-windows-x86_64.zip"
  }
  $CoreUri = "$CLI_MOONBIT/cores/core-$Version.zip"

  [void][System.IO.Directory]::CreateDirectory($MoonHome)
  try {
    $installLock = [System.IO.File]::Open(
      (Join-Path $MoonHome ".install.lock"),
      [System.IO.FileMode]::OpenOrCreate,
      [System.IO.FileAccess]::ReadWrite,
      [System.IO.FileShare]::None
    )
  }
  catch [System.IO.IOException] {
    throw "Another MoonBit installation is already running."
  }

  # Staging inside MOON_HOME keeps publication moves on the same volume.
  $stageRoot = Join-Path $MoonHome (".install-" + [System.Guid]::NewGuid().ToString("N"))
  $newRoot = Join-Path $stageRoot "new"
  $backupRoot = Join-Path $stageRoot "backup"
  [void][System.IO.Directory]::CreateDirectory($newRoot)
  [void][System.IO.Directory]::CreateDirectory($backupRoot)

  Write-Output "Downloading moonbit ..."
  $moonbitArchive = Join-Path $stageRoot "moonbit.zip"
  Invoke-WebRequest -Uri $MoonbitUri -OutFile $moonbitArchive
  Expand-Archive -LiteralPath $moonbitArchive -DestinationPath $newRoot

  $newBin = Join-Path $newRoot "bin"
  $newLib = Join-Path $newRoot "lib"
  $newInclude = Join-Path $newRoot "include"
  $newMoon = Join-Path $newBin "moon.exe"
  if (
    -not [System.IO.File]::Exists($newMoon) -or
    -not [System.IO.Directory]::Exists($newLib) -or
    -not [System.IO.Directory]::Exists($newInclude)
  ) {
    throw "The downloaded MoonBit archive is incomplete."
  }

  Write-Output "Downloading core ..."
  $coreArchive = Join-Path $stageRoot "core.zip"
  Invoke-WebRequest -Uri $CoreUri -OutFile $coreArchive
  Expand-Archive -LiteralPath $coreArchive -DestinationPath $newLib

  $newCore = Join-Path $newLib "core"
  if (-not [System.IO.Directory]::Exists($newCore)) {
    throw "The downloaded MoonBit core archive is incomplete."
  }

  Write-Output "Bundling core ..."
  Push-Location $newCore
  try {
    $env:Path = $newBin
    $env:MOON_HOME = $newRoot
    & $newMoon bundle --warn-list -a --all
    if ($LASTEXITCODE -ne 0) {
      throw "Failed to bundle MoonBit core."
    }
    & $newMoon bundle --warn-list -a --target wasm-gc --quiet
    if ($LASTEXITCODE -ne 0) {
      throw "Failed to bundle MoonBit core for the wasm-gc target."
    }
  }
  finally {
    $env:Path = $oldPath
    $env:MOON_HOME = $oldMoonHome
    Pop-Location
  }

  # Copy the old bin first, then overlay the package. This preserves additional
  # user-installed binaries while letting bin publish as one directory.
  $replacingInstallation = $true
  $mergedBin = Join-Path $stageRoot "merged-bin"
  if ([System.IO.Directory]::Exists($MoonBin)) {
    Copy-Item -LiteralPath $MoonBin -Destination $mergedBin -Recurse -Force
  }
  else {
    [void][System.IO.Directory]::CreateDirectory($mergedBin)
  }
  Copy-Item -Path (Join-Path $newBin "*") -Destination $mergedBin -Recurse -Force
  Remove-Item -LiteralPath $newBin -Recurse -Force
  [System.IO.Directory]::Move($mergedBin, $newBin)

  # Copy-Item does not preserve hard links. Recreate moonx.exe after merging so
  # the published alias points at the newly downloaded moon.exe.
  $newMoonx = Join-Path $newBin "moonx.exe"
  if (Test-Path -LiteralPath $newMoonx) {
    Remove-Item -LiteralPath $newMoonx -Force
  }
  New-Item -ItemType HardLink -Path $newMoonx -Value $newMoon | Out-Null

  $directoryNames = @("lib", "include", "bin")
  $safeToClean = $false
  try {
    $imageHandles = @()
    try {
      # Withdraw public executables, then keep every old native image open until
      # the replacement bin is visible.
      if ([System.IO.Directory]::Exists($MoonBin)) {
        $oldBin = Join-Path $backupRoot "bin"
        [System.IO.Directory]::Move($MoonBin, $oldBin)
        foreach ($file in @(Get-ChildItem -LiteralPath $oldBin -Recurse -File)) {
          if ($file.Extension -ieq ".exe" -or $file.Extension -ieq ".dll") {
            try {
              $fileShare = [System.IO.FileShare]::None
              if ($file.Name -ieq "moon.exe" -or $file.Name -ieq "moonx.exe") {
                # These names may refer to the same file. Write sharing lets us
                # hold both handles while still denying the reads needed to run it.
                $fileShare = [System.IO.FileShare]::Write
              }
              $imageHandles += [System.IO.File]::Open(
                $file.FullName,
                [System.IO.FileMode]::Open,
                [System.IO.FileAccess]::Write,
                $fileShare
              )
            }
            catch {
              $blockedImage = $file.Name
              throw
            }
          }
        }
      }

      foreach ($name in @("lib", "include")) {
        $live = Join-Path $MoonHome $name
        if ([System.IO.File]::Exists($live)) {
          throw "Cannot replace file '$live' with a directory."
        }
        if ([System.IO.Directory]::Exists($live)) {
          [System.IO.Directory]::Move($live, (Join-Path $backupRoot $name))
        }
      }
      foreach ($name in $directoryNames) {
        [System.IO.Directory]::Move(
          (Join-Path $newRoot $name),
          (Join-Path $MoonHome $name)
        )
      }
    }
    finally {
      foreach ($handle in $imageHandles) {
        $handle.Dispose()
      }
    }
    $safeToClean = $true
  }
  catch {
    $publishFailure = $_
    foreach ($name in $directoryNames) {
      $live = Join-Path $MoonHome $name
      $backup = Join-Path $backupRoot $name
      $staged = Join-Path $newRoot $name
      if ([System.IO.Directory]::Exists($backup)) {
        if ([System.IO.Directory]::Exists($live)) {
          [System.IO.Directory]::Move($live, $staged)
        }
        [System.IO.Directory]::Move($backup, $live)
      }
      elseif (-not [System.IO.Directory]::Exists($staged) -and [System.IO.Directory]::Exists($live)) {
        [System.IO.Directory]::Move($live, $staged)
      }
    }
    $safeToClean = $true
    throw $publishFailure
  }

  Copy-Item -Path (Join-Path $newRoot "*") -Destination $MoonHome -Force -ErrorAction Continue
  $replacingInstallation = $false

  if ($env:Path -split ';' -notcontains $MoonBin) {
    $currentPath = [System.Environment]::GetEnvironmentVariable("PATH", [System.EnvironmentVariableTarget]::User)
    [System.Environment]::SetEnvironmentVariable("PATH", "$MoonBin;$currentPath", [System.EnvironmentVariableTarget]::User)
    Write-Output "Added ~/.moon/bin to the PATH."
    Write-Output "Please restart your terminal to use moonbit."
  }
  else {
    Write-Output "Moonbit installed successfully."
  }

  Write-Output "To verify the downloaded binaries, check https://www.moonbitlang.com/download#verifying-binaries for instructions."
  Write-Output "To know how to add shell completions, run 'moon shell-completion --help'"
}
catch {
  $installationFailure = $_
  Write-Output "Install Failed:"
  $inUseMessage = $null
  if ($replacingInstallation) {
    $inUseMessage = Get-MoonBitInUseMessage -Failure $_.Exception -FileName $blockedImage
  }
  if ($inUseMessage) {
    Write-Output $inUseMessage
  }
  else {
    Write-Output $_.Exception.Message
  }
}
finally {
  $ErrorActionPreference = $oldErrorActionPreference
  $env:Path = $oldPath
  $env:MOON_HOME = $oldMoonHome
  $ProgressPreference = $oldPreference
  if ($stageRoot -and $safeToClean -and [System.IO.Directory]::Exists($stageRoot)) {
    try {
      Remove-Item -LiteralPath $stageRoot -Recurse -Force
    }
    catch {
      Write-Warning "Failed to remove the installation staging directory."
    }
  }
  if ($installLock) {
    $installLock.Dispose()
  }
}

if ($installationFailure) {
  # Cleanup and lock release must finish before waiting. Unlike exit, throw
  # stops an irm | iex installation without closing the user's current shell.
  # An unhandled exception still gives powershell/pwsh -File an exit code of 1.
  Wait-MoonBitInstallationFailure
  throw $installationFailure
}
