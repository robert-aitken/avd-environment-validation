# User-editable configuration
$environmentLabel = "Example AVD Desktop"
$pauseWhenFinished = $true

$expectedTimeZone = "GMT Standard Time"

$requiredPaths = @(
    (Join-Path $env:USERPROFILE "Documents"),
    (Join-Path $env:USERPROFILE "Downloads")
)

$websitesToCheck = @(
    @{ Category = "Web Access"; CheckName = "Microsoft connectivity test accessible"; Url = "http://www.msftncsi.com/ncsi.txt" },
    @{ Category = "Web Access"; CheckName = "GitHub website accessible"; Url = "https://github.com/" },
    @{ Category = "Web Access"; CheckName = "Python website accessible"; Url = "https://www.python.org/" }
)

$commandsToCheck = @(
    @{ Category = "Command Line"; CheckName = "git command works"; CommandName = "git"; Arguments = @("--version"); WorkingDirectory = ""; TimeoutSeconds = 30 },
    @{ Category = "Command Line"; CheckName = "whoami command works"; CommandName = "whoami"; Arguments = @(); WorkingDirectory = ""; TimeoutSeconds = 30 },
    @{ Category = "Command Line"; CheckName = "PowerShell command works"; CommandName = "powershell"; Arguments = @("-NoProfile", "-Command", '$PSVersionTable.PSVersion.ToString()'); WorkingDirectory = ""; TimeoutSeconds = 30 }
)

$installedProgramsToCheck = @(
    @{ Category = "Installed Programs"; CheckName = "Visual Studio Code installed"; NamePattern = "Visual Studio Code" },
    @{ Category = "Installed Programs"; CheckName = "Git installed"; NamePattern = "Git" },
    @{ Category = "Installed Programs"; CheckName = "Notepad++ installed"; NamePattern = "Notepad++" }
)

$manualChecks = @(
    @{ Category = "Manual Checks"; CheckName = "Can sign into Teams"; Details = "Open Microsoft Teams and confirm sign-in works" },
    @{ Category = "Manual Checks"; CheckName = "Can open Outlook"; Details = "Open Microsoft Outlook and confirm it opens successfully" },
    @{ Category = "Manual Checks"; CheckName = "Copy in and copy out works"; Details = "Copy text into and out of the remote desktop session" }
)

# Runtime values
$scriptRunTimestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
$fileTimestamp = Get-Date -Format "yyyyMMdd_HHmmss"
$outputDirectory = Get-Location
$outputPath = Join-Path $outputDirectory "avd_test_results_$fileTimestamp.csv"
$logPath = Join-Path $outputDirectory "avd_test_log_$fileTimestamp.txt"
$runBy = $env:USERNAME
$computerName = $env:COMPUTERNAME
$results = @()
$resultSortOrder = 0
$transcriptStarted = $false

function Start-LogFile {
    try {
        Start-Transcript -Path $script:logPath -Force | Out-Null
        $script:transcriptStarted = $true
        Write-Host "Log file started: $script:logPath"
    }
    catch {
        $script:transcriptStarted = $false
        Write-Host "WARNING: Could not start log file: $($_.Exception.Message)"
    }
}

function Stop-LogFile {
    if ($script:transcriptStarted) {
        try {
            Write-Host "Log file exported to: $script:logPath"
            Stop-Transcript | Out-Null
        }
        catch {
            Write-Host "WARNING: Could not stop log file cleanly: $($_.Exception.Message)"
        }
    }
}

function Wait-BeforeClose {
    if ($script:pauseWhenFinished) {
        Write-Host ""
        Write-Host "Script finished. Press any key to close this window..."
        try {
            $null = $Host.UI.RawUI.ReadKey("NoEcho,IncludeKeyDown")
        }
        catch {
            Read-Host "Press Enter to close this window"
        }
    }
}

function Get-NextSortOrder {
    $script:resultSortOrder += 1
    return $script:resultSortOrder
}

