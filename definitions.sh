#!/usr/bin/env bash
# ================================================================
# CodeReady - what it knows
#
# 1. CATALOG    every program, in menu order. The menus, the scan, the GUI
#               and --install all read this one list.
# 2. PROFILES   ready-made sets of catalog keys.
# 3. Package names per distribution:
#      PKG_MAP["<key>:<manager>"]  native package name(s)
#      BREW_MAP AUR_MAP FLATPAK_MAP SNAP_MAP ["<key>"]
#    Order of preference: native, AUR (Arch), Flatpak, Snap.
# 4. What to clean up on removal: INSTALL_DIRS, RC_LINES, CONFIG_MAP.
#
# Sourced by codeready.sh. Requires bash 4+ (associative arrays).
# ================================================================

declare -gA PKG_MAP BREW_MAP AUR_MAP FLATPAK_MAP SNAP_MAP
declare -gA INSTALL_DIRS RC_LINES CONFIG_MAP

# ================================================================
# CATALOG
#   category | key | name | command(s) to look for | version flag | source | what it is
#   category: language ide framework tool cloud
#   source:   npm:a,b  pip:a  cargo:a   (the first is installed, any counts
#             as present, so renamed packages are still recognised)
#   command:  ":windows" and ":linux" mark programs that exist only there
# ================================================================
CATALOG=(
"language|python|Python|python3,python|--version||General purpose, data and AI"
"language|nodejs|Node.js|node|-v||JavaScript outside the browser"
"language|typescript|TypeScript|tsc|--version|npm:typescript|JavaScript with types"
"language|java|Java (JDK)|java|-version||Enterprise and Android"
"language|csharp|.NET SDK|dotnet|--version||C#, F# and ASP.NET"
"language|cpp|C/C++ (GCC)|gcc|--version||Compiler, debugger and CMake"
"language|go|Go|go|version||Cloud and network services"
"language|rust|Rust|rustc|--version||Fast and memory safe"
"language|php|PHP|php|--version||Web, with Composer"
"language|ruby|Ruby|ruby|--version||Web and scripting"
"language|kotlin|Kotlin|kotlin|-version||Android and the JVM"
"language|swift|Swift|swift|--version||Apple platforms and servers"
"language|flutter|Flutter|flutter|--version||Mobile and desktop UI, includes Dart"
"language|dart|Dart|dart|--version||Dart SDK on its own"
"language|r|R|Rscript,R|--version||Statistics and plots"
"language|julia|Julia|julia|--version||Scientific computing"
"language|mojo|Mojo|mojo|--version|pip:mojo|AI and GPU programming"
"language|fortran|Fortran|gfortran|--version||Numerical computing"
"language|zig|Zig|zig|version||Systems programming, C interop"
"language|lua|Lua|lua,lua5.4,lua54|-v||Small embeddable scripting"
"language|perl|Perl|perl|--version||Text processing"
"language|scala|Scala|scala|-version||Functional and object-oriented JVM"
"language|groovy|Groovy|groovy|--version||JVM scripting, Gradle"
"language|haskell|Haskell|ghc|--version||Pure functional"
"language|elixir|Elixir|elixir|--version||Concurrent services on the BEAM"
"language|erlang|Erlang|erl|-||Telecom-grade distributed systems"
"language|gleam|Gleam|gleam|--version||Typed language for the BEAM"
"language|ocaml|OCaml|ocaml|-version||Functional, compilers and finance"
"language|nim|Nim|nim|--version||Python-like, compiled"
"language|crystal|Crystal|crystal|--version||Ruby-like, compiled"
"language|d|D|ldc2,dmd|--version||Systems programming"
"language|v|V|v|version||Small and simple, compiled"
"language|solidity|Solidity|solcjs,solc|--version|npm:solc|Ethereum smart contracts"
"language|wasm|WebAssembly|wasmtime,wasmer|--version||Wasmtime runtime"
"language|ada|Ada|gnat|--version||Safety-critical systems"
"language|cobol|COBOL|cobc|--version||Banking and legacy systems"
"language|lisp|Common Lisp|sbcl|--version||SBCL compiler"
"language|racket|Racket|racket|--version||Teaching and language design"
"language|objc|Objective-C|gobjc|--version||GNUstep or Apple Clang"

"ide|vscode|VS Code|code|-||Extensible editor by Microsoft"
"ide|vscodium|VSCodium|codium|-||VS Code without telemetry"
"ide|cursor|Cursor|cursor|-||AI code editor"
"ide|zed|Zed|zed,zeditor,zedit|-||Fast editor written in Rust"
"ide|windsurf|Devin Desktop|devin-desktop,windsurf|-||AI IDE, formerly Windsurf"
"ide|antigravity|Antigravity|antigravity|-||Agent-first IDE by Google"
"ide|vs2026|Visual Studio|devenv:windows|-||Full IDE for .NET and C++"
"ide|sublime|Sublime Text|subl|-||Light and quick"
"ide|vim|Neovim|nvim|--version||Modern Vim"
"ide|classicvim|Vim|vim|--version||The classic terminal editor"
"ide|emacs|GNU Emacs|emacs|--version||Extensible in Lisp"
"ide|notepadpp|Notepad++|notepad++:windows|-||Light editor for Windows"
"ide|intellij|IntelliJ IDEA|idea,intellij-idea-community,intellij-idea-ce|-||Java and Kotlin"
"ide|pycharm|PyCharm|pycharm,pycharm-community|-||Python"
"ide|webstorm|WebStorm|webstorm|-||JavaScript and TypeScript"
"ide|goland|GoLand|goland|-||Go, paid"
"ide|clion|CLion|clion|-||C and C++"
"ide|rider|Rider|rider|-||.NET and Unity"
"ide|rustrover|RustRover|rustrover|-||Rust"
"ide|eclipse|Eclipse|eclipse|-||Java and plug-ins"
"ide|netbeans|Apache NetBeans|netbeans|-||Java and PHP"
"ide|android|Android Studio|studio,android-studio|-||Android apps"

"framework|react|React|||npm:create-vite,create-react-app|Starter through Vite"
"framework|nextjs|Next.js|||npm:create-next-app|Full-stack React"
"framework|vue|Vue|||npm:create-vue,@vue/cli|Progressive web UI"
"framework|nuxt|Nuxt|||npm:nuxi|Full-stack Vue"
"framework|angular|Angular|||npm:@angular/cli|Large web applications"
"framework|svelte|Svelte|||npm:sv,create-svelte|Compiled web UI, SvelteKit"
"framework|vite|Vite|||npm:create-vite|Front-end build tool"
"framework|astro|Astro|||npm:create-astro|Content sites"
"framework|remix|Remix|||npm:create-react-router,create-remix|Now React Router"
"framework|express|Express|||npm:express-generator|Minimal Node.js server"
"framework|nest|NestJS|||npm:@nestjs/cli|Structured Node.js server"
"framework|tailwind|Tailwind|||npm:@tailwindcss/cli,tailwindcss|Utility-first CSS"
"framework|bootstrap|Bootstrap|||npm:bootstrap|CSS components"
"framework|reactnative|React Native|||npm:@react-native-community/cli,react-native-cli|Native mobile with React"
"framework|expo|Expo|||npm:create-expo-app,expo-cli|React Native toolchain"
"framework|ionic|Ionic|||npm:@ionic/cli|Hybrid mobile"
"framework|electron|Electron|||npm:@electron-forge/cli,electron|Desktop apps with web tech"
"framework|tauri|Tauri|||npm:@tauri-apps/cli|Light desktop apps with Rust"
"framework|django|Django|||pip:django|Full Python web framework"
"framework|flask|Flask|||pip:flask|Small Python web framework"
"framework|fastapi|FastAPI|||pip:fastapi,uvicorn|Typed Python APIs"
"framework|streamlit|Streamlit|||pip:streamlit|Data apps in Python"
"framework|flet|Flet|||pip:flet|Flutter UI from Python"
"framework|customtkinter|CustomTkinter|||pip:customtkinter|Modern Tkinter"
"framework|cargo-watch|cargo-watch|cargo-watch|--version|cargo:cargo-watch|Rebuild Rust on save"
"framework|wasm-pack|wasm-pack|wasm-pack|--version|cargo:wasm-pack|Rust to WebAssembly"
"framework|efcore|EF Core|dotnet-ef|--version||.NET database migrations"

"tool|git|Git|git|--version||Version control"
"tool|gh|GitHub CLI|gh|--version||GitHub from the terminal"
"tool|docker|Docker|docker|--version||Containers"
"tool|cmake|CMake|cmake|--version||Build system"
"tool|flatpak|Flatpak|flatpak:linux|--version||Desktop apps for any Linux, needed by some editors"
"tool|postman|Postman|postman|-||API testing"
"tool|npm|npm|npm|--version||Comes with Node.js"
"tool|yarn|Yarn|yarn|--version|npm:yarn|JavaScript packages"
"tool|pnpm|pnpm|pnpm|--version|npm:pnpm|JavaScript packages, saves disk space"
"tool|bun|Bun|bun|--version||JavaScript runtime and packages"
"tool|venvstudio|VenvStudio|venvstudio|-|pip:venvstudio|Python environments in a window"
"tool|uv|uv|uv|--version|pip:uv|Very fast Python packages"
"tool|poetry|Poetry|poetry|--version||Python dependencies"
"tool|pipx|pipx|pipx|--version||Python apps, each on its own"
"tool|conda|Conda|conda|--version||Miniconda for data science"
"tool|pyenv|pyenv|pyenv|--version||Several Python versions"
"tool|kubectl|kubectl|kubectl|version --client||Kubernetes control"
"tool|helm|Helm|helm|version --short||Kubernetes packages"
"tool|terraform|Terraform|terraform|version||Infrastructure as code"

"cloud|awscli|AWS CLI|aws|--version||Amazon Web Services"
"cloud|azurecli|Azure CLI|az|--version||Microsoft Azure"
"cloud|gcloudcli|Google Cloud|gcloud|--version||Google Cloud"
"cloud|wranglercli|Cloudflare|wrangler|--version|npm:wrangler|Workers and Pages"
"cloud|ocicli|Oracle OCI|oci|--version|pip:oci-cli|Oracle Cloud"
"cloud|doctl|DigitalOcean|doctl|version||DigitalOcean"
"cloud|herokucli|Heroku|heroku|--version|npm:heroku|Heroku"
"cloud|flycli|Fly.io|flyctl,fly|version||Fly.io"
"cloud|linodecli|Linode|linode-cli|--version|pip:linode-cli|Akamai Linode"
"cloud|vultrcli|Vultr|vultr-cli|version||Vultr"
"cloud|scwcli|Scaleway|scw|version||Scaleway"
"cloud|ibmcloudcli|IBM Cloud|ibmcloud|--version||IBM Cloud"
"cloud|aliyuncli|Alibaba|aliyun|version||Alibaba Cloud"
"cloud|tencentcli|Tencent|tccli|--version|pip:tccli|Tencent Cloud"
"cloud|huaweicli|Huawei Cloud|hcloud|version||Huawei KooCLI"
"cloud|yccli|Yandex Cloud|yc|version||Yandex Cloud"
)

