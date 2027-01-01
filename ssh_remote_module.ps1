# ================================================================
# CodeReady - managing Linux and macOS machines over SSH (Windows side)
# ================================================================
# Dot-sourced by codeready.ps1, not standalone. Uses the ssh.exe and scp.exe
# that come with Windows 10 and 11. The other machine runs its own copy of
# codeready.sh, which is deleted there afterwards.
# ================================================================

$script:RemoteMode = $false
$script:Remote = @{ host = ""; user = ""; port = 22; key = ""; auth = "key"; jump = ""; strict = $false }

function Get-HostsFile { return Join-Path (Join-Path $HOME ".codeready") "remote-hosts.json" }     # shared with the GUI
function Get-SavedHosts {
    $f = Get-HostsFile
    if (-not (Test-Path $f)) { return @() }
    try { return @([IO.File]::ReadAllText($f, [Text.Encoding]::UTF8) | ConvertFrom-Json | ForEach-Object { $_ }) } catch { return @() }
}
function Set-SavedHosts($list) {
    $f = Get-HostsFile
    New-Item -ItemType Directory -Force (Split-Path $f) | Out-Null
    # Always a list, also with one machine in it, and without a byte order mark
    $json = "[" + ((@($list) | ForEach-Object { $_ | ConvertTo-Json -Depth 3 -Compress }) -join ",`n") + "]"
    [IO.File]::WriteAllText($f, $json, (New-Object Text.UTF8Encoding($false)))
}

