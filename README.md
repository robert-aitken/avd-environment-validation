# AVD Environment Validation Script

This project is a small reference implementation for automating repeatable Windows or Azure Virtual Desktop validation checks.

It uses generic public websites, common Windows commands, common developer tools, and example local paths so the script can be safely shared, tested, and adapted.

## Purpose

When a Windows desktop or Azure Virtual Desktop image is updated, the same checks often need to be repeated each time. Doing all of these checks manually can be slow, inconsistent, and difficult to evidence.

This script demonstrates a simple way to automate common validation checks and produce repeatable testing evidence.

The script checks examples such as:

- Website accessibility
- Command-line tools
- Installed applications
- Required folders
- Timezone
- Recycle Bin behaviour
- Manual checks that still need human confirmation
- CSV results output
- PowerShell log output

## What the Script Produces

Each run creates two evidence files in the folder where the script is run:

- `avd_test_results_YYYYMMDD_HHMMSS.csv`
- `avd_test_log_YYYYMMDD_HHMMSS.txt`

The CSV file is intended for structured review. The log file captures the terminal output from the run.

## How to Run

Copy the script to the desktop environment that you want to test, for example into the user's Documents folder.

Then run it from PowerShell:

```powershell
cd $env:USERPROFILE\Documents
.\avd-environment-validation.ps1
```

The script should be run inside the Windows or AVD environment being tested. Running it from another machine does not validate the target desktop session.

## Example Checks

The default example configuration checks:

### Websites

- Microsoft connectivity test
- GitHub
- Python

### Commands

- `git --version`
- `whoami`
- PowerShell version

### Installed Programs

- Visual Studio Code
- Git
- Notepad++

### Required Paths

- User Documents folder
- User Downloads folder

### Manual Checks

- Can sign into Teams
- Can open Outlook
- Can copy text in and out of the remote desktop session

## Recycle Bin Test

The Recycle Bin test creates a small temporary text file in the user's Documents folder, sends it to the Recycle Bin, and then checks whether the file can be found there.

This helps confirm that deleted profile files are going to the Recycle Bin as expected rather than being permanently removed immediately.

The test file name starts with:

```text
avd_recycle_bin_test_
```

## How to Change the Configuration

Most changes should be made near the top of the script.

### Change the Environment Label

```powershell
$environmentLabel = "Example AVD Desktop"
```

### Add a Website

Add a new item to `$websitesToCheck`:

```powershell
@{ Category = "Web Access"; CheckName = "Example website accessible"; Url = "https://example.com/" }
```

### Add a Command

Add a new item to `$commandsToCheck`:

```powershell
@{ Category = "Command Line"; CheckName = "node command works"; CommandName = "node"; Arguments = @("--version"); WorkingDirectory = ""; TimeoutSeconds = 30 }
```

### Add an Installed Program

Add a new item to `$installedProgramsToCheck`:

```powershell
@{ Category = "Installed Programs"; CheckName = "Example program installed"; NamePattern = "Example Program" }
```

### Add a Manual Check

Add a new item to `$manualChecks`:

```powershell
@{ Category = "Manual Checks"; CheckName = "Example manual check"; Details = "Confirm the expected behaviour manually" }
```

## Project Structure

```text
avd-environment-validation-script/
  README.md
  scripts/
    avd-environment-validation.ps1
  examples/
    example_avd_test_results.csv
    example_avd_test_log.txt
```

## Notes

This is a generic reference project. It does not include organisation-specific URLs, internal paths, private infrastructure names, credentials, or real environment configuration.

It is intended to show the validation pattern rather than represent a production-ready enterprise standard.