# ================================================================
# VERSIONS   key | versions worth offering, the default first | a word about each
# ================================================================
VERSION_ROWS=(
"python|3.15 3.14 3.13 3.12|newest - - -"
"nodejs|26 24 22|LTS LTS LTS"
"java|25 21 17|LTS LTS LTS"
"csharp|10 11|LTS newest"
)

# ================================================================
# PROFILES   id | name | Turkish name | catalog keys
# ================================================================
PROFILES=(
"1|Web front end|Web ön yüz|nodejs typescript vscode zed git yarn pnpm vite react vue tailwind"
"2|Web full stack|Web tam yığın|nodejs python typescript php vscode sublime git docker postman yarn pnpm vite react nextjs express django tailwind"
"3|Mobile|Mobil|java kotlin flutter swift android vscode git reactnative expo"
"4|Data science|Veri bilimi|python r julia vscode pycharm git docker venvstudio uv conda streamlit fastapi"
"5|AI and machine learning|Yapay zekâ|python mojo rust julia vscode pycharm cursor git docker venvstudio uv conda streamlit fastapi"
"6|Systems programming|Sistem programlama|cpp rust zig go vscode clion vim git cmake cargo-watch wasm-pack"
"7|.NET full stack|.NET tam yığın|csharp nodejs typescript vs2026 vscode rider git docker postman yarn vite react nextjs efcore"
"8|Game development|Oyun geliştirme|cpp csharp lua vs2026 vscode rider git cmake"
"9|DevOps and cloud|DevOps ve bulut|python go rust vscode vim git docker awscli azurecli gcloudcli terraform kubectl helm"
"10|Blockchain|Blokzincir|solidity rust typescript nodejs vscode cursor git npm yarn"
"11|Embedded and IoT|Gömülü sistemler|cpp rust python lua vscode clion vim git cmake"
"12|Scientific computing|Bilimsel hesaplama|fortran python r julia haskell vscode emacs git venvstudio uv conda"
"13|Functional programming|Fonksiyonel programlama|haskell elixir erlang ocaml scala gleam vscode emacs vim git"
"14|JVM|JVM|java kotlin scala groovy intellij eclipse netbeans git docker"
"15|Terminal only|Yalnız terminal|go rust python vim classicvim emacs git"
)

