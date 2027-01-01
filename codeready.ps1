# ================================================================
# CodeReady v2.3.8
# Developer Environment Setup Tool (Windows)
# https://github.com/bayramkotan/CodeReady
#
#   codeready.bat                        interactive menu
#   .\codeready.ps1 --help               every option
#
# The list of programs and the profiles come from definitions.sh, the same
# file the Linux and macOS script reads. $Packages below only adds how each
# of them is installed on Windows.
# ================================================================

$ErrorActionPreference = "Continue"
$ProgressPreference = "SilentlyContinue"     # the progress bar makes downloads many times slower
$script:Version = "2.3.8"
$script:LogFile = if ($env:CODEREADY_LOG) { $env:CODEREADY_LOG } else { Join-Path $HOME "codeready_install.log" }
$script:InstalledItems = @()
$script:SkippedItems = @()
$script:UninstalledItems = @()
$script:FailedItems = @()
$script:LastError = ""
$script:Stream = $false      # --stream: live output plus "@@" progress lines (GUI)
$script:DryRun = $false      # --dry-run: print the commands, run nothing
$script:AssumeYes = $false

# ================================================================
# OUTPUT
# ================================================================
function Write-Log($msg) { if (-not $script:Stream -and -not $script:DryRun) { Add-Content -Path $script:LogFile -Value $msg -ErrorAction SilentlyContinue } }
function Write-Line($mark, $color, $msg) {
    if ($script:Stream) { [Console]::Out.WriteLine("  $mark $msg") }
    else { Write-Host "  $mark " -NoNewline -ForegroundColor $color; Write-Host $msg }
}
function Write-Step($msg)    { Write-Line ">" "Cyan" $msg }
function Write-Success($msg) { Write-Line "+" "Green" $msg; Write-Log "[OK] $msg" }
function Write-Fail($msg)    { Write-Line "x" "Red" $msg; Write-Log "[FAIL] $msg" }
function Write-Info($msg)    { if ($script:Stream) { [Console]::Out.WriteLine("    $msg") } else { Write-Host "    $msg" -ForegroundColor DarkGray } }
function Write-SectionHeader($title) {
    if ($script:Stream) { return }
    Write-Host ""; Write-Host "  $title" -ForegroundColor White; Write-Host ("  " + "-" * 62) -ForegroundColor DarkGray
}
function Write-Event($text)  { if ($script:Stream) { [Console]::Out.WriteLine("@@ $text") } }
function Write-Banner {
    Clear-Host
    Write-Host ""
    Write-Host "  <" -NoNewline -ForegroundColor Cyan; Write-Host "/" -NoNewline -ForegroundColor Green; Write-Host "> " -NoNewline -ForegroundColor Cyan
    Write-Host "CodeReady " -NoNewline -ForegroundColor White; Write-Host $script:Version -ForegroundColor DarkGray
    Write-Host "      Developer environment setup for Windows" -ForegroundColor DarkGray
}
function Read-Yes($question, $default = $true) {
    if ($script:AssumeYes) { return $true }
    $answer = Read-Host ("  ? $question " + $(if ($default) { "[Y/n]" } else { "[y/N]" }))
    if ([string]::IsNullOrWhiteSpace($answer)) { return $default }
    return $answer -match '^[Yy]'
}

# ================================================================
# CATALOG (from definitions.sh)
# ================================================================
$script:Catalog = [ordered]@{}
$script:Profiles = @()
$script:Versions = @{}
function Import-Catalog {
    $file = Join-Path $PSScriptRoot "definitions.sh"
    if (-not (Test-Path $file)) { Write-Fail "definitions.sh is missing. It belongs next to codeready.ps1."; exit 1 }
    foreach ($line in [IO.File]::ReadAllLines($file, [Text.Encoding]::UTF8)) {
        if ($line -match '^"((language|ide|framework|tool|cloud)\|.*)"$') {
            $f = $Matches[1].Split("|")
            if ($f[3].EndsWith(":linux")) { continue }
            $script:Catalog[$f[1]] = @{ Category = $f[0]; Key = $f[1]; Name = $f[2]; Flag = $f[4]; Source = $f[5]; Desc = $f[6]
                Commands = @($f[3].Split(":")[0].Split(",") | Where-Object { $_ }) }
        }
        elseif ($line -match '^"(\d+\|[^|]+\|[^|]+\|[a-z0-9 -]+)"$') {
            $f = $Matches[1].Split("|")
            $script:Profiles += @{ Id = [int]$f[0]; Name = $f[1]; Keys = $f[3].Split(" ") }
        }
        elseif ($line -match '^"([a-z0-9]+)\|([0-9. ]+)\|[^|]*"$') { $script:Versions[$Matches[1]] = $Matches[2].Split(" ") }
    }
}