function Add-Result {
    param (
        [string]$Category,
        [string]$CheckName,
        [string]$Status,
        [string]$Details,
        [string]$ManualTestRequired,
        [string]$WorkingDirectory = "",
        [string]$CommandOutput = "",
        [string]$Url = "",
        [string]$ExecutablePath = "",
        [int]$TimeoutSeconds = 0,
        [int]$SortOrder = 0
    )

    if ($SortOrder -eq 0) {
        $SortOrder = Get-NextSortOrder
    }

    $script:results += [pscustomobject]@{
        RunTimestamp = $script:scriptRunTimestamp
        EnvironmentLabel = $script:environmentLabel
        RunBy = $script:runBy
        ComputerName = $script:computerName
        Category = $Category
        CheckName = $CheckName
        Status = $Status
        Details = $Details
        ManualTestRequired = $ManualTestRequired
        Url = $Url
        WorkingDirectory = $WorkingDirectory
        ExecutablePath = $ExecutablePath
        TimeoutSeconds = $TimeoutSeconds
        CommandOutput = $CommandOutput
        SortOrder = $SortOrder
        TestedBy = ""
        ManualResult = ""
        Comments = ""
    }
}

function ConvertTo-SingleLineText {
    param ([object]$Value)

    if ($null -eq $Value) {
        return ""
    }

    return (($Value | Out-String).Trim() -replace "`r?`n", " | ")
}

function Get-ShortText {
    param (
        [string]$Value,
        [int]$MaximumLength = 3000
    )

    if ([string]::IsNullOrWhiteSpace($Value)) {
        return ""
    }

    if ($Value.Length -le $MaximumLength) {
        return $Value
    }

    return $Value.Substring(0, $MaximumLength) + "..."
}

function Write-ExpectedPathLine {
    param (
        [string]$Label,
        [string]$PathToCheck
    )

    if (-not [string]::IsNullOrWhiteSpace($PathToCheck) -and (Test-Path $PathToCheck)) {
        Write-Host "PASS Expecting $Label at: $PathToCheck"
    }
    else {
        Write-Host "FAIL Expecting $Label at: $PathToCheck"
    }
}

function Show-ExpectedPaths {
    Write-Host ""
    Write-Host "Expected paths and run context"
    Write-Host "Environment label: $script:environmentLabel"
    Write-Host "Run by: $script:runBy"
    Write-Host "Computer name: $script:computerName"
    Write-Host "Output folder: $script:outputDirectory"

    foreach ($requiredPath in $script:requiredPaths) {
        Write-ExpectedPathLine -Label "required path" -PathToCheck $requiredPath
    }

    Write-Host ""
}

function Resolve-ExecutablePath {
    param ([string]$ExecutablePath)

    if (Test-Path $ExecutablePath) {
        return (Resolve-Path $ExecutablePath).Path
    }

    $command = Get-Command $ExecutablePath -ErrorAction Stop

    if ($command.CommandType -eq "Alias") {
        $resolvedCommand = Get-Command $command.Definition -ErrorAction Stop
        return $resolvedCommand.Source
    }

    if ($command.CommandType -eq "Application" -and -not [string]::IsNullOrWhiteSpace($command.Source)) {
        return $command.Source
    }

    if ($command.CommandType -eq "ExternalScript" -and -not [string]::IsNullOrWhiteSpace($command.Source)) {
        return $command.Source
    }

    throw "Could not resolve executable path for command: $ExecutablePath"
}