# ================================================================
# LANGUAGES (version-agnostic ones only)
# Version-specific installs (Python 3.13, Java 21, .NET 8, etc.)
# stay in their dedicated install_* functions.
# ================================================================

# --- C/C++ ------------------------------------------------------
PKG_MAP["cpp:apt"]="build-essential gcc g++ gdb cmake"
PKG_MAP["cpp:dnf"]="gcc gcc-c++ gdb cmake make"
PKG_MAP["cpp:pacman"]="base-devel gcc gdb cmake"
PKG_MAP["cpp:zypper"]="gcc gcc-c++ gdb cmake make"
BREW_MAP["cpp"]="gcc llvm cmake"

# --- Fortran ----------------------------------------------------
PKG_MAP["fortran:apt"]="gfortran"
PKG_MAP["fortran:dnf"]="gcc-gfortran"
PKG_MAP["fortran:pacman"]="gcc-fortran"
PKG_MAP["fortran:zypper"]="gcc-fortran"
BREW_MAP["fortran"]="gcc"

# --- D (LDC) ----------------------------------------------------
PKG_MAP["d:apt"]="ldc dub"
PKG_MAP["d:dnf"]="ldc dub"
PKG_MAP["d:pacman"]="ldc dub"
PKG_MAP["d:zypper"]="ldc dub"
BREW_MAP["d"]="ldc dub"