function Test-RemoteSettings {
    $r = $script:Remote
    # A host called "-oProxyCommand=..." would be read by ssh as an option
    if ($r.host -notmatch '^[A-Za-z0-9_.:%][A-Za-z0-9_.:%-]*$') { Write-Fail "`"$($r.host)`" is not a host name."; return $false }
    if ($r.user -and $r.user -notmatch '^[A-Za-z0-9_.][A-Za-z0-9_.-]*$') { Write-Fail "`"$($r.user)`" is not a user name."; return $false }
    if ($r.jump -and $r.jump -notmatch '^[A-Za-z0-9_.][A-Za-z0-9_.@:,%-]*$') { Write-Fail "`"$($r.jump)`" is not a jump host."; return $false }
    $port = 0
    if (-not [int]::TryParse("$($r.port)", [ref]$port) -or $port -lt 1 -or $port -gt 65535) { Write-Fail "`"$($r.port)`" is not a port."; return $false }
    if (-not (Get-Command ssh -ErrorAction SilentlyContinue)) { Write-Fail "The ssh program is missing. Settings > Apps > Optional features > OpenSSH Client."; return $false }
    return $true
}

function Get-SshOptions($portFlag) {
    $r = $script:Remote
    $o = @("-o", "ConnectTimeout=12", "-o", "ServerAliveInterval=30", "-o", ("StrictHostKeyChecking=" + $(if ($r.strict) { "yes" } else { "accept-new" })), $portFlag, "$($r.port)")
    if ($r.jump) { $o += @("-J", $r.jump) }
    if ($r.auth -eq "key" -and $r.key) { $o += @("-i", $r.key.Replace("~", $HOME), "-o", "IdentitiesOnly=yes") }
    if ($r.auth -eq "password") { $o += @("-o", "PubkeyAuthentication=no") }
    return $o
}
function Get-RemoteTarget { if ($script:Remote.user) { return "$($script:Remote.user)@$($script:Remote.host)" } else { return $script:Remote.host } }

# Copies the scripts and runs codeready.sh over there. With a password, ssh
# asks for it twice: once to copy and once to run.
function Invoke-RemoteCodeReady($arguments, [switch]$Tty) {
    if (-not (Test-RemoteSettings)) { return 2 }
    $name = "codeready." + [guid]::NewGuid().ToString("N").Substring(0, 12)
    $local = Join-Path ([IO.Path]::GetTempPath()) $name
    New-Item -ItemType Directory $local | Out-Null
    try {
        foreach ($f in "codeready.sh", "definitions.sh") {
            $text = [IO.File]::ReadAllText((Join-Path $PSScriptRoot $f), [Text.Encoding]::UTF8).Replace("`r`n", "`n")
            [IO.File]::WriteAllText((Join-Path $local $f), $text, (New-Object Text.UTF8Encoding($false)))
        }
        $opt = Get-SshOptions "-P"; $target = Get-RemoteTarget
        & scp -q -r @opt $local "${target}:/tmp/" | Out-Null
        if ($LASTEXITCODE -ne 0) { Write-Fail "Could not reach $target. Check the host name, the port, and your key or password."; return 1 }
        $quoted = ($arguments | ForEach-Object { "'" + "$_".Replace("'", "") + "'" }) -join " "
        $command = "sh -c 'b=bash; for x in /opt/homebrew/bin/bash /usr/local/bin/bash; do [ -x `$x ] && b=`$x && break; done; `$b /tmp/$name/codeready.sh `"`$@`"; r=`$?; rm -rf /tmp/$name; exit `$r' codeready $quoted"
        # PowerShell before 7.3 drops inner double quotes unless they are escaped
        if ($PSVersionTable.PSVersion -lt [version]"7.3") { $command = $command.Replace('"', '\"') }
        $opt = Get-SshOptions "-p"; $flag = if ($Tty) { "-t" } else { "-T" }
        & ssh $flag @opt $target $command | Out-Host
        return $LASTEXITCODE
    } finally { Remove-Item $local -Recurse -Force -ErrorAction SilentlyContinue }
}

function Invoke-RemoteInteractive { Invoke-RemoteCodeReady @() -Tty | Out-Null }

function Read-NewHost {
    Write-SectionHeader "New machine"
    $r = $script:Remote
    $r.host = (Read-Host "  Host name or IP address").Trim(); if (-not $r.host) { return $false }
    $u = Read-Host "  User name [$([Environment]::UserName)]"; $r.user = if ($u) { $u.Trim() } else { [Environment]::UserName }
    $p = Read-Host "  Port [22]"; $r.port = if ($p) { $p.Trim() } else { 22 }
    switch (Read-Host "  Sign in with 1 SSH key, 2 SSH agent, 3 password [1]") {
        "2" { $r.auth = "agent" }
        "3" { $r.auth = "password" }
        default {
            $r.auth = "key"; $k = Join-Path $HOME ".ssh/id_ed25519"; if (-not (Test-Path $k)) { $k = Join-Path $HOME ".ssh/id_rsa" }
            $a = Read-Host "  Key file [$k]"; $r.key = if ($a) { $a.Trim('"', ' ') } else { $k }
            if (-not (Test-Path $r.key.Replace("~", $HOME))) { Write-Fail "There is no key at $($r.key)"; return $false }
        }
    }
    $r.jump = "$(Read-Host '  Jump host, if you need one (user@host)')".Trim()
    if (-not (Test-RemoteSettings)) { return $false }
    if (Read-Yes "Remember this machine? The password is never saved.") {
        $n = Read-Host "  Name [$($r.host)]"
        $entry = [ordered]@{ label = $(if ($n) { $n } else { $r.host }); host = $r.host; user = $r.user; port = [int]$r.port; key = $r.key; auth = $r.auth; jump = $r.jump; strict = [bool]$r.strict }
        Set-SavedHosts (@(Get-SavedHosts | Where-Object { -not ($_.host -eq $r.host -and $_.user -eq $r.user -and "$($_.port)" -eq "$($r.port)") }) + [pscustomobject]$entry)
        Write-Success "Saved"
    }
    return $true
}

function Select-Target {
    $script:RemoteMode = $false
    $saved = @(Get-SavedHosts)
    Write-SectionHeader "Which machine?"
    Write-Host "    1 This one"
    for ($i = 0; $i -lt $saved.Count; $i++) { Write-Host "    $($i + 2) $($saved[$i].label) " -NoNewline; Write-Host "$($saved[$i].user)@$($saved[$i].host)" -ForegroundColor DarkGray }
    Write-Host "    n Another one, over SSH"
    if ($saved.Count) { Write-Host "    d Forget a saved one" }
    Write-Host ""
    $c = "$(Read-Host '  Choice [1]')".Trim(); $n = 0
    if ($c -eq "n") { $script:RemoteMode = Read-NewHost }
    elseif ($c -eq "d") {
        if ([int]::TryParse((Read-Host "  Which number?"), [ref]$n) -and $n -ge 2 -and $n -le $saved.Count + 1) {
            Set-SavedHosts @(for ($i = 0; $i -lt $saved.Count; $i++) { if ($i -ne $n - 2) { $saved[$i] } }); Write-Success "Forgotten"
        }
        Select-Target
    }
    elseif ([int]::TryParse($c, [ref]$n) -and $n -ge 2 -and $n -le $saved.Count + 1) {
        foreach ($k in "host", "user", "port", "key", "auth", "jump", "strict") { $v = $saved[$n - 2].$k; if ($null -ne $v) { $script:Remote[$k] = $v } }
        $script:RemoteMode = $true
    }
}