function Invoke-CommandWithTimeout {
    param (
        [string]$ExecutablePath,
        [string[]]$Arguments,
        [string]$WorkingDirectory,
        [int]$TimeoutSeconds
    )

    $job = Start-Job -ScriptBlock {
        param (
            [string]$JobExecutablePath,
            [string[]]$JobArguments,
            [string]$JobWorkingDirectory
        )

        if (-not [string]::IsNullOrWhiteSpace($JobWorkingDirectory)) {
            Set-Location $JobWorkingDirectory
        }

        $jobOutput = & $JobExecutablePath @JobArguments 2>&1
        $jobExitCode = $LASTEXITCODE
        $jobErrors = $Error | Out-String

        [pscustomobject]@{
            ExitCode = $jobExitCode
            Output = ($jobOutput | Out-String)
            PowerShellErrors = $jobErrors
        }
    } -ArgumentList $ExecutablePath, $Arguments, $WorkingDirectory

    try {
        $completedJob = Wait-Job -Job $job -Timeout $TimeoutSeconds

        if ($null -eq $completedJob) {
            Stop-Job -Job $job -ErrorAction SilentlyContinue
            Remove-Job -Job $job -Force -ErrorAction SilentlyContinue

            return [pscustomobject]@{
                TimedOut = $true
                ExitCode = -1
                Output = ""
                HadPowerShellError = $false
            }
        }

        $receivedResult = Receive-Job -Job $job
        $childJobErrors = $job.ChildJobs[0].Error | Out-String

        if ($receivedResult) {
            $combinedOutput = "$($receivedResult.Output)`n$($receivedResult.PowerShellErrors)`n$childJobErrors"
            $hadPowerShellError = -not [string]::IsNullOrWhiteSpace($receivedResult.PowerShellErrors) -or -not [string]::IsNullOrWhiteSpace($childJobErrors)

            return [pscustomobject]@{
                TimedOut = $false
                ExitCode = $receivedResult.ExitCode
                Output = $combinedOutput
                HadPowerShellError = $hadPowerShellError
            }
        }

        return [pscustomobject]@{
            TimedOut = $false
            ExitCode = 1
            Output = $childJobErrors
            HadPowerShellError = -not [string]::IsNullOrWhiteSpace($childJobErrors)
        }
    }
    finally {
        Remove-Job -Job $job -Force -ErrorAction SilentlyContinue
    }
}

function Test-TimeZone {
    $sortOrder = Get-NextSortOrder
    $actualTimeZone = (Get-TimeZone).Id

    if ($actualTimeZone -eq $script:expectedTimeZone) {
        Add-Result -Category "System" -CheckName "Timezone" -Status "PASS" -Details $actualTimeZone -ManualTestRequired "No" -SortOrder $sortOrder
    }
    else {
        Add-Result -Category "System" -CheckName "Timezone" -Status "FAIL" -Details "Expected $script:expectedTimeZone but found $actualTimeZone" -ManualTestRequired "No" -SortOrder $sortOrder
    }
}

function Test-RequiredPath {
    param ([string]$RequiredPath)

    $sortOrder = Get-NextSortOrder
    $checkName = "$RequiredPath path visible"

    if (Test-Path $RequiredPath) {
        Add-Result -Category "File System" -CheckName $checkName -Status "PASS" -Details "$RequiredPath exists" -ManualTestRequired "No" -SortOrder $sortOrder
    }
    else {
        Add-Result -Category "File System" -CheckName $checkName -Status "FAIL" -Details "$RequiredPath not found" -ManualTestRequired "No" -SortOrder $sortOrder
    }
}