# --- R ----------------------------------------------------------
PKG_MAP["r:apt"]="r-base r-base-dev"
PKG_MAP["r:dnf"]="R"
PKG_MAP["r:pacman"]="r"
PKG_MAP["r:zypper"]="R-base R-base-devel"
BREW_MAP["r"]="r"

# --- Lua --------------------------------------------------------
PKG_MAP["lua:apt"]="lua5.4 liblua5.4-dev luarocks"
PKG_MAP["lua:dnf"]="lua lua-devel luarocks"
PKG_MAP["lua:pacman"]="lua luarocks"
PKG_MAP["lua:zypper"]="lua54 lua54-devel luarocks"
BREW_MAP["lua"]="lua luarocks"

# --- Perl -------------------------------------------------------
PKG_MAP["perl:apt"]="perl cpanminus"
PKG_MAP["perl:dnf"]="perl perl-App-cpanminus"
PKG_MAP["perl:pacman"]="perl cpanminus"
PKG_MAP["perl:zypper"]="perl perl-App-cpanminus"
BREW_MAP["perl"]="perl"

# --- Erlang -----------------------------------------------------
PKG_MAP["erlang:apt"]="erlang"
PKG_MAP["erlang:dnf"]="erlang"
PKG_MAP["erlang:pacman"]="erlang"
PKG_MAP["erlang:zypper"]="erlang"
BREW_MAP["erlang"]="erlang"

# --- Elixir -----------------------------------------------------
PKG_MAP["elixir:apt"]="elixir"
PKG_MAP["elixir:dnf"]="elixir"
PKG_MAP["elixir:pacman"]="elixir"
PKG_MAP["elixir:zypper"]="elixir"
BREW_MAP["elixir"]="elixir"

# --- Haskell (GHCup preferred, this is fallback) ---------------
PKG_MAP["haskell:apt"]="ghc cabal-install"
PKG_MAP["haskell:dnf"]="ghc cabal-install"
PKG_MAP["haskell:pacman"]="ghc cabal-install"
PKG_MAP["haskell:zypper"]="ghc"
BREW_MAP["haskell"]="ghc cabal-install"

# --- Ada (GNAT) -------------------------------------------------
PKG_MAP["ada:apt"]="gnat"
PKG_MAP["ada:dnf"]="gcc-gnat"
PKG_MAP["ada:pacman"]="gcc-ada"
PKG_MAP["ada:zypper"]="gcc-ada"
# brew: no GNAT formula

# --- COBOL (GnuCOBOL) -------------------------------------------
PKG_MAP["cobol:apt"]="gnucobol"
PKG_MAP["cobol:dnf"]="gnucobol"
PKG_MAP["cobol:pacman"]="gnucobol"
PKG_MAP["cobol:zypper"]="gnucobol"
BREW_MAP["cobol"]="gnucobol"

# --- Lisp (SBCL) ------------------------------------------------
PKG_MAP["lisp:apt"]="sbcl"
PKG_MAP["lisp:dnf"]="sbcl"
PKG_MAP["lisp:pacman"]="sbcl"
PKG_MAP["lisp:zypper"]="sbcl"
BREW_MAP["lisp"]="sbcl"