# How each program is installed on Windows, in this order: winget, Scoop, Chocolatey.
# winget ids are checked against the microsoft/winget-pkgs repository.
#   v = winget id pattern for a chosen version, script = function below
$script:Packages = @{
    python = @{ winget = "Python.Python.3.15"; v = "Python.Python.{0}"; choco = "python" }
    nodejs = @{ winget = "OpenJS.NodeJS.LTS"; v = "OpenJS.NodeJS.{0}"; choco = "nodejs-lts" }
    java = @{ winget = "EclipseAdoptium.Temurin.25.JDK"; v = "EclipseAdoptium.Temurin.{0}.JDK"; choco = "temurin25" }
    csharp = @{ winget = "Microsoft.DotNet.SDK.10"; v = "Microsoft.DotNet.SDK.{0}"; choco = "dotnet-sdk" }
    cpp = @{ winget = "BrechtSanders.WinLibs.POSIX.UCRT"; scoop = "gcc"; choco = "mingw" }
    fortran = @{ winget = "BrechtSanders.WinLibs.POSIX.UCRT"; scoop = "gcc"; choco = "mingw" }
    go = @{ winget = "GoLang.Go"; scoop = "go"; choco = "golang" }
    rust = @{ winget = "Rustlang.Rustup"; scoop = "rustup"; choco = "rustup.install" }
    php = @{ winget = "PHP.PHP.8.6"; scoop = "php"; choco = "php" }
    ruby = @{ winget = "RubyInstallerTeam.RubyWithDevKit.4.0"; scoop = "ruby"; choco = "ruby" }
    kotlin = @{ scoop = "kotlin"; choco = "kotlinc" }
    swift = @{ winget = "Swift.Toolchain" }
    flutter = @{ scoop = "extras/flutter"; choco = "flutter" }
    dart = @{ winget = "Google.DartSDK"; scoop = "dart"; choco = "dart-sdk" }
    r = @{ winget = "RProject.R"; choco = "r.project" }
    julia = @{ winget = "Julialang.Julia"; choco = "julia" }
    zig = @{ winget = "zig.zig"; scoop = "zig"; choco = "zig" }
    lua = @{ winget = "DEVCOM.Lua"; scoop = "lua"; choco = "lua" }
    perl = @{ winget = "StrawberryPerl.StrawberryPerl"; choco = "strawberryperl" }
    scala = @{ scoop = "scala"; choco = "scala" }
    groovy = @{ scoop = "groovy"; choco = "groovy" }
    haskell = @{ scoop = "haskell"; choco = "ghc" }
    elixir = @{ winget = "Elixir.Elixir"; scoop = "elixir"; choco = "elixir" }
    erlang = @{ winget = "Erlang.ErlangOTP"; scoop = "erlang"; choco = "erlang" }
    gleam = @{ winget = "Gleam.Gleam"; scoop = "gleam" }
    ocaml = @{ scoop = "opam" }
    nim = @{ scoop = "nim"; choco = "nim" }
    crystal = @{ winget = "CrystalLang.Crystal"; scoop = "crystal" }
    d = @{ winget = "Dlang.DMD"; scoop = "ldc"; choco = "ldc" }
    v = @{ script = "Install-VLang" }
    wasm = @{ winget = "BytecodeAlliance.Wasmtime"; scoop = "wasmtime" }
    lisp = @{ scoop = "sbcl"; choco = "sbcl" }
    racket = @{ winget = "Racket.Racket"; scoop = "racket"; choco = "racket" }

    vscode = @{ winget = "Microsoft.VisualStudioCode"; choco = "vscode" }
    vscodium = @{ winget = "VSCodium.VSCodium"; choco = "vscodium" }
    cursor = @{ winget = "Anysphere.Cursor" }
    zed = @{ winget = "ZedIndustries.Zed" }
    windsurf = @{ winget = "CognitionAI.DevinDesktop" }
    antigravity = @{ winget = "Google.AntigravityIDE" }
    vs2026 = @{ winget = "Microsoft.VisualStudio.Community" }
    sublime = @{ winget = "SublimeHQ.SublimeText.4"; choco = "sublimetext4" }
    vim = @{ winget = "Neovim.Neovim"; scoop = "neovim"; choco = "neovim" }
    classicvim = @{ winget = "vim.vim"; scoop = "vim"; choco = "vim" }
    emacs = @{ winget = "GNU.Emacs"; choco = "emacs" }
    notepadpp = @{ winget = "Notepad++.Notepad++"; choco = "notepadplusplus" }
    intellij = @{ winget = "JetBrains.IntelliJIDEA"; choco = "intellijidea-community" }
    pycharm = @{ winget = "JetBrains.PyCharm"; choco = "pycharm-community" }
    webstorm = @{ winget = "JetBrains.WebStorm"; choco = "webstorm" }
    goland = @{ winget = "JetBrains.GoLand"; choco = "goland" }
    clion = @{ winget = "JetBrains.CLion"; choco = "clion" }
    rider = @{ winget = "JetBrains.Rider"; choco = "jetbrains-rider" }
    rustrover = @{ winget = "JetBrains.RustRover"; choco = "rustrover" }
    eclipse = @{ winget = "EclipseFoundation.Eclipse.Java"; choco = "eclipse" }
    netbeans = @{ winget = "Apache.NetBeans"; choco = "netbeans" }
    android = @{ winget = "Google.AndroidStudio"; choco = "androidstudio" }

    git = @{ winget = "Git.Git"; scoop = "git"; choco = "git" }
    gh = @{ winget = "GitHub.cli"; scoop = "gh"; choco = "gh" }
    docker = @{ winget = "Docker.DockerDesktop"; choco = "docker-desktop" }
    cmake = @{ winget = "Kitware.CMake"; scoop = "cmake"; choco = "cmake" }
    postman = @{ winget = "Postman.Postman"; choco = "postman" }
    npm = @{ winget = "OpenJS.NodeJS.LTS"; choco = "nodejs-lts" }
    bun = @{ winget = "Oven-sh.Bun"; scoop = "bun"; choco = "bun" }
    uv = @{ winget = "astral-sh.uv"; scoop = "uv" }
    poetry = @{ scoop = "poetry"; pip = "poetry" }
    pipx = @{ scoop = "pipx"; pip = "pipx" }
    conda = @{ winget = "Anaconda.Miniconda3"; choco = "miniconda3" }
    pyenv = @{ scoop = "pyenv"; choco = "pyenv-win" }
    kubectl = @{ winget = "Kubernetes.kubectl"; scoop = "kubectl"; choco = "kubernetes-cli" }
    helm = @{ winget = "Helm.Helm"; scoop = "helm"; choco = "kubernetes-helm" }
    terraform = @{ winget = "Hashicorp.Terraform"; scoop = "terraform"; choco = "terraform" }
    efcore = @{ script = "Install-EfCore" }

    awscli = @{ winget = "Amazon.AWSCLI"; choco = "awscli" }
    azurecli = @{ winget = "Microsoft.AzureCLI"; choco = "azure-cli" }
    gcloudcli = @{ winget = "Google.CloudSDK"; choco = "gcloudsdk" }
    doctl = @{ winget = "DigitalOcean.Doctl"; scoop = "doctl"; choco = "doctl" }
    herokucli = @{ winget = "Heroku.HerokuCLI"; choco = "heroku-cli" }
    flycli = @{ winget = "Fly-io.flyctl"; scoop = "flyctl" }
    vultrcli = @{ winget = "Vultr.CLI" }
    scwcli = @{ winget = "Scaleway.cli"; scoop = "scaleway-cli" }
    aliyuncli = @{ winget = "Alibaba.AlibabaCloudCLI"; scoop = "aliyun" }
    ibmcloudcli = @{ script = "Install-IbmCloudCli" }
    yccli = @{ script = "Install-YcCli" }
}


# Programs that do not put themselves on the PATH.
$pf = $env:ProgramFiles; $la = $env:LOCALAPPDATA
$script:Places = @{
    vs2026 = @("$pf\Microsoft Visual Studio\*\*\Common7\IDE\devenv.exe")
    notepadpp = @("$pf\Notepad++\notepad++.exe", "${env:ProgramFiles(x86)}\Notepad++\notepad++.exe")
    eclipse = @("$pf\Eclipse*\eclipse.exe", "$pf\Eclipse Foundation\*\eclipse.exe", "$HOME\eclipse\*\eclipse\eclipse.exe", "C:\Eclipse\eclipse.exe")
    netbeans = @("$pf\*NetBeans*\bin\netbeans64.exe", "$pf\Apache\NetBeans*\bin\netbeans64.exe")
    android = @("$pf\Android\Android Studio\bin\studio64.exe", "$la\Programs\Android Studio\bin\studio64.exe")
    sublime = @("$pf\Sublime Text*\sublime_text.exe")
    cursor = @("$la\Programs\cursor\Cursor.exe"); zed = @("$la\Programs\Zed\Zed.exe")
    windsurf = @("$la\Programs\Devin*\Devin.exe", "$la\Programs\Windsurf\Windsurf.exe")
    antigravity = @("$la\Programs\Antigravity*\Antigravity*.exe"); postman = @("$la\Postman\Postman.exe")
    classicvim = @("$pf\Vim\vim*\vim.exe"); r = @("$pf\R\R-*\bin\Rscript.exe"); conda = @("$HOME\miniconda3\condabin\conda.bat")
    emacs = @("$pf\Emacs\*\bin\emacs.exe"); ruby = @("C:\Ruby*\bin\ruby.exe")
}
foreach ($jb in @(@("intellij", "IntelliJ IDEA"), @("pycharm", "PyCharm"), @("webstorm", "WebStorm"), @("goland", "GoLand"), @("clion", "CLion"), @("rider", "Rider"), @("rustrover", "RustRover"))) {
    $script:Places[$jb[0]] = @("$pf\JetBrains\$($jb[1])*\bin\*64.exe", "$la\Programs\$($jb[1])*\bin\*64.exe", "$la\JetBrains\Toolbox\apps\$($jb[1].Split(' ')[0])*")
}

# ================================================================
# DETECTION
# ================================================================
function Update-SessionPath {
    if ($env:OS -ne "Windows_NT") { return }
    $now = @($env:Path.Split(";"))
    foreach ($scope in "Machine", "User") {
        foreach ($p in ([Environment]::GetEnvironmentVariable("Path", $scope) + "").Split(";")) { if ($p -and $now -notcontains $p) { $now += $p } }
    }
    $env:Path = ($now | Where-Object { $_ }) -join ";"
}

# Windows ships a "python" that only opens the Microsoft Store. It is not Python.
function Find-Command($names) {
    foreach ($n in $names) {
        $c = Get-Command $n -CommandType Application, ExternalScript -ErrorAction SilentlyContinue | Where-Object {
            -not ($_.Source -like "*\Microsoft\WindowsApps\python*" -and (Get-Item $_.Source -ErrorAction SilentlyContinue).Length -eq 0) } | Select-Object -First 1
        if ($c) { return $c }
    }
    return $null
}