function Test-RecycleBinForProfileFiles {
    $sortOrder = Get-NextSortOrder
    $documentsPath = [Environment]::GetFolderPath("MyDocuments")
    $testFileName = "avd_recycle_bin_test_$script:fileTimestamp.txt"
    $testFilePath = Join-Path $documentsPath $testFileName

    Write-Host ""
    Write-Host "Testing Recycle Bin for profile files"
    Write-Host "Test file: $testFilePath"

    try {
        if (-not (Test-Path $documentsPath)) {
            Add-Result -Category "File System" -CheckName "Recycle Bin available for profile files" -Status "FAIL" -Details "Documents folder not found: $documentsPath" -ManualTestRequired "No" -SortOrder $sortOrder
            Write-Host "FAIL: Documents folder not found"
            return
        }

        Set-Content -Path $testFilePath -Value "AVD Recycle Bin test created at $script:scriptRunTimestamp" -Encoding UTF8
        Add-Type -AssemblyName Microsoft.VisualBasic

        [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile(
            $testFilePath,
            [Microsoft.VisualBasic.FileIO.UIOption]::OnlyErrorDialogs,
            [Microsoft.VisualBasic.FileIO.RecycleOption]::SendToRecycleBin
        )

        Start-Sleep -Seconds 2

        $shellApplication = New-Object -ComObject Shell.Application
        $recycleBin = $shellApplication.NameSpace(10)
        $matchingRecycleBinItem = $null

        foreach ($recycleBinItem in $recycleBin.Items()) {
            if ($recycleBinItem.Name -eq $testFileName) {
                $matchingRecycleBinItem = $recycleBinItem
                break
            }
        }

        if ($matchingRecycleBinItem) {
            Add-Result -Category "File System" -CheckName "Recycle Bin available for profile files" -Status "PASS" -Details "Test file was moved to Recycle Bin: $testFileName" -ManualTestRequired "No" -SortOrder $sortOrder
            Write-Host "PASS: Test file was moved to Recycle Bin"
        }
        else {
            Add-Result -Category "File System" -CheckName "Recycle Bin available for profile files" -Status "FAIL" -Details "Test file was not found in Recycle Bin: $testFileName" -ManualTestRequired "No" -SortOrder $sortOrder
            Write-Host "FAIL: Test file was not found in Recycle Bin"
        }
    }
    catch {
        Add-Result -Category "File System" -CheckName "Recycle Bin available for profile files" -Status "FAIL" -Details $_.Exception.Message -ManualTestRequired "No" -SortOrder $sortOrder
        Write-Host "FAIL: $($_.Exception.Message)"
    }
    finally {
        if (Test-Path $testFilePath) {
            Remove-Item -Path $testFilePath -Force -ErrorAction SilentlyContinue
        }
    }
}

function Test-CommandWorks {
    param (
        [string]$Category,
        [string]$CheckName,
        [string]$CommandName,
        [string[]]$Arguments,
        [string]$WorkingDirectory,
        [int]$TimeoutSeconds
    )

    $sortOrder = Get-NextSortOrder
    $resolvedExecutablePath = ""

    Write-Host ""
    Write-Host "Running: $CommandName $($Arguments -join ' ')"
    Write-Host "Timeout seconds: $TimeoutSeconds"

    if (-not [string]::IsNullOrWhiteSpace($WorkingDirectory)) {
        Write-Host "Working directory: $WorkingDirectory"
    }

    try {
        if (-not [string]::IsNullOrWhiteSpace($WorkingDirectory) -and -not (Test-Path $WorkingDirectory)) {
            Add-Result -Category $Category -CheckName $CheckName -Status "FAIL" -Details "Working directory not found: $WorkingDirectory" -ManualTestRequired "No" -WorkingDirectory $WorkingDirectory -TimeoutSeconds $TimeoutSeconds -SortOrder $sortOrder
            Write-Host "FAIL: Working directory not found"
            return
        }

        $resolvedExecutablePath = Resolve-ExecutablePath -ExecutablePath $CommandName
        Write-Host "Executable path: $resolvedExecutablePath"

        $commandResult = Invoke-CommandWithTimeout -ExecutablePath $resolvedExecutablePath -Arguments $Arguments -WorkingDirectory $WorkingDirectory -TimeoutSeconds $TimeoutSeconds

        $outputText = ConvertTo-SingleLineText -Value $commandResult.Output
        $shortOutputText = Get-ShortText -Value $outputText

        if (-not [string]::IsNullOrWhiteSpace($shortOutputText)) {
            Write-Host $shortOutputText
        }

        if ($commandResult.TimedOut) {
            $details = "Command timed out after $TimeoutSeconds seconds"

            if (-not [string]::IsNullOrWhiteSpace($shortOutputText)) {
                $details = "$details. $shortOutputText"
            }

            Add-Result -Category $Category -CheckName $CheckName -Status "FAIL" -Details $details -ManualTestRequired "No" -WorkingDirectory $WorkingDirectory -ExecutablePath $resolvedExecutablePath -TimeoutSeconds $TimeoutSeconds -CommandOutput $shortOutputText -SortOrder $sortOrder
            Write-Host "FAIL: Command timed out after $TimeoutSeconds seconds"
            return
        }

        if ($commandResult.HadPowerShellError) {
            $details = $shortOutputText

            if ([string]::IsNullOrWhiteSpace($details)) {
                $details = "PowerShell error occurred while running command"
            }

            Add-Result -Category $Category -CheckName $CheckName -Status "FAIL" -Details $details -ManualTestRequired "No" -WorkingDirectory $WorkingDirectory -ExecutablePath $resolvedExecutablePath -TimeoutSeconds $TimeoutSeconds -CommandOutput $shortOutputText -SortOrder $sortOrder
            Write-Host "FAIL: PowerShell error occurred while running command"
            return
        }

        if ($commandResult.ExitCode -eq 0) {
            $details = $shortOutputText

            if ([string]::IsNullOrWhiteSpace($details)) {
                $details = "Command completed successfully"
            }

            Add-Result -Category $Category -CheckName $CheckName -Status "PASS" -Details $details -ManualTestRequired "No" -WorkingDirectory $WorkingDirectory -ExecutablePath $resolvedExecutablePath -TimeoutSeconds $TimeoutSeconds -CommandOutput $shortOutputText -SortOrder $sortOrder
        }
        else {
            $details = "Exit code $($commandResult.ExitCode)"

            if (-not [string]::IsNullOrWhiteSpace($shortOutputText)) {
                $details = "$details. $shortOutputText"
            }

            Add-Result -Category $Category -CheckName $CheckName -Status "FAIL" -Details $details -ManualTestRequired "No" -WorkingDirectory $WorkingDirectory -ExecutablePath $resolvedExecutablePath -TimeoutSeconds $TimeoutSeconds -CommandOutput $shortOutputText -SortOrder $sortOrder
            Write-Host "FAIL: Exit code $($commandResult.ExitCode)"
        }
    }
    catch {
        Add-Result -Category $Category -CheckName $CheckName -Status "FAIL" -Details $_.Exception.Message -ManualTestRequired "No" -WorkingDirectory $WorkingDirectory -ExecutablePath $resolvedExecutablePath -TimeoutSeconds $TimeoutSeconds -CommandOutput $_.Exception.Message -SortOrder $sortOrder
        Write-Host "FAIL: $($_.Exception.Message)"
    }
}

function Test-WebsiteAccessible {
    param (
        [string]$Category,
        [string]$CheckName,
        [string]$Url
    )

    $sortOrder = Get-NextSortOrder

    Write-Host ""
    Write-Host "Testing website: $CheckName"
    Write-Host $Url

    try {
        $response = Invoke-WebRequest -Uri $Url -UseBasicParsing -TimeoutSec 30 -ErrorAction Stop
        $statusCode = [int]$response.StatusCode
        $details = "HTTP $statusCode - $Url"

        if ($statusCode -ge 200 -and $statusCode -lt 400) {
            Add-Result -Category $Category -CheckName $CheckName -Status "PASS" -Details $details -ManualTestRequired "No" -Url $Url -SortOrder $sortOrder
            Write-Host "PASS: $details"
        }
        else {
            Add-Result -Category $Category -CheckName $CheckName -Status "FAIL" -Details $details -ManualTestRequired "No" -Url $Url -SortOrder $sortOrder
            Write-Host "FAIL: $details"
        }
    }
    catch {
        $details = "$($_.Exception.Message) - $Url"
        Add-Result -Category $Category -CheckName $CheckName -Status "FAIL" -Details $details -ManualTestRequired "No" -Url $Url -SortOrder $sortOrder
        Write-Host "FAIL: $details"
    }
}

function Get-InstalledProgramNames {
    $registryPaths = @(
        "HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*",
        "HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*",
        "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*"
    )

    $programNames = foreach ($registryPath in $registryPaths) {
        Get-ItemProperty $registryPath -ErrorAction SilentlyContinue |
            Where-Object { $_.DisplayName } |
            Select-Object -ExpandProperty DisplayName
    }

    return $programNames | Sort-Object -Unique
}

function Test-InstalledProgram {
    param (
        [string]$Category,
        [string]$CheckName,
        [string]$NamePattern,
        [string[]]$InstalledProgramNames
    )

    $sortOrder = Get-NextSortOrder
    $matchingProgram = $InstalledProgramNames | Where-Object { $_ -like "*$NamePattern*" } | Select-Object -First 1

    if ($matchingProgram) {
        Add-Result -Category $Category -CheckName $CheckName -Status "PASS" -Details $matchingProgram -ManualTestRequired "No" -SortOrder $sortOrder
    }
    else {
        Add-Result -Category $Category -CheckName $CheckName -Status "FAIL" -Details "No installed program matched pattern: $NamePattern" -ManualTestRequired "No" -SortOrder $sortOrder
    }
}

function Add-ManualChecks {
    foreach ($manualCheck in $script:manualChecks) {
        $sortOrder = Get-NextSortOrder

        Add-Result -Category $manualCheck.Category -CheckName $manualCheck.CheckName -Status "MANUAL" -Details $manualCheck.Details -ManualTestRequired "Yes" -SortOrder $sortOrder
    }
}

function Get-SortedResults {
    $statusOrder = @{
        FAIL = 1
        PASS = 2
        MANUAL = 3
    }

    return $script:results | Sort-Object @{ Expression = { $statusOrder[$_.Status] } }, SortOrder
}

function Show-Summary {
    $passCount = @($script:results | Where-Object { $_.Status -eq "PASS" }).Count
    $failCount = @($script:results | Where-Object { $_.Status -eq "FAIL" }).Count
    $manualCount = @($script:results | Where-Object { $_.Status -eq "MANUAL" }).Count

    Write-Host ""
    Write-Host "AVD validation complete"
    Write-Host "Environment label: $script:environmentLabel"
    Write-Host "Run timestamp: $script:scriptRunTimestamp"
    Write-Host "Run by: $script:runBy"
    Write-Host "Computer name: $script:computerName"
    Write-Host ""
    Write-Host "FAIL: $failCount"
    Write-Host "PASS: $passCount"
    Write-Host "MANUAL: $manualCount"
    Write-Host ""
}

function Export-Results {
    Get-SortedResults | Export-Csv -Path $script:outputPath -NoTypeInformation -Encoding UTF8
    Write-Host "CSV exported to: $script:outputPath"
}

function Invoke-Main {
    Show-ExpectedPaths

    Test-TimeZone

    foreach ($requiredPath in $script:requiredPaths) {
        Test-RequiredPath -RequiredPath $requiredPath
    }

    Test-RecycleBinForProfileFiles

    foreach ($commandToCheck in $script:commandsToCheck) {
        Test-CommandWorks -Category $commandToCheck.Category -CheckName $commandToCheck.CheckName -CommandName $commandToCheck.CommandName -Arguments $commandToCheck.Arguments -WorkingDirectory $commandToCheck.WorkingDirectory -TimeoutSeconds $commandToCheck.TimeoutSeconds
    }

    foreach ($websiteToCheck in $script:websitesToCheck) {
        Test-WebsiteAccessible -Category $websiteToCheck.Category -CheckName $websiteToCheck.CheckName -Url $websiteToCheck.Url
    }

    $installedProgramNames = Get-InstalledProgramNames

    foreach ($installedProgramToCheck in $script:installedProgramsToCheck) {
        Test-InstalledProgram -Category $installedProgramToCheck.Category -CheckName $installedProgramToCheck.CheckName -NamePattern $installedProgramToCheck.NamePattern -InstalledProgramNames $installedProgramNames
    }

    Add-ManualChecks

    Show-Summary

    Get-SortedResults | Format-Table Status, Category, CheckName, Details -AutoSize

    Export-Results

    Write-Host ""
    Write-Host "Next steps:"
    Write-Host "1. Open the CSV file."
    Write-Host "2. Review any FAIL rows."
    Write-Host "3. Complete the MANUAL rows."
    Write-Host "4. Fill in TestedBy, ManualResult, and Comments."
    Write-Host "5. Save the CSV as testing evidence."
    Write-Host ""
    Write-Host "Evidence files:"
    Write-Host "CSV: $script:outputPath"
    Write-Host "Log: $script:logPath"
}

try {
    Start-LogFile
    Invoke-Main
}
finally {
    Stop-LogFile
    Wait-BeforeClose
}