# --- Racket -----------------------------------------------------
PKG_MAP["racket:apt"]="racket"
PKG_MAP["racket:dnf"]="racket"
PKG_MAP["racket:pacman"]="racket"
PKG_MAP["racket:zypper"]="racket"
BREW_MAP["racket"]="--cask racket"

# --- Objective-C (GCC ObjC) ------------------------------------
PKG_MAP["objc:apt"]="gobjc gnustep-devel"
PKG_MAP["objc:dnf"]="gcc-objc gnustep-base-devel"
PKG_MAP["objc:pacman"]="gcc-objc"
PKG_MAP["objc:zypper"]="gcc-objc gnustep-base-devel"
# brew: objc is bundled with Xcode CLT

# --- Crystal ----------------------------------------------------
PKG_MAP["crystal:pacman"]="crystal shards"
PKG_MAP["crystal:dnf"]="crystal shards"
PKG_MAP["crystal:zypper"]="crystal"
BREW_MAP["crystal"]="crystal"

# --- Zig --------------------------------------------------------
PKG_MAP["zig:pacman"]="zig"
PKG_MAP["zig:dnf"]="zig"
BREW_MAP["zig"]="zig"

# --- Packaged by the distribution, so no third-party script is needed
PKG_MAP["kotlin:pacman"]="kotlin"
BREW_MAP["kotlin"]="kotlin"
PKG_MAP["dart:pacman"]="dart"
BREW_MAP["dart"]="dart-sdk"
BREW_MAP["flutter"]="--cask flutter"
AUR_MAP["flutter"]="flutter-bin"
SNAP_MAP["flutter"]="flutter"
PKG_MAP["go:pacman"]="go"
PKG_MAP["go:dnf"]="golang"
PKG_MAP["go:zypper"]="go"
BREW_MAP["go"]="go"
PKG_MAP["ruby:apt"]="ruby-full"
PKG_MAP["ruby:dnf"]="ruby ruby-devel rubygems"
PKG_MAP["ruby:pacman"]="ruby rubygems"
PKG_MAP["ruby:zypper"]="ruby ruby-devel"
BREW_MAP["ruby"]="ruby"
PKG_MAP["php:apt"]="php-cli php-mbstring php-xml composer"
PKG_MAP["php:dnf"]="php-cli php-mbstring php-xml composer"
PKG_MAP["php:pacman"]="php composer"
PKG_MAP["php:zypper"]="php8 php8-cli php-composer2"
BREW_MAP["php"]="php composer"
PKG_MAP["ocaml:apt"]="ocaml opam"
PKG_MAP["ocaml:dnf"]="ocaml opam"
PKG_MAP["ocaml:pacman"]="ocaml opam"
PKG_MAP["ocaml:zypper"]="ocaml opam"
BREW_MAP["ocaml"]="ocaml opam"
PKG_MAP["nim:apt"]="nim"
PKG_MAP["nim:pacman"]="nim nimble"
BREW_MAP["nim"]="nim"
PKG_MAP["gleam:pacman"]="gleam"
BREW_MAP["gleam"]="gleam"
BREW_MAP["v"]="vlang"
BREW_MAP["groovy"]="groovy"
BREW_MAP["scala"]="scala"
BREW_MAP["julia"]="julia"
SNAP_MAP["julia"]="julia"
PKG_MAP["swift:apt"]="swiftlang"
PKG_MAP["swift:dnf"]="swift-lang"
PKG_MAP["wasm:pacman"]="wasmtime"
BREW_MAP["wasm"]="wasmtime"
PKG_MAP["csharp:pacman"]="dotnet-sdk"
BREW_MAP["csharp"]="--cask dotnet-sdk"

# ================================================================
# IDEs / EDITORS
# ================================================================

# --- Vim (the key "vim" is Neovim, for compatibility with old versions)-----------------------------------------------------
PKG_MAP["classicvim:apt"]="vim"
PKG_MAP["classicvim:dnf"]="vim-enhanced"
PKG_MAP["classicvim:pacman"]="vim"
PKG_MAP["classicvim:zypper"]="vim"
BREW_MAP["classicvim"]="vim"

# --- Neovim -----------------------------------------------------
PKG_MAP["vim:apt"]="neovim"
PKG_MAP["vim:dnf"]="neovim"
PKG_MAP["vim:pacman"]="neovim"
PKG_MAP["vim:zypper"]="neovim"
BREW_MAP["vim"]="neovim"

# --- GNU Emacs --------------------------------------------------
PKG_MAP["emacs:apt"]="emacs"
PKG_MAP["emacs:dnf"]="emacs"
PKG_MAP["emacs:pacman"]="emacs"
PKG_MAP["emacs:zypper"]="emacs"
BREW_MAP["emacs"]="--cask emacs-app"