$script:NpmList = $null; $script:PipList = $null
function Reset-Lists { $script:NpmList = $null; $script:PipList = $null; Update-SessionPath }
function Get-NpmList {
    if ($null -eq $script:NpmList) {
        $script:NpmList = @()
        if (Find-Command "npm") { try { $script:NpmList = @((npm ls -g --depth=0 --json 2>$null | Out-String | ConvertFrom-Json).dependencies.PSObject.Properties.Name) } catch {} }
    }
    return $script:NpmList
}
function Get-Python { foreach ($n in "python", "python3", "py") { $c = Find-Command $n; if ($c) { return $c.Source } }; return $null }
function Get-PipList {
    if ($null -eq $script:PipList) {
        $script:PipList = @(); $py = Get-Python
        if ($py) { try { $script:PipList = @((& $py -m pip list --format=json --disable-pip-version-check 2>$null | Out-String | ConvertFrom-Json).name | ForEach-Object { $_.ToLower().Replace("_", "-") }) } catch {} }
    }
    return $script:PipList
}

# Returns "" or how it was found: command, place, npm, pip
function Get-InstalledVia($key) {
    $item = $script:Catalog[$key]; if (-not $item) { return "" }
    if ($item.Commands.Count -and (Find-Command $item.Commands)) { return "command" }
    foreach ($p in @($script:Places[$key])) { if ($p -and (Get-Item $p -ErrorAction SilentlyContinue)) { return "place" } }
    $kind, $names = $item.Source.Split(":", 2)
    if ($kind -eq "npm") { foreach ($n in $names.Split(",")) { if ((Get-NpmList) -contains $n) { return "npm" } } }
    if ($kind -eq "pip") { if ((Get-PipList) -contains $names.Split(",")[0]) { return "pip" } }
    return ""
}

function Get-CmdVersion($cmd, $flag) {
    if (-not $flag) { $flag = "--version" }
    $found = Find-Command $cmd
    if (-not $found) { return "" }
    # Windows programs open a window instead of printing a version
    if ($cmd -in @("R", "subl", "code", "codium", "emacs", "erl", "swift")) { if ($cmd -ne "swift") { return "found" } }
    try {
        foreach ($line in (& $found.Source $flag.Split(" ") 2>&1 | Select-Object -First 8)) {
            if ("$line" -notmatch '^(Picked up|Erlang)' -and "$line" -match '(\d+\.\d+[\.\d]*)') { return $Matches[1].TrimEnd(".") }
        }
    } catch {}
    return "found"
}

# ================================================================
# RUNNING COMMANDS
# ================================================================
# True when the command succeeded. Output goes to the log, or to the GUI live.
function Invoke-Tool($exe, $arguments) {
    $text = "$exe " + ($arguments -join " ")
    if ($script:DryRun) { Write-Info "> $text"; return $true }
    if ($script:Stream) { [Console]::Out.WriteLine("> $text") } else { Write-Log "> $text" }
    $global:LASTEXITCODE = 0
    try {
        & $exe @arguments 2>&1 | ForEach-Object { if ($script:Stream) { [Console]::Out.WriteLine("$_") } else { Write-Log "$_" } }
    } catch { $script:LastError = "$_"; return $false }
    return ($LASTEXITCODE -eq 0 -or ($exe -eq "winget" -and $LASTEXITCODE -in @(-1978335189, -1978335135)))   # nothing newer / already there
}

function Invoke-WebScript($url) {
    if ($script:DryRun) { Write-Info "> run $url"; return $true }
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor 3072
        $code = Invoke-RestMethod -Uri $url -UseBasicParsing -ErrorAction Stop
        & ([scriptblock]::Create($code)) *>&1 | ForEach-Object { if ($script:Stream) { [Console]::Out.WriteLine("$_") } else { Write-Log "$_" } }
        return $true
    } catch { $script:LastError = "The installer from $url failed: $_"; return $false }
}

function Have($exe) { return $script:DryRun -or [bool](Get-Command $exe -ErrorAction SilentlyContinue) }

function Install-VLang {
    $dest = "$env:LOCALAPPDATA\Programs\vlang"
    if ($script:DryRun) { Write-Info "> unpack v_windows.zip into $dest"; return $true }
    try {
        $zip = Join-Path ([IO.Path]::GetTempPath()) "v_windows.zip"
        Invoke-WebRequest "https://github.com/vlang/v/releases/latest/download/v_windows.zip" -OutFile $zip -UseBasicParsing -ErrorAction Stop
        Expand-Archive $zip $dest -Force -ErrorAction Stop; Remove-Item $zip -ErrorAction SilentlyContinue
        $user = [Environment]::GetEnvironmentVariable("Path", "User")
        if ($user -notlike "*$dest\v*") { [Environment]::SetEnvironmentVariable("Path", "$user;$dest\v", "User") }
        return $true
    } catch { $script:LastError = "$_"; return $false }
}
function Install-EfCore {
    if (-not (Have "dotnet")) { $script:LastError = "Needs the .NET SDK. Install .NET SDK first."; return $false }
    return Invoke-Tool "dotnet" @("tool", "install", "--global", "dotnet-ef")
}
function Install-IbmCloudCli { return Invoke-WebScript "https://clis.cloud.ibm.com/install/powershell" }
function Install-YcCli       { return Invoke-WebScript "https://storage.yandexcloud.net/yandexcloud-yc/install.ps1" }

# ================================================================
# INSTALLING AND REMOVING
# ================================================================
function Get-KeySpec($spec) {
    $s = $spec.Split(":")[-1]; $key, $ver = $s.Split("@", 2)
    return @{ Key = $key; Version = "$ver" }
}
function Add-Failure($key, $name) {
    if (-not $script:LastError) { $script:LastError = "The installation failed." }
    Write-Fail "${name}: $script:LastError"; $script:FailedItems += $name; Write-Event "fail $key $script:LastError"
}

