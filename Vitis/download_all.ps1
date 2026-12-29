param(
    [string]$XsctPath = 'D:\Xilinx\Vitis\2023.1\bin\xsct.bat',
    [switch]$CheckOnly,
    [switch]$NoViewer
)
$ErrorActionPreference = 'Stop'
$projectRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..')).TrimEnd('\')
$scriptExit = 1
$createdDrive = $null
$logFile = $null
$oldTemp = $env:TEMP
$oldTmp = $env:TMP

function Get-Sha256([string]$Path) {
    $stream = [IO.File]::OpenRead($Path)
    $sha = [Security.Cryptography.SHA256]::Create()
    try { return ([BitConverter]::ToString($sha.ComputeHash($stream))).Replace('-', '') }
    finally { $stream.Dispose(); $sha.Dispose() }
}

function Get-SubstMappings {
    $map = @{}
    foreach ($line in @(& subst.exe)) {
        if ($line -match '^([A-Z]):\s*\\:\s*=>\s*(.+)$') {
            $map[$matches[1]] = $matches[2].Trim().TrimEnd('\')
        }
    }
    return $map
}

try {
    $inputs = [ordered]@{
        'PL BIT' = Join-Path $projectRoot 'Vivado\design_1_wrapper.bit'
        'PS ELF' = Join-Path $projectRoot 'Vitis\manual_build\an5642_single.elf'
        'PS INIT' = Join-Path $projectRoot 'Vitis\design_1_wrapper\hw\ps7_init.tcl'
        'XSCT SCRIPT' = Join-Path $PSScriptRoot 'download_all.tcl'
    }
    if (-not (Test-Path -LiteralPath $inputs['PS INIT'] -PathType Leaf)) {
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $archive = [IO.Compression.ZipFile]::OpenRead((Join-Path $PSScriptRoot 'design_1_wrapper.xsa'))
        try {
            $entry = $archive.GetEntry('ps7_init.tcl')
            if (-not $entry) { throw 'Missing ps7_init.tcl in hardware archive.' }
            $inputs['PS INIT'] = Join-Path $PSScriptRoot 'tmp\one_click\ps7_init.tcl'
            [void][IO.Directory]::CreateDirectory((Split-Path $inputs['PS INIT']))
            [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $inputs['PS INIT'], $true)
        } finally { $archive.Dispose() }
    }
    foreach ($name in $inputs.Keys) {
        $file = Get-Item -LiteralPath $inputs[$name] -ErrorAction Stop
        if ($file.Length -eq 0) { throw "Empty input: $($file.FullName)" }
        Write-Host ("{0}: {1}" -f $name, $file.FullName)
        Write-Host ("  SHA256={0}" -f (Get-Sha256 $file.FullName))
    }
    if (-not (Test-Path -LiteralPath $XsctPath -PathType Leaf)) {
        throw "XSCT 2023.1 not found: $XsctPath. Pass -XsctPath with your installation path."
    }
    $stream = [IO.File]::OpenRead($inputs['PS ELF'])
    try {
        $header = New-Object byte[] 20
        if ($stream.Read($header, 0, 20) -ne 20 -or
            $header[0] -ne 127 -or $header[1] -ne 69 -or $header[2] -ne 76 -or $header[3] -ne 70 -or
            $header[4] -ne 1 -or $header[5] -ne 1 -or $header[18] -ne 40 -or $header[19] -ne 0) {
            throw 'Application is not a 32-bit little-endian ARM ELF.'
        }
    } finally { $stream.Dispose() }

    $xsaFile = Join-Path $projectRoot 'Vitis\design_1_wrapper.xsa'
    if (Test-Path -LiteralPath $xsaFile -PathType Leaf) {
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $zip = [IO.Compression.ZipFile]::OpenRead($xsaFile)
        try {
            $bits = @($zip.Entries | Where-Object { $_.FullName -match '\.bit$' })
            if ($bits.Count -eq 1) {
                $embedded = $bits[0].Open()
                $sha = [Security.Cryptography.SHA256]::Create()
                try { $embeddedHash = ([BitConverter]::ToString($sha.ComputeHash($embedded))).Replace('-', '') }
                finally { $embedded.Dispose(); $sha.Dispose() }
                if ($embeddedHash -ne (Get-Sha256 $inputs['PL BIT'])) {
                    throw 'BIT differs from the embedded BIT in XSA. Rebuild/export matching hardware before downloading.'
                }
                Write-Host 'BIT_XSA_MATCH=1'
            } else { Write-Host 'XSA has no unique embedded BIT; cross-check skipped.' }
        } finally { $zip.Dispose() }
    }
    Write-Host 'INPUT_CHECK_OK: ARM ELF and required download files are present.'
    if ($CheckOnly) {
        Write-Host 'CHECK_ONLY_OK: no hw_server, JTAG, reset, programming or drive mapping performed.'
        $scriptExit = 0
    } else {
        $mappings = Get-SubstMappings
        $drive = $null
        foreach ($letter in @('Q','T','U','V','W','X','Y','Z')) {
            if ($mappings.ContainsKey($letter)) {
                if ($mappings[$letter] -ieq $projectRoot) { $drive = $letter; break }
                continue
            }
            if (Get-PSDrive -Name $letter -ErrorAction SilentlyContinue) { continue }
            & subst.exe ("{0}:" -f $letter) $projectRoot
            if ($LASTEXITCODE -ne 0) { continue }
            $current = Get-SubstMappings
            if (-not $current.ContainsKey($letter) -or $current[$letter] -ine $projectRoot) {
                throw "Cannot verify newly-created drive ${letter}:; stopping."
            }
            $createdDrive = $letter
            $drive = $letter
            break
        }
        if ($null -eq $drive) { throw 'No free short-path drive available. Existing mappings were not changed.' }
        $mappedRoot = '{0}:/' -f $drive
        $tempDirectory = Join-Path $projectRoot 'Vitis\tmp\one_click'
        New-Item -ItemType Directory -Path $tempDirectory -Force | Out-Null
        $env:TEMP = "${drive}:\Vitis\tmp\one_click"
        $env:TMP = $env:TEMP
        $logFile = Join-Path $tempDirectory ('download_' + (Get-Date -Format 'yyyyMMdd_HHmmss') + '_' + [guid]::NewGuid().ToString('N').Substring(0,6) + '.log')
        Write-Host 'The following step resets and starts the connected AX7021. Open UART at 115200 8N1.'
        Write-Host "LOG=$logFile"
        [IO.File]::WriteAllText($logFile, '', (New-Object Text.UTF8Encoding($false)))
        Push-Location ("${drive}:\Vitis")
        $oldErrorPreference = $ErrorActionPreference
        try {
            # Native stderr may contain normal tool progress; use the exit code
            # plus the explicit Tcl completion marker to determine success.
            $ErrorActionPreference = 'Continue'
            & $XsctPath "${drive}:/Vitis/download_all.tcl" $mappedRoot 2>&1 |
                ForEach-Object {
                    $line = $_.ToString()
                    Write-Host $line
                    [IO.File]::AppendAllText($logFile, $line + [Environment]::NewLine, (New-Object Text.UTF8Encoding($false)))
                }
            $xsctExit = $LASTEXITCODE
        } finally { $ErrorActionPreference = $oldErrorPreference; Pop-Location }
        if ($xsctExit -ne 0) { throw "XSCT exited with code $xsctExit. See $logFile" }
        if (-not [regex]::IsMatch([IO.File]::ReadAllText($logFile), '(?m)^AX7021_DOWNLOAD_OK\s*$')) {
            throw "XSCT did not report successful completion. See $logFile"
        }
        Write-Host 'DOWNLOAD_AND_START_OK: PL and PS application have been downloaded and started.' -ForegroundColor Green
        Write-Host 'Confirm the camera IDs, advancing frame counters and HDMI image separately.'
        $scriptExit = 0
    }
} catch {
    Write-Host ("ERROR: {0}" -f $_.Exception.Message) -ForegroundColor Red
    if ($logFile) { Write-Host "LOG=$logFile" }
    $scriptExit = 1
} finally {
    $env:TEMP = $oldTemp
    $env:TMP = $oldTmp
    if ($createdDrive) {
        $current = Get-SubstMappings
        if ($current.ContainsKey($createdDrive) -and $current[$createdDrive] -ieq $projectRoot) {
            & subst.exe ("{0}:" -f $createdDrive) /D
        }
    }
}
if ($scriptExit -eq 0 -and -not $CheckOnly -and -not $NoViewer -and $env:AX7021_NO_VIEWER -ne '1') {
    try {
        # Start only after TEMP and any owned SUBST mapping have been restored.
        # A separate hidden process keeps the viewer alive when this window closes.
        $viewerLauncher = Join-Path $projectRoot 'start_viewer.bat'
        if (-not (Test-Path -LiteralPath $viewerLauncher -PathType Leaf)) { throw "Viewer launcher missing: $viewerLauncher" }
        $viewerLogDir = Join-Path $projectRoot 'Vitis\tmp\viewer'
        New-Item -ItemType Directory -Path $viewerLogDir -Force | Out-Null
        $viewerLogId = (Get-Date -Format 'yyyyMMdd_HHmmss') + '_' + [guid]::NewGuid().ToString('N').Substring(0,6)
        Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\cmd.exe') `
            -ArgumentList ('/d /c ""{0}""' -f $viewerLauncher) `
            -WorkingDirectory $projectRoot -WindowStyle Hidden `
            -RedirectStandardOutput (Join-Path $viewerLogDir ($viewerLogId + '.log')) `
            -RedirectStandardError (Join-Path $viewerLogDir ($viewerLogId + '.err')) | Out-Null
        Write-Host 'VIEWER_LAUNCH_REQUESTED: http://127.0.0.1:8765/' -ForegroundColor Cyan
        Write-Host 'In OBS, start Virtual Camera. In the webpage, select OBS Virtual Camera and start preview.'
    } catch {
        # Keep a successful board download distinct from a viewer-launch failure.
        Write-Host ("VIEWER_START_FAILED: {0}" -f $_.Exception.Message) -ForegroundColor Yellow
        Write-Host 'Board download succeeded. Run start_viewer.bat manually to retry the webpage.'
    }
}
exit $scriptExit