# --- JetBrains IDEs (native pkg only via brew, everything else via flatpak/snap)
BREW_MAP["intellij"]="--cask intellij-idea"
FLATPAK_MAP["intellij"]="com.jetbrains.IntelliJ-IDEA-Community"
SNAP_MAP["intellij"]="intellij-idea-community"

BREW_MAP["pycharm"]="--cask pycharm"
FLATPAK_MAP["pycharm"]="com.jetbrains.PyCharm-Community"
SNAP_MAP["pycharm"]="pycharm-community"

BREW_MAP["webstorm"]="--cask webstorm"
FLATPAK_MAP["webstorm"]="com.jetbrains.WebStorm"
SNAP_MAP["webstorm"]="webstorm"

BREW_MAP["goland"]="--cask goland"
FLATPAK_MAP["goland"]="com.jetbrains.GoLand"
SNAP_MAP["goland"]="goland"

BREW_MAP["clion"]="--cask clion"
FLATPAK_MAP["clion"]="com.jetbrains.CLion"
SNAP_MAP["clion"]="clion"

BREW_MAP["rider"]="--cask rider"
FLATPAK_MAP["rider"]="com.jetbrains.Rider"
SNAP_MAP["rider"]="rider"

BREW_MAP["rustrover"]="--cask rustrover"
FLATPAK_MAP["rustrover"]="com.jetbrains.RustRover"
SNAP_MAP["rustrover"]="rustrover"

# --- Eclipse ----------------------------------------------------
BREW_MAP["eclipse"]="--cask eclipse-java"
FLATPAK_MAP["eclipse"]="org.eclipse.Java"
SNAP_MAP["eclipse"]="eclipse"

# --- NetBeans ---------------------------------------------------
BREW_MAP["netbeans"]="--cask netbeans"
FLATPAK_MAP["netbeans"]="org.apache.netbeans"
SNAP_MAP["netbeans"]="netbeans"

# --- Android Studio ---------------------------------------------
BREW_MAP["android"]="--cask android-studio"
FLATPAK_MAP["android"]="com.google.AndroidStudio"
SNAP_MAP["android"]="android-studio"

# --- Sublime Text (apt+dnf via repo — special handling; others via fallback)
BREW_MAP["sublime"]="--cask sublime-text"
AUR_MAP["sublime"]="sublime-text-4"
FLATPAK_MAP["sublime"]="com.sublimetext.three"
SNAP_MAP["sublime"]="sublime-text"

# --- Cursor / Windsurf (mostly manual, but AUR available)
BREW_MAP["cursor"]="--cask cursor"
AUR_MAP["cursor"]="cursor-bin"

# Windsurf was renamed Devin Desktop in June 2026
BREW_MAP["windsurf"]="--cask devin-desktop"
AUR_MAP["windsurf"]="windsurf"

# --- Zed --------------------------------------------------------
BREW_MAP["zed"]="--cask zed"
PKG_MAP["zed:pacman"]="zed"
FLATPAK_MAP["zed"]="dev.zed.Zed"

# --- Antigravity ------------------------------------------------
BREW_MAP["antigravity"]="--cask antigravity"
AUR_MAP["antigravity"]="antigravity"

# --- VS Code / VSCodium (apt and dnf use the vendor repo, see codeready.sh)
BREW_MAP["vscode"]="--cask visual-studio-code"
AUR_MAP["vscode"]="visual-studio-code-bin"
FLATPAK_MAP["vscode"]="com.visualstudio.code"
SNAP_MAP["vscode"]="code"

BREW_MAP["vscodium"]="--cask vscodium"
AUR_MAP["vscodium"]="vscodium-bin"
FLATPAK_MAP["vscodium"]="com.vscodium.codium"
SNAP_MAP["vscodium"]="codium"

# ================================================================
# TOOLS
# ================================================================

# --- Git --------------------------------------------------------
PKG_MAP["git:apt"]="git"
PKG_MAP["git:dnf"]="git"
PKG_MAP["git:pacman"]="git"
PKG_MAP["git:zypper"]="git"
BREW_MAP["git"]="git"

# --- CMake ------------------------------------------------------
PKG_MAP["cmake:apt"]="cmake"
PKG_MAP["cmake:dnf"]="cmake"
PKG_MAP["cmake:pacman"]="cmake"
PKG_MAP["cmake:zypper"]="cmake"
BREW_MAP["cmake"]="cmake"