function Install-Key($spec) {
    $s = Get-KeySpec $spec; $key = $s.Key; $ver = $s.Version
    $script:LastError = ""
    $item = $script:Catalog[$key]
    if (-not $item) { $script:LastError = "CodeReady does not know `"$key`"."; Add-Failure $key $key; return }
    $name = $item.Name; $pkg = $script:Packages[$key]; $done = $false
    if ($ver -and ($script:Versions[$key] -notcontains $ver)) { $script:LastError = "There is no version $ver to choose. Available: $($script:Versions[$key] -join ', ')"; Add-Failure $key $name; return }
    Write-Event "start $key"
    if (-not $ver -and -not $script:DryRun -and (Get-InstalledVia $key)) {
        Write-Success "$name is already installed."; $script:SkippedItems += $name; Write-Event "skip $key"; return
    }
    Write-Step ("Installing $name $ver").TrimEnd()

    if ($pkg -and $pkg.script) { $done = [bool](& $pkg.script | Select-Object -Last 1) }
    if (-not $done -and $pkg -and $pkg.winget -and (Have "winget")) {
        $id = if ($ver -and $ver -ne $script:Versions[$key][0]) { $pkg.v -f $ver } else { $pkg.winget }
        $done = Invoke-Tool "winget" @("install", "--exact", "--id", $id, "--source", "winget", "--silent", "--disable-interactivity", "--accept-source-agreements", "--accept-package-agreements")
        if (-not $done) { $script:LastError = "winget could not install $id" }
    }
    $kind, $names = $item.Source.Split(":", 2)
    if (-not $done -and $kind -eq "npm") {
        if (Have "npm") { $done = Invoke-Tool "npm" @("install", "-g", ($names.Split(",")[0] + "@latest")); if (-not $done) { $script:LastError = "npm could not install $name" } }
        else { $script:LastError = "Needs npm. Install Node.js first." }
    }
    if ($pkg -and $pkg.pip) { $kind = "pip"; $names = $pkg.pip }
    if (-not $done -and $kind -eq "pip") {
        $py = Get-Python
        if ($py) { $done = Invoke-Tool $py (@("-m", "pip", "install", "--disable-pip-version-check") + $names.Split(",")); if (-not $done) { $script:LastError = "pip could not install $name" } }
        else { $script:LastError = "Needs pip. Install Python first." }
    }
    if (-not $done -and $kind -eq "cargo") {
        if (Have "cargo") { $done = Invoke-Tool "cargo" @("install", "--locked", $names); if (-not $done) { $script:LastError = "Cargo could not build $names" } }
        else { $script:LastError = "Needs Cargo. Install Rust first." }
    }
    if (-not $done -and $pkg -and $pkg.scoop -and (Have "scoop")) {
        if ($pkg.scoop -like "extras/*") { Invoke-Tool "scoop" @("bucket", "add", "extras") | Out-Null }
        $done = Invoke-Tool "scoop" @("install", $pkg.scoop)
        if (-not $done) { $script:LastError = "Scoop could not install $($pkg.scoop)" }
    }
    if (-not $done -and $pkg -and $pkg.choco -and (Have "choco")) {
        $done = Invoke-Tool "choco" @("install", $pkg.choco, "-y", "--no-progress")
        if (-not $done) { $script:LastError = "Chocolatey could not install $($pkg.choco). It usually needs an administrator window." }
    }
    if (-not $done -and -not $script:LastError) {
        $script:LastError = if ($pkg -and $pkg.winget) { "Needs winget. See https://aka.ms/getwinget" } elseif ($pkg) { "Needs Scoop. See https://scoop.sh" } else { "There is no automatic installer for Windows yet." }
    }

    # "The installer finished" is not the same as "it is there". Look.
    if ($done -and -not $script:DryRun) {
        Reset-Lists
        if (-not (Get-InstalledVia $key)) {
            # Some installers only finish after the next sign-in; winget knows better
            $known = $pkg -and $pkg.winget -and (Get-Command winget -ErrorAction SilentlyContinue) -and ((winget list --exact --id $pkg.winget 2>$null | Out-String) -match [regex]::Escape($pkg.winget))
            if ($known) { Write-Info "$name may need a new terminal, or a restart, before it can be used." }
            else { $done = $false; $script:LastError = "The installer finished, but $name cannot be found afterwards." }
        }
    }
    if ($done -and $script:DryRun) { Write-Success "$name can be installed."; $script:InstalledItems += $name }
    elseif ($done) { Write-Success "$name installed."; $script:InstalledItems += $name; Write-Event "ok $key" } else { Add-Failure $key $name }
}

function Uninstall-Key($spec) {
    $key = (Get-KeySpec $spec).Key; $script:LastError = ""
    $item = $script:Catalog[$key]
    if (-not $item) { $script:LastError = "CodeReady does not know `"$key`"."; Add-Failure $key $key; return }
    $name = $item.Name; $pkg = $script:Packages[$key]; $done = $false
    Write-Event "start $key"
    $via = Get-InstalledVia $key
    if (-not $via -and -not $script:DryRun) { Write-Info "$name is not installed."; $script:SkippedItems += $name; Write-Event "skip $key"; return }
    Write-Step "Removing $name"
    $kind, $names = $item.Source.Split(":", 2)
    if ($kind -eq "npm") { foreach ($n in $names.Split(",")) { if ((Get-NpmList) -contains $n) { $done = (Invoke-Tool "npm" @("uninstall", "-g", $n)) -or $done } } }
    if ($pkg -and $pkg.pip) { $kind = "pip"; $names = $pkg.pip }
    if ($kind -eq "pip" -and (Get-PipList) -contains $names.Split(",")[0]) { $done = Invoke-Tool (Get-Python) @("-m", "pip", "uninstall", "-y", $names.Split(",")[0]) }
    if ($kind -eq "cargo" -and (Have "cargo")) { $done = Invoke-Tool "cargo" @("uninstall", $names) }
    if ($key -eq "efcore") { $done = Invoke-Tool "dotnet" @("tool", "uninstall", "--global", "dotnet-ef") }
    if ($key -eq "rust" -and (Have "rustup")) { $done = Invoke-Tool "rustup" @("self", "uninstall", "-y") }
    foreach ($dir in @{ v = "$env:LOCALAPPDATA\Programs\vlang"; yccli = "$HOME\yandex-cloud"; flycli = "$HOME\.fly" }[$key]) {
        if ($dir -and (Test-Path $dir) -and -not $script:DryRun) { Remove-Item $dir -Recurse -Force -ErrorAction SilentlyContinue; $done = $true }
    }
    if ($pkg -and $pkg.winget -and (Get-Command winget -ErrorAction SilentlyContinue)) {
        $ids = @($pkg.winget); if ($pkg.v) { $ids += @($script:Versions[$key] | ForEach-Object { $pkg.v -f $_ }) }
        foreach ($id in ($ids | Select-Object -Unique)) {
            if ((winget list --exact --id $id --accept-source-agreements 2>$null | Out-String) -match [regex]::Escape($id)) {
                $done = (Invoke-Tool "winget" @("uninstall", "--exact", "--id", $id, "--silent", "--disable-interactivity", "--accept-source-agreements")) -or $done
            }
        }
    }
    if ($pkg -and $pkg.scoop -and (Get-Command scoop -ErrorAction SilentlyContinue)) {
        $app = $pkg.scoop.Split("/")[-1]
        if ((scoop list 6>$null | Out-String) -match "(?m)\b$([regex]::Escape($app))\b") { $done = (Invoke-Tool "scoop" @("uninstall", $app)) -or $done }
    }
    if ($pkg -and $pkg.choco -and (Get-Command choco -ErrorAction SilentlyContinue)) {
        if ((choco list --limit-output 2>$null | Out-String) -match "(?mi)^$([regex]::Escape($pkg.choco))\|") { $done = (Invoke-Tool "choco" @("uninstall", $pkg.choco, "-y")) -or $done }
    }
    Reset-Lists
    if (-not $script:DryRun -and (Get-InstalledVia $key)) { if (-not $done -or $via -ne "command") { $done = $false; $script:LastError = "Still found. It was not installed in a way CodeReady can undo. Use Settings > Apps." } }
    if ($done -or $script:DryRun) { Write-Success "$name removed."; $script:UninstalledItems += $name; Write-Event "ok $key" } else { Add-Failure $key $name }
}

function Show-Summary {
    if ($script:Stream) { return }
    Write-SectionHeader "Summary"
    foreach ($g in @(@($(if ($script:DryRun) { "Would install" } else { "Installed" }), "Green", $script:InstalledItems), @("Removed", "Green", $script:UninstalledItems), @("Nothing to do", "DarkGray", $script:SkippedItems), @("Did not work", "Red", $script:FailedItems))) {
        if ($g[2].Count) { Write-Host ("  " + $g[0].PadRight(16)) -NoNewline -ForegroundColor $g[1]; Write-Host ($g[2] -join ", ") }
    }
    if ($script:FailedItems.Count -and -not $script:DryRun) { Write-Host "  The full output is in $script:LogFile" -ForegroundColor DarkGray }
    if ($script:InstalledItems.Count -and -not $script:DryRun) { Write-Host "  Open a new terminal to use what was installed." -ForegroundColor DarkGray }
    Write-Host ""
}

function Invoke-Keys($action, $keys) {
    $i = 0
    foreach ($k in $keys) {
        # The GUI creates this file when "Stop" is pressed
        if ($env:CODEREADY_STOP -and (Test-Path $env:CODEREADY_STOP)) { Write-Event "stopped"; break }
        $i++; if ($keys.Count -gt 1) { Write-Info "$i of $($keys.Count)" }
        if ($action -eq "uninstall") { Uninstall-Key $k } else { Install-Key $k }
    }
    Show-Summary
}

# ================================================================
# SYSTEM SCAN - what is installed, on the screen
# ================================================================
function Show-ScanItem($name, $current, $recommended) {
    $padded = $name.PadRight(16)
    if ([string]::IsNullOrEmpty($current)) {
        Write-Host "    $padded  " -NoNewline -ForegroundColor DarkGray
        Write-Host "- not installed" -ForegroundColor DarkGray
    }
    elseif ($current -eq "found" -or $current -eq "installed") {
        Write-Host "    $padded  " -NoNewline -ForegroundColor Green
        Write-Host "yes" -ForegroundColor Green
    }
    elseif ($recommended -eq "latest" -or $recommended -eq "-") {
        Write-Host "    $padded  " -NoNewline -ForegroundColor Green
        Write-Host "$current" -ForegroundColor Green
    }
    elseif ($current.StartsWith($recommended)) {
        Write-Host "    $padded  " -NoNewline -ForegroundColor Green
        Write-Host "$current  up to date" -ForegroundColor Green
    }
    else {
        Write-Host "    $padded  " -NoNewline -ForegroundColor Yellow
        Write-Host "$current" -NoNewline -ForegroundColor Yellow
        Write-Host "  >> $recommended available" -ForegroundColor Cyan
    }
}

function Start-SystemScan {
    Write-SectionHeader "System Scan"
    Write-Host "  Scanning your system for installed software..." -ForegroundColor DarkGray
    Write-Host ""

    # Languages
    $py = Get-CmdVersion "python" "--version"
    $node = Get-CmdVersion "node" "-v"
    if ($node) { $node = $node -replace '^v','' }
    $java = Get-CmdVersion "java" "-version"
    $dotnet = Get-CmdVersion "dotnet" "--version"
    $gcc = Get-CmdVersion "gcc" "--version"
    $goVer = Get-CmdVersion "go" "version"
    $rust = Get-CmdVersion "rustc" "--version"
    $php = Get-CmdVersion "php" "--version"
    $ruby = Get-CmdVersion "ruby" "--version"
    $kotlin = Get-CmdVersion "kotlin" "-version"
    $dart = Get-CmdVersion "dart" "--version"
    $zig = Get-CmdVersion "zig" "version"
    $ts = Get-CmdVersion "tsc" "--version"
    $swift = Get-CmdVersion "swift" "--version"
    $mojo = Get-CmdVersion "mojo" "--version"
    $flutter = Get-CmdVersion "flutter" "--version"
    $wasmtime = Get-CmdVersion "wasmtime" "--version"
    $wasmer = Get-CmdVersion "wasmer" "--version"
    $elixir = Get-CmdVersion "elixir" "--version"
    $scalaVer = Get-CmdVersion "scala" "-version"
    $juliaVer = Get-CmdVersion "julia" "--version"
    $rVer = Get-CmdVersion "R" "--version"
    $luaVer = Get-CmdVersion "lua" "-v"
    $ghcVer = Get-CmdVersion "ghc" "--version"
    $perlVer = Get-CmdVersion "perl" "--version"
    $erlVer = if (Get-Command erl -ErrorAction SilentlyContinue) { "found" } else { "" }
    $ocamlVer = Get-CmdVersion "ocaml" "--version"
    $gfortranVer = Get-CmdVersion "gfortran" "--version"
    $ldcVer = Get-CmdVersion "ldc2" "--version"
    $nimVer = Get-CmdVersion "nim" "--version"
    $crystalVer = Get-CmdVersion "crystal" "--version"
    $vlangVer = Get-CmdVersion "v" "--version"
    $gleamVer = Get-CmdVersion "gleam" "--version"
    $solcVer = Get-CmdVersion "solcjs" "--version"
    $groovyVer = Get-CmdVersion "groovy" "--version"
    $gnatVer = Get-CmdVersion "gnat" "--version"
    $cobcVer = Get-CmdVersion "cobc" "--version"
    $sbclVer = Get-CmdVersion "sbcl" "--version"
    $racketVer = Get-CmdVersion "racket" "--version"

    # IDEs
    $code = Get-CmdVersion "code" "--version"
    $codium = Get-CmdVersion "codium" "--version"
    $nvim = Get-CmdVersion "nvim" "--version"
    $vimExe = Get-CmdVersion "vim" "--version"
    $cursorExe = if (Get-Command cursor -ErrorAction SilentlyContinue) { "found" } else { "" }
    $sublExe = Get-CmdVersion "subl" "--version"
    $emacsVer = Get-CmdVersion "emacs" "--version"
    $zedExe = if (Get-Command zed -ErrorAction SilentlyContinue) { "found" } else { "" }
    $windsurfExe = if (Get-Command windsurf -ErrorAction SilentlyContinue) { "found" } else { "" }
    $antigravExe = if (Get-Command antigravity -ErrorAction SilentlyContinue) { "found" } else { "" }
    $fleetExe = if (Get-Command fleet -ErrorAction SilentlyContinue) { "found" } else { "" }

    # JetBrains IDEs -- NEVER run --version (launches GUI and hangs!)
    # Only check file paths
    $ideaExe = if ((Get-ChildItem "${env:ProgramFiles}\JetBrains\IntelliJ IDEA*" -ErrorAction SilentlyContinue) -or (Get-ChildItem "${env:LOCALAPPDATA}\Programs\IntelliJ IDEA*" -ErrorAction SilentlyContinue) -or (Get-ChildItem "${env:LOCALAPPDATA}\JetBrains\Toolbox\apps\IDEA*" -ErrorAction SilentlyContinue)) { "found" } else { "" }
    $pycharmExe = if ((Get-ChildItem "${env:ProgramFiles}\JetBrains\PyCharm*" -ErrorAction SilentlyContinue) -or (Get-ChildItem "${env:LOCALAPPDATA}\Programs\PyCharm*" -ErrorAction SilentlyContinue) -or (Get-ChildItem "${env:LOCALAPPDATA}\JetBrains\Toolbox\apps\PyCharm*" -ErrorAction SilentlyContinue)) { "found" } else { "" }
    $webstormExe = if ((Get-ChildItem "${env:ProgramFiles}\JetBrains\WebStorm*" -ErrorAction SilentlyContinue) -or (Get-ChildItem "${env:LOCALAPPDATA}\JetBrains\Toolbox\apps\WebStorm*" -ErrorAction SilentlyContinue)) { "found" } else { "" }
    $golandExe = if ((Get-ChildItem "${env:ProgramFiles}\JetBrains\GoLand*" -ErrorAction SilentlyContinue) -or (Get-ChildItem "${env:LOCALAPPDATA}\JetBrains\Toolbox\apps\GoLand*" -ErrorAction SilentlyContinue)) { "found" } else { "" }
    $clionExe = if ((Get-ChildItem "${env:ProgramFiles}\JetBrains\CLion*" -ErrorAction SilentlyContinue) -or (Get-ChildItem "${env:LOCALAPPDATA}\JetBrains\Toolbox\apps\CLion*" -ErrorAction SilentlyContinue)) { "found" } else { "" }
    $riderExe = if ((Get-ChildItem "${env:ProgramFiles}\JetBrains\Rider*" -ErrorAction SilentlyContinue) -or (Get-ChildItem "${env:LOCALAPPDATA}\JetBrains\Toolbox\apps\Rider*" -ErrorAction SilentlyContinue)) { "found" } else { "" }
    $rustroverExe = if ((Get-ChildItem "${env:ProgramFiles}\JetBrains\RustRover*" -ErrorAction SilentlyContinue) -or (Get-ChildItem "${env:LOCALAPPDATA}\JetBrains\Toolbox\apps\RustRover*" -ErrorAction SilentlyContinue)) { "found" } else { "" }

    # Other GUI IDEs -- file path only
    $eclipseExe = if ((Test-Path "${env:ProgramFiles}\Eclipse\eclipse.exe") -or (Test-Path "C:\Eclipse\eclipse.exe") -or (Get-ChildItem "${env:LOCALAPPDATA}\Programs\Eclipse*" -ErrorAction SilentlyContinue)) { "found" } else { "" }
    $netbeansExe = if ((Get-ChildItem "${env:ProgramFiles}\NetBeans*" -ErrorAction SilentlyContinue) -or (Get-ChildItem "${env:ProgramFiles}\Apache\NetBeans*" -ErrorAction SilentlyContinue)) { "found" } else { "" }
    $androidExe = if ((Test-Path "${env:ProgramFiles}\Android\Android Studio\bin\studio64.exe") -or (Test-Path "${env:LOCALAPPDATA}\Programs\Android Studio\bin\studio64.exe")) { "found" } else { "" }
    $notepadppExe = if ((Test-Path "${env:ProgramFiles}\Notepad++\notepad++.exe") -or (Test-Path "${env:ProgramFiles(x86)}\Notepad++\notepad++.exe")) { "found" } else { "" }

    # Tools
    $git = Get-CmdVersion "git" "--version"
    $docker = Get-CmdVersion "docker" "--version"
    $cmake = Get-CmdVersion "cmake" "--version"
    $gh = Get-CmdVersion "gh" "--version"

    # Package managers
    $npm = Get-CmdVersion "npm" "--version"
    $yarn = Get-CmdVersion "yarn" "--version"
    $pnpm = Get-CmdVersion "pnpm" "--version"
    $bun = Get-CmdVersion "bun" "--version"
    $uv = Get-CmdVersion "uv" "--version"
    $poetry = Get-CmdVersion "poetry" "--version"
    $condaVer = Get-CmdVersion "conda" "--version"
    $terraform = Get-CmdVersion "terraform" "--version"
    $kubectl = Get-CmdVersion "kubectl" "version --client"
    $helm = Get-CmdVersion "helm" "version --short"

    Write-Host "  Languages and Runtimes:" -ForegroundColor Cyan
    Show-ScanItem "Python"     $py     "latest"
    Show-ScanItem "Node.js"    $node   "latest"
    Show-ScanItem "Java (JDK)" $java   "latest"
    Show-ScanItem ".NET SDK"   $dotnet "latest"
    Show-ScanItem "C/C++ (GCC)" $gcc   "-"
    Show-ScanItem "Go"         $goVer  "latest"
    Show-ScanItem "Rust"       $rust   "latest"
    Show-ScanItem "PHP"        $php    "latest"
    Show-ScanItem "Ruby"       $ruby   "latest"
    Show-ScanItem "Kotlin"     $kotlin "latest"
    Show-ScanItem "Dart"       $dart   "latest"
    Show-ScanItem "Swift"      $swift  "latest"
    Show-ScanItem "Zig"        $zig    "latest"
    Show-ScanItem "Mojo"       $mojo   "latest"
    Show-ScanItem "TypeScript" $ts     "latest"
    Show-ScanItem "Elixir"     $elixir "latest"
    Show-ScanItem "Scala"      $scalaVer "latest"
    Show-ScanItem "Julia"      $juliaVer "latest"
    $wasmLabel = ""
    if ($wasmtime) { $wasmLabel = "wasmtime $wasmtime" }
    if ($wasmer) { if ($wasmLabel) { $wasmLabel += ", " }; $wasmLabel += "wasmer $wasmer" }
    Show-ScanItem "WebAssembly" $wasmLabel "latest"
    Show-ScanItem "Flutter"    $flutter "latest"
    Show-ScanItem "R"          $rVer    "latest"
    Show-ScanItem "Lua"        $luaVer  "latest"
    Show-ScanItem "Haskell"    $ghcVer  "latest"
    Show-ScanItem "Perl"       $perlVer "latest"
    Show-ScanItem "Erlang"     $erlVer  "latest"
    Show-ScanItem "OCaml"      $ocamlVer "latest"
    Show-ScanItem "Fortran"    $gfortranVer "latest"
    Show-ScanItem "D (LDC)"    $ldcVer  "latest"
    Show-ScanItem "Nim"        $nimVer  "latest"
    Show-ScanItem "Crystal"    $crystalVer "latest"
    Show-ScanItem "V"          $vlangVer "latest"
    Show-ScanItem "Gleam"      $gleamVer "latest"
    Show-ScanItem "Solidity"   $solcVer  "latest"
    Show-ScanItem "Groovy"     $groovyVer "latest"
    Show-ScanItem "Ada (GNAT)" $gnatVer "latest"
    Show-ScanItem "COBOL"      $cobcVer "latest"
    Show-ScanItem "Lisp (SBCL)" $sbclVer "latest"
    Show-ScanItem "Racket"     $racketVer "latest"
    Write-Host ""

    Write-Host "  IDEs and Editors:" -ForegroundColor Cyan
    Show-ScanItem "VS Code"      $code         "latest"
    Show-ScanItem "VSCodium"     $codium       "latest"
    Show-ScanItem "Antigravity"  $antigravExe  "latest"
    Show-ScanItem "Cursor"       $cursorExe    "latest"
    Show-ScanItem "Zed"          $zedExe       "latest"
    Show-ScanItem "Windsurf"     $windsurfExe  "latest"
    Show-ScanItem "Sublime"      $sublExe      "latest"
    Show-ScanItem "Vim"          $vimExe       "latest"
    Show-ScanItem "Neovim"       $nvim         "latest"
    Show-ScanItem "GNU Emacs"    $emacsVer     "latest"
    Show-ScanItem "IntelliJ"     $ideaExe      "latest"
    Show-ScanItem "PyCharm"      $pycharmExe   "latest"
    Show-ScanItem "WebStorm"     $webstormExe  "latest"
    Show-ScanItem "GoLand"       $golandExe    "latest"
    Show-ScanItem "CLion"        $clionExe     "latest"
    Show-ScanItem "Rider"        $riderExe     "latest"
    Show-ScanItem "RustRover"    $rustroverExe "latest"
    Show-ScanItem "Fleet"        $fleetExe     "latest"
    Show-ScanItem "Eclipse"      $eclipseExe   "latest"
    Show-ScanItem "NetBeans"     $netbeansExe  "latest"
    Show-ScanItem "Android St."  $androidExe   "latest"
    Show-ScanItem "Notepad++"    $notepadppExe "latest"
    Write-Host ""

    Write-Host "  Developer Tools:" -ForegroundColor Cyan
    Show-ScanItem "Git"        $git    "latest"
    Show-ScanItem "Docker"     $docker "latest"
    Show-ScanItem "CMake"      $cmake  "latest"
    Show-ScanItem "GitHub CLI" $gh     "latest"

    Write-Host ""
    Write-Host "  Cloud CLIs:" -ForegroundColor Cyan
    Show-ScanItem "Azure CLI"    (Get-CmdVersion "az" "--version")         "latest"
    Show-ScanItem "AWS CLI"      (Get-CmdVersion "aws" "--version")        "latest"
    Show-ScanItem "Google Cloud" (Get-CmdVersion "gcloud" "--version")     "latest"
    Show-ScanItem "Alibaba"      (Get-CmdVersion "aliyun" "version")       "latest"
    Show-ScanItem "Oracle OCI"   (Get-CmdVersion "oci" "--version")        "latest"
    Show-ScanItem "DigitalOcean" (Get-CmdVersion "doctl" "version")        "latest"
    Show-ScanItem "hcloud"       (Get-CmdVersion "hcloud" "version")       "latest"
    Show-ScanItem "Yandex Cloud" (Get-CmdVersion "yc" "version")           "latest"
    Show-ScanItem "IBM Cloud"    (Get-CmdVersion "ibmcloud" "--version")   "latest"
    Show-ScanItem "Cloudflare"   (Get-CmdVersion "wrangler" "--version")   "latest"
    Show-ScanItem "Vultr"        (Get-CmdVersion "vultr-cli" "version")    "latest"
    Show-ScanItem "Linode"       (Get-CmdVersion "linode-cli" "--version") "latest"
    Show-ScanItem "Scaleway"     (Get-CmdVersion "scw" "version")          "latest"
    Show-ScanItem "Tencent"      (Get-CmdVersion "tccli" "--version")      "latest"
    Show-ScanItem "Heroku"       (Get-CmdVersion "heroku" "--version")     "latest"
    $flyScanV = Get-CmdVersion "flyctl" "version"
    if ([string]::IsNullOrEmpty($flyScanV)) { $flyScanV = Get-CmdVersion "fly" "version" }
    Show-ScanItem "Fly.io"       $flyScanV "latest"
    Write-Host ""

    Write-Host "  Package Managers:" -ForegroundColor Cyan
    Show-ScanItem "npm"        $npm        "latest"
    Show-ScanItem "Yarn"       $yarn       "latest"
    Show-ScanItem "pnpm"       $pnpm       "latest"
    Show-ScanItem "Bun"        $bun        "latest"
    Show-ScanItem "uv"         $uv         "latest"
    Show-ScanItem "Poetry"     $poetry     "latest"
    Show-ScanItem "Conda"      $condaVer   "latest"
    Show-ScanItem "Terraform"  $terraform  "latest"
    Show-ScanItem "kubectl"    $kubectl    "latest"
    Show-ScanItem "Helm"       $helm       "latest"
    Write-Host ""

    # Frameworks - npm globals
    Write-Host "  Frameworks (npm global):" -ForegroundColor Cyan
    $npmGlobals = @()
    try { $npmGlobals = (npm list -g --depth=0 --json 2>$null | ConvertFrom-Json).dependencies.PSObject.Properties.Name } catch {}
    $fwNpm = @(
        @("React (CRA)",     "create-react-app"),
        @("Next.js",         "create-next-app"),
        @("Vue CLI",         "@vue/cli"),
        @("Nuxt (nuxi)",     "nuxi"),
        @("Angular CLI",     "@angular/cli"),
        @("SvelteKit",       "create-svelte"),
        @("Vite",            "create-vite"),
        @("Astro",           "create-astro"),
        @("Remix",           "create-remix"),
        @("Express",         "express-generator"),
        @("NestJS",          "@nestjs/cli"),
        @("Tailwind CSS",    "tailwindcss"),
        @("Bootstrap",       "bootstrap"),
        @("React Native",    "react-native-cli"),
        @("Expo",            "expo-cli"),
        @("Ionic CLI",       "@ionic/cli"),
        @("Electron",        "electron")
    )
    foreach ($fw in $fwNpm) {
        $fwName = $fw[0]; $fwPkg = $fw[1]
        $fwInstalled = if ($npmGlobals -contains $fwPkg) { "found" } else { "" }
        Show-ScanItem $fwName $fwInstalled "latest"
    }
    Write-Host ""

    # Frameworks - pip packages
    Write-Host "  Frameworks (pip):" -ForegroundColor Cyan
    $pipList = @()
    try { $pipList = (pip list --format=json 2>$null | ConvertFrom-Json).name } catch {}
    if (-not $pipList) { try { $pipList = (pip3 list --format=json 2>$null | ConvertFrom-Json).name } catch {} }
    $fwPip = @(
        @("Django",      "Django"),
        @("Flask",       "Flask"),
        @("FastAPI",     "fastapi"),
        @("Streamlit",   "streamlit"),
        @("VenvStudio",  "VenvStudio")
    )
    foreach ($fw in $fwPip) {
        $fwName = $fw[0]; $fwPkg = $fw[1]
        $fwInstalled = if ($pipList -contains $fwPkg) { "found" } else { "" }
        Show-ScanItem $fwName $fwInstalled "latest"
    }
    Write-Host ""

    # Blazor check
    $blazorStatus = if ($dotnet) { "via .NET" } else { "" }
    Show-ScanItem "Blazor" $blazorStatus "latest"
    Write-Host ""

    Write-Host "  ----------------------------------------" -ForegroundColor DarkGray
    $instCount = @($py,$node,$java,$dotnet,$gcc,$goVer,$rust,$php,$ruby,$git,$docker,$code,$npm) | Where-Object { $_ } | Measure-Object | Select-Object -ExpandProperty Count
    $missCount = 13 - $instCount
    Write-Host "  " -NoNewline
    Write-Host "$instCount installed" -NoNewline -ForegroundColor Green
    Write-Host "  |  " -NoNewline -ForegroundColor DarkGray
    Write-Host "$missCount not found" -ForegroundColor DarkGray
    Write-Host ""

    $scanChoice = Read-Host "  Continue to profile selection? (Y/n)"
    if ($scanChoice -eq "n" -or $scanChoice -eq "N") { Write-Info "Exited."; return $false }
    return $true
}

# ================================================================
# INTERACTIVE MENUS
# ================================================================
function Initialize-PackageManagers {
    if (-not (Get-Command winget -ErrorAction SilentlyContinue) -and (Read-Yes "winget is missing. Install it?")) {
        try {
            $f = Join-Path ([IO.Path]::GetTempPath()) "winget.msixbundle"
            Invoke-WebRequest "https://aka.ms/getwinget" -OutFile $f -UseBasicParsing -ErrorAction Stop; Add-AppxPackage $f -ErrorAction Stop; Write-Success "winget installed."
        } catch { Write-Fail "winget: $_" }
    }
    if (-not (Get-Command scoop -ErrorAction SilentlyContinue) -and (Read-Yes "Scoop has a few programs winget lacks (Kotlin, Flutter, Scala). Install it?" $false)) {
        $code = { Set-ExecutionPolicy RemoteSigned -Scope CurrentUser -Force; & ([scriptblock]::Create((Invoke-RestMethod https://get.scoop.sh))) -RunAsAdmin }
        try { & $code; Update-SessionPath; Write-Success "Scoop installed." } catch { Write-Fail "Scoop: $_" }
    }
}

function Expand-Choice($text, $max) {
    $out = @()
    foreach ($t in "$text".Replace(",", " ").Split(" ", [StringSplitOptions]::RemoveEmptyEntries)) {
        if ($t -eq "a") { $out += 1..$max }
        elseif ($t -match '^(\d{1,3})-(\d{1,3})$') { $out += @([int]$Matches[1]..[int]$Matches[2]) }
        elseif ($t -match '^\d{1,3}$') { $out += [int]$t }
    }
    return @($out | Where-Object { $_ -ge 1 -and $_ -le $max } | Sort-Object -Unique)
}
function Get-Names($keys) { return (($keys | ForEach-Object { $script:Catalog[$_.Split("@")[0]].Name }) -join ", ") }

function Select-Items($title, $keys) {
    Write-SectionHeader $title
    for ($i = 0; $i -lt $keys.Count; $i++) {
        $it = $script:Catalog[$keys[$i]]; $mark = if (Get-InstalledVia $keys[$i]) { "+" } else { " " }
        Write-Host ("  " + "$($i + 1)".PadLeft(3) + " ") -NoNewline -ForegroundColor Cyan
        Write-Host "$mark " -NoNewline -ForegroundColor Green; Write-Host $it.Name.PadRight(19) -NoNewline; Write-Host $it.Desc -ForegroundColor DarkGray
    }
    Write-Host ""
    $choice = Read-Host "  Numbers (1 4 7-9), a for all, Enter for none"
    return @(Expand-Choice $choice $keys.Count | ForEach-Object { $keys[$_ - 1] })
}

function Select-Profiles {       # returns @{ Keys; Custom; All }
    Write-SectionHeader "Profiles"
    foreach ($p in $script:Profiles) {
        Write-Host ("  " + "$($p.Id)".PadLeft(3) + " ") -NoNewline -ForegroundColor Cyan
        Write-Host $p.Name.PadRight(26) -NoNewline -ForegroundColor White; Write-Host (Get-Names @($p.Keys | Where-Object { $script:Catalog[$_] })) -ForegroundColor DarkGray
    }
    Write-Host ""
    Write-Host "   16 " -NoNewline -ForegroundColor Cyan; Write-Host "Choose yourself"
    Write-Host "   17 " -NoNewline -ForegroundColor Cyan; Write-Host "Everything, 30 to 50 GB"
    Write-Host ""
    $nums = Expand-Choice (Read-Host "  Numbers, several are fine (1 5 9)") 17
    $keys = @(); foreach ($p in $script:Profiles) { if ($nums -contains $p.Id) { $keys += $p.Keys } }
    return @{ Keys = @($keys | Where-Object { $script:Catalog[$_] } | Select-Object -Unique); Custom = ($nums -contains 16); All = ($nums -contains 17) }
}

function Get-CategoryKeys($category) { return @($script:Catalog.Values | Where-Object { $_.Category -eq $category } | ForEach-Object { $_.Key }) }

function Start-InstallFlow {
    $sel = Select-Profiles; $keys = $sel.Keys
    if ($sel.All) {
        Write-Host ""; Write-Host "  This installs every program in the list. Expect 30 to 50 GB and an hour or more." -ForegroundColor Yellow
        if ((Read-Host "  Type YES to continue") -cne "YES") { Write-Info "Cancelled."; return }
        $keys = @($script:Catalog.Keys)
    }
    elseif ($sel.Custom) {
        foreach ($c in @(@("Languages", "language"), @("Editors", "ide"), @("Tools", "tool"), @("Frameworks", "framework"), @("Cloud command lines", "cloud"))) {
            $keys = @($keys) + @(Select-Items $c[0] (Get-CategoryKeys $c[1]))
        }
    }
    $todo = @($keys | Where-Object { $_ } | Select-Object -Unique | Where-Object { -not (Get-InstalledVia $_) })
    if (-not $todo.Count) { if ($keys.Count) { Write-Success "All of it is installed already." } else { Write-Info "Nothing selected." }; return }
    $todo = @(foreach ($k in $todo) {
        if ($script:Versions[$k]) {
            Write-Host ""; Write-Host "  $($script:Catalog[$k].Name)" -ForegroundColor White
            $vs = $script:Versions[$k]; for ($i = 0; $i -lt $vs.Count; $i++) { Write-Host ("  " + "$($i + 1)".PadLeft(3) + " ") -NoNewline -ForegroundColor Cyan; Write-Host $vs[$i] }
            $n = Expand-Choice (Read-Host "  Version [1]") $vs.Count; "$k@" + $vs[$(if ($n.Count) { $n[0] - 1 } else { 0 })]
        } else { $k }
    })
    Write-SectionHeader "Ready to install"
    Write-Host "  $(Get-Names $todo)"; Write-Host ""
    if (Read-Yes "Start?") { Invoke-Keys "install" $todo } else { Write-Info "Cancelled." }
}

function Start-UninstallFlow {
    $all = @($script:Catalog.Keys | Where-Object { Get-InstalledVia $_ })
    if (-not $all.Count) { Write-Info "Nothing that CodeReady knows is installed."; return }
    Write-SectionHeader "Remove"
    Write-Host "    1 Pick from what is installed"; Write-Host "    2 Everything a profile contains"; Write-Host ""
    if ((Read-Host "  Choice [1]") -eq "2") {
        $sel = Select-Profiles
        $keys = if ($sel.All) { $all } else { @($sel.Keys | Where-Object { $all -contains $_ }) }
    } else { $keys = @(Select-Items "Installed software" $all) }
    if (-not $keys.Count) { Write-Info "Nothing selected."; return }
    Write-Host ""; Write-Host "  This removes: $(Get-Names $keys)" -ForegroundColor White
    if (Read-Yes "Go ahead?" $false) { Invoke-Keys "uninstall" $keys } else { Write-Info "Nothing was removed." }
}

function Main {
    Write-Banner
    "CodeReady $script:Version log, $(Get-Date)" | Set-Content -Path $script:LogFile
    if ($script:HasRemote) {
        Select-Target
        if ($script:RemoteMode) { Invoke-RemoteInteractive; return }
    }
    if ($env:OS -eq "Windows_NT") {
        $me = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
        if (-not $me.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
            Write-Info "Not running as administrator. Windows will ask for permission for some programs, and Chocolatey packages will fail. codeready.bat starts as administrator."
        }
    }
    Initialize-PackageManagers
    if ((Start-SystemScan) -eq $false) { return }
    Write-SectionHeader "What would you like to do?"
    Write-Host "    1 Install"; Write-Host "    2 Remove"; Write-Host "    3 Exit"; Write-Host ""
    switch (Read-Host "  Choice [1]") { "2" { Start-UninstallFlow } "3" { return } default { Start-InstallFlow } }
}

# ================================================================
# JSON FOR THE GUI
# ================================================================
function Export-ScanJson {
    $items = @(foreach ($it in $script:Catalog.Values) {
        $via = Get-InstalledVia $it.Key; $ver = $null
        if ($via -eq "command" -and $it.Flag -and $it.Flag -ne "-") {
            $c = $it.Commands | Where-Object { Find-Command $_ } | Select-Object -First 1
            $ver = Get-CmdVersion $c $it.Flag; if ($ver -in @("found", "")) { $ver = $null }
        }
        [ordered]@{ key = $it.Key; name = $it.Name; category = $it.Category; version = $ver; installed = [bool]$via; via = $via; desc = $it.Desc }
    })
    $found = @($items | Where-Object { $_.installed }).Count
    $system = "Windows"; try { $system = (Get-CimInstance Win32_OperatingSystem -ErrorAction Stop).Caption.Replace("Microsoft ", "").Trim() } catch {}
    $manager = @("winget", "scoop", "choco") | Where-Object { Get-Command $_ -ErrorAction SilentlyContinue } | Select-Object -First 1
    $json = [ordered]@{ version = $script:Version; system = $system; manager = "$manager"; aur = ""; flatpak = $false; snap = $false; sudo = "none"
        items = $items; total = $items.Count; installed_count = $found; missing_count = $items.Count - $found } | ConvertTo-Json -Depth 4 -Compress
    # Plain ASCII, whatever code page the console has
    [Console]::Out.WriteLine([regex]::Replace($json, '[^\x00-\x7F]', { param($m) '\u{0:x4}' -f [int][char]$m.Value }))
}

# ================================================================
# COMMAND LINE
# ================================================================
function Show-Usage {
    @"
CodeReady $($script:Version): developer environment setup for Windows

  codeready.bat                              interactive menu
  .\codeready.ps1 --list                     everything that can be installed, and its key
  .\codeready.ps1 --install go zed docker    install by key
  .\codeready.ps1 --install python@3.14      a particular version (Python, Node.js, Java, .NET)
  .\codeready.ps1 --profile 1 9              install profiles, numbered as in the menu
  .\codeready.ps1 --uninstall herokucli      remove by key
  .\codeready.ps1 --scan-json                what is installed, as JSON

  --dry-run      show the commands without running them
  --yes          answer yes to every question
  --version, --help

Linux and macOS machines can be managed over SSH from the menu.
"@
}

Import-Catalog
$script:HasRemote = $false; $script:RemoteMode = $false
$sshModule = Join-Path $PSScriptRoot "ssh_remote_module.ps1"
if (Test-Path $sshModule) { . $sshModule; $script:HasRemote = $true }

$action = ""; $keys = @()
foreach ($a in $args) {
    switch -Regex ($a) {
        '^(--help|-h|/\?)$'            { Show-Usage; exit 0 }
        '^--version$'                  { $script:Version; exit 0 }
        '^--list$'                     { $action = "list"; break }
        '^--scan-json$'                { $action = "scan"; break }
        '^--install(-one)?$'           { $action = "install"; break }
        '^--uninstall(-one)?$'         { $action = "uninstall"; break }
        '^--profile$'                  { $action = "profile"; break }
        '^--stream$'                   { $script:Stream = $true; break }
        '^--dry-run$'                  { $script:DryRun = $true; break }
        '^(--yes|-y)$'                 { $script:AssumeYes = $true; break }
        '^-'                           { Write-Fail "Unknown option: $a. See --help."; exit 2 }
        default                        { $keys += $a }
    }
}
if ($script:Stream) { try { [Console]::OutputEncoding = New-Object Text.UTF8Encoding($false) } catch {} }
switch ($action) {
    "list" { foreach ($it in $script:Catalog.Values) { "  " + $it.Key.PadRight(15) + $it.Name.PadRight(19) + $it.Desc }; ""; foreach ($p in $script:Profiles) { "  " + "$($p.Id)".PadRight(15) + $p.Name } }
    "scan" { Update-SessionPath; Export-ScanJson }
    { $_ -in "install", "uninstall", "profile" } {
        if (-not $keys.Count) { Write-Fail "--$action needs at least one key. See --list."; exit 2 }
        if ($action -eq "profile") {
            $ids = $keys; $keys = @(); foreach ($p in $script:Profiles) { if ($ids -contains "$($p.Id)") { $keys += $p.Keys } }
            $keys = @($keys | Where-Object { $script:Catalog[$_] } | Select-Object -Unique); $action = "install"
            if (-not $keys.Count) { Write-Fail "There is no such profile. See --list."; exit 2 }
        }
        Invoke-Keys $action $keys
        exit $(if ($script:FailedItems.Count) { 1 } else { 0 })
    }
    default { Main }
}
