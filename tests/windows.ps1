# Checks the Windows script without installing anything. Runs in the release
# workflow with Windows PowerShell 5.1, the version every Windows comes with.
$root = Split-Path $PSScriptRoot; $fails = 0
function Check($what, $ok) { if ($ok) { "ok    $what" } else { "FAIL  $what"; $script:fails++ } }
$shell = (Get-Process -Id $PID).Path
function Run { & $shell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root "codeready.ps1") @args 2>&1 | ForEach-Object { "$_" } }

foreach ($f in "codeready.ps1", "ssh_remote_module.ps1") {
    $errors = $null; [void][Management.Automation.Language.Parser]::ParseFile((Join-Path $root $f), [ref]$null, [ref]$errors)
    Check "$f parses" ($errors.Count -eq 0); $errors
    # Without a byte order mark, PowerShell 5.1 reads anything else as garbage
    Check "$f is plain ASCII" (-not ([IO.File]::ReadAllBytes((Join-Path $root $f)) | Where-Object { $_ -gt 127 } | Select-Object -First 1))
}
$scan = (Run --scan-json | Where-Object { $_ -like '{"version"*' }) | ConvertFrom-Json
Check "the scan is valid JSON with every program" ($scan.items.Count -gt 110 -and $scan.total -eq $scan.items.Count)
$keys = @($scan.items | ForEach-Object { $_.key })
$plan = Run --dry-run --install @keys
$bad = @($plan | Where-Object { $_ -match '^\s+x ' })
$bad
Check "only these have no installer on Windows: Ada, COBOL, Objective-C, Huawei Cloud" ($bad.Count -eq 4)
Check "no script errors" (-not ($plan | Where-Object { $_ -match 'At .*:\d+ char|CategoryInfo' }))
Run --install nonsense | Out-Null; Check "unknown key fails" ($LASTEXITCODE -eq 1)
Run --nonsense | Out-Null; Check "unknown option is refused" ($LASTEXITCODE -eq 2)
# exit 0 as well: otherwise the exit code of the last refused option remains
if ($fails) { "$fails failed."; exit 1 }
"All good."
exit 0