PKG_MAP["flatpak:apt"]="flatpak"
PKG_MAP["flatpak:dnf"]="flatpak"
PKG_MAP["flatpak:pacman"]="flatpak"
PKG_MAP["flatpak:zypper"]="flatpak"

# --- Docker (apt uses Docker's own repo, see codeready.sh) ------
PKG_MAP["docker:dnf"]="moby-engine docker-compose"
PKG_MAP["docker:pacman"]="docker docker-compose docker-buildx"
PKG_MAP["docker:zypper"]="docker docker-compose"
BREW_MAP["docker"]="--cask docker-desktop"

# --- Kubernetes / infrastructure --------------------------------
PKG_MAP["kubectl:pacman"]="kubectl"
BREW_MAP["kubectl"]="kubernetes-cli"
PKG_MAP["helm:pacman"]="helm"
BREW_MAP["helm"]="helm"
PKG_MAP["terraform:pacman"]="terraform"
BREW_MAP["terraform"]="hashicorp/tap/terraform"

# --- JavaScript and Python package managers ---------------------
PKG_MAP["yarn:pacman"]="yarn"
PKG_MAP["pnpm:pacman"]="pnpm"
BREW_MAP["yarn"]="yarn"
BREW_MAP["pnpm"]="pnpm"
PKG_MAP["bun:pacman"]="bun"
BREW_MAP["bun"]="bun"
PKG_MAP["uv:pacman"]="uv"
BREW_MAP["uv"]="uv"
PKG_MAP["poetry:pacman"]="python-poetry"
PKG_MAP["poetry:dnf"]="poetry"
BREW_MAP["poetry"]="poetry"
PKG_MAP["pipx:apt"]="pipx"
PKG_MAP["pipx:dnf"]="pipx"
PKG_MAP["pipx:pacman"]="python-pipx"
PKG_MAP["pipx:zypper"]="python3-pipx"
BREW_MAP["pipx"]="pipx"
BREW_MAP["conda"]="--cask miniconda"
PKG_MAP["pyenv:pacman"]="pyenv"
BREW_MAP["pyenv"]="pyenv"

# --- GitHub CLI (gh) --------------------------------------------
# apt keeps custom repo path (see codeready.sh); native fallback here:
PKG_MAP["gh:apt"]="gh"
PKG_MAP["gh:dnf"]="gh"
PKG_MAP["gh:pacman"]="github-cli"
PKG_MAP["gh:zypper"]="gh"
BREW_MAP["gh"]="gh"

# --- Postman ----------------------------------------------------
BREW_MAP["postman"]="--cask postman"
FLATPAK_MAP["postman"]="com.getpostman.Postman"
SNAP_MAP["postman"]="postman"

# ================================================================
# CLOUD CLIs
# ================================================================
PKG_MAP["awscli:pacman"]="aws-cli-v2"
PKG_MAP["awscli:dnf"]="awscli2"
PKG_MAP["awscli:zypper"]="aws-cli"
BREW_MAP["awscli"]="awscli"

PKG_MAP["azurecli:pacman"]="azure-cli"
BREW_MAP["azurecli"]="--cask azure-cli"

BREW_MAP["gcloudcli"]="--cask gcloud-cli"
AUR_MAP["gcloudcli"]="google-cloud-cli"
SNAP_MAP["gcloudcli"]="google-cloud-cli"

BREW_MAP["aliyuncli"]="aliyun-cli"
AUR_MAP["aliyuncli"]="aliyun-cli"


PKG_MAP["doctl:pacman"]="doctl"
BREW_MAP["doctl"]="doctl"
SNAP_MAP["doctl"]="doctl"


# --- Yandex Cloud CLI
AUR_MAP["yccli"]="yandex-cloud-cli"
BREW_MAP["yccli"]="--cask yandex-cloud-cli"

# --- More cloud CLIs
BREW_MAP["ibmcloudcli"]="--cask ibm-cloud-cli"
AUR_MAP["ibmcloudcli"]="ibmcloud-cli"

AUR_MAP["vultrcli"]="vultr-cli"

BREW_MAP["scwcli"]="scw"
AUR_MAP["scwcli"]="scaleway-cli"

AUR_MAP["herokucli"]="heroku-cli"

BREW_MAP["herokucli"]="heroku"
BREW_MAP["vultrcli"]="vultr-cli"
BREW_MAP["linodecli"]="linode-cli"
BREW_MAP["ocicli"]="oci-cli"
BREW_MAP["flycli"]="flyctl"
AUR_MAP["flycli"]="flyctl"

# ================================================================
# REMOVAL
# INSTALL_DIRS  folders that ARE the installation (removed with it)
# RC_LINES      regular expression for the lines the installer added to the
#               shell start-up files. Keep it narrow: it deletes lines.
# CONFIG_MAP    settings and data. Kept unless the user says otherwise.
# Written with a literal ~ and expanded at removal time.
# ================================================================
INSTALL_DIRS["rust"]="~/.cargo ~/.rustup"
INSTALL_DIRS["nodejs"]="~/.nvm"
INSTALL_DIRS["go"]="/usr/local/go"
INSTALL_DIRS["haskell"]="~/.ghcup"
INSTALL_DIRS["julia"]="~/.juliaup ~/.julia/juliaup"
INSTALL_DIRS["nim"]="~/.choosenim ~/.nimble"
INSTALL_DIRS["scala"]="~/.local/share/coursier"
INSTALL_DIRS["kotlin"]="~/.sdkman/candidates/kotlin"
INSTALL_DIRS["groovy"]="~/.sdkman/candidates/groovy"
INSTALL_DIRS["wasm"]="~/.wasmtime ~/.wasmer"
INSTALL_DIRS["csharp"]="~/.dotnet"
INSTALL_DIRS["swift"]="~/.local/share/swiftly"
INSTALL_DIRS["conda"]="~/miniconda3"
INSTALL_DIRS["bun"]="~/.bun"
INSTALL_DIRS["pyenv"]="~/.pyenv"
INSTALL_DIRS["poetry"]="~/.local/share/pypoetry"
INSTALL_DIRS["zed"]="~/.local/zed.app"
INSTALL_DIRS["flycli"]="~/.fly"
INSTALL_DIRS["yccli"]="~/yandex-cloud"
INSTALL_DIRS["awscli"]="/usr/local/aws-cli"
INSTALL_DIRS["ibmcloudcli"]="/usr/local/ibmcloud"

RC_LINES["rust"]='\.cargo/env'
RC_LINES["nodejs"]='NVM_DIR'
RC_LINES["go"]='/usr/local/go/bin'
RC_LINES["haskell"]='\.ghcup/env'
RC_LINES["julia"]='juliaup'
RC_LINES["nim"]='\.nimble/bin'
RC_LINES["scala"]='coursier/bin'
RC_LINES["wasm"]='WASMTIME_HOME|WASMER_DIR'
RC_LINES["bun"]='BUN_INSTALL|\.bun/_bun'
RC_LINES["pyenv"]='PYENV_ROOT|pyenv init'
RC_LINES["flycli"]='FLYCTL_INSTALL'
RC_LINES["yccli"]='yandex-cloud'

CONFIG_MAP["nodejs"]="~/.npm ~/.npmrc ~/.node-gyp"
CONFIG_MAP["go"]="~/go ~/.config/go"
CONFIG_MAP["ruby"]="~/.gem"
CONFIG_MAP["php"]="~/.composer ~/.config/composer"
CONFIG_MAP["dart"]="~/.pub-cache ~/.dart ~/.dart-tool"
CONFIG_MAP["flutter"]="~/.pub-cache ~/.flutter ~/.flutter-devtools"
CONFIG_MAP["swift"]="~/.swiftpm"
CONFIG_MAP["julia"]="~/.julia"
CONFIG_MAP["haskell"]="~/.cabal ~/.stack"
CONFIG_MAP["scala"]="~/.sbt ~/.cache/coursier"
CONFIG_MAP["groovy"]="~/.groovy"
CONFIG_MAP["csharp"]="~/.nuget"
CONFIG_MAP["awscli"]="~/.aws"
CONFIG_MAP["azurecli"]="~/.azure"
CONFIG_MAP["gcloudcli"]="~/.config/gcloud"
CONFIG_MAP["aliyuncli"]="~/.aliyun"
CONFIG_MAP["ocicli"]="~/.oci"
CONFIG_MAP["doctl"]="~/.config/doctl"
CONFIG_MAP["huaweicli"]="~/.hcloud"
CONFIG_MAP["yccli"]="~/.config/yandex-cloud"
CONFIG_MAP["ibmcloudcli"]="~/.bluemix"
CONFIG_MAP["wranglercli"]="~/.config/.wrangler ~/.wrangler"
CONFIG_MAP["vultrcli"]="~/.vultr-cli.yaml"
CONFIG_MAP["linodecli"]="~/.config/linode-cli"
CONFIG_MAP["scwcli"]="~/.config/scw"
CONFIG_MAP["tencentcli"]="~/.tccli"
CONFIG_MAP["herokucli"]="~/.local/share/heroku"
