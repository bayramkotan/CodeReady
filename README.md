# CodeReady

Sets up a computer for software development. CodeReady looks at what is already installed, shows it as a checklist, and installs or removes what you pick. It works on Linux, macOS and Windows, on this computer and on others over SSH.

![The checklist: installed programs with their versions, four more selected to install](docs/screenshots/software.png)

There are 123 programs in the list and 15 ready-made profiles. The desktop app and the terminal scripts use the same list and the same installers.

## Get it

**Desktop app.** Download it from [Releases](https://github.com/bayramkotan/CodeReady/releases): `.deb`, `.rpm` or `.AppImage` for Linux, `.exe` or `.msi` for Windows, and `.dmg` for macOS when a Mac build is attached to the release.

**Linux and macOS terminal**

```bash
git clone https://github.com/bayramkotan/CodeReady.git
cd CodeReady
./codeready.sh
```

Start it as yourself, without `sudo`. It asks for administrator rights only for the steps that need them. macOS comes with an old bash, so run `brew install bash` first.

**Windows terminal**

```powershell
git clone https://github.com/bayramkotan/CodeReady.git
cd CodeReady
.\codeready.bat
```

## Terminal commands

Without options you get a menu. With options it runs on its own:

```bash
./codeready.sh --list                     # every program and its key
./codeready.sh --install go zed docker    # install by key
./codeready.sh --install python@3.14      # a particular version
./codeready.sh --profile 1 9              # install profiles
./codeready.sh --uninstall heroku         # remove
./codeready.sh --scan-json                # what is installed, as JSON
./codeready.sh --install rust --dry-run   # show the commands, run nothing
```

`codeready.ps1` takes the same options on Windows. A version can be chosen for Python, Node.js, Java and .NET. The exit code is 0 only when everything worked, so the script can be used in automation.

## Other machines, over SSH

The other machine needs Linux or macOS and an SSH server. Nothing has to be installed there first: CodeReady copies its scripts to a temporary folder, runs them, and removes them.

```bash
./codeready.sh --remote 192.168.1.50 --remote-user deploy --remote-scan
./codeready.sh --remote web1 --install docker git nodejs
./codeready.sh --remote web1 --remote-run          # the menu, on that machine
./codeready.sh --remote 10.0.0.12 --remote-jump me@bastion.example.com --remote-strict --remote-scan
```

- Names from `~/.ssh/config` work. You can sign in with a key, an SSH agent or a password (`--remote-ask-pass`).
- Passwords are never saved and never put on a command line.
- A new host is accepted the first time and checked from then on. `--remote-strict` refuses hosts that are not in `known_hosts`.
- On Windows, remote machines are in the menu of `codeready.ps1` and in the desktop app. They use the OpenSSH client that comes with Windows.

In the desktop app, added machines are listed on the left. Each can be scanned, installed to and removed from like this computer. **Compare machines** puts them side by side, and can select everything one machine has and another lacks.

![Comparing two machines and selecting what the second one lacks](docs/screenshots/compare.png)

## Desktop app

Light and dark, English and Turkish. Before anything runs, the app shows the equivalent terminal command. **Create shortcut** adds CodeReady to the desktop and the application menu.

![Dark appearance in Turkish](docs/screenshots/dark.png)

### In a browser

The same window can run in a browser, for example on a computer without a desktop:

```bash
cd gui
npm install && npm run build
cd src-tauri
cargo run --release --no-default-features --features web-server --bin codeready-web -- --open
```

It answers at http://127.0.0.1:3500, on that computer only. Add `--lan` to use it from other devices: it then prints a link with a secret key. Anyone with the link can install software there, and the connection is not encrypted, so use it only on a network you trust.

## What it can install

**Languages (39).** Python, Node.js, TypeScript, Java (JDK), .NET SDK, C/C++ (GCC), Go, Rust, PHP, Ruby, Kotlin, Swift, Flutter, Dart, R, Julia, Mojo, Fortran, Zig, Lua, Perl, Scala, Groovy, Haskell, Elixir, Erlang, Gleam, OCaml, Nim, Crystal, D, V, Solidity, WebAssembly, Ada, COBOL, Common Lisp, Racket, Objective-C

**Editors (22).** VS Code, VSCodium, Cursor, Zed, Devin Desktop, Antigravity, Visual Studio, Sublime Text, Neovim, Vim, GNU Emacs, Notepad++, IntelliJ IDEA, PyCharm, WebStorm, GoLand, CLion, Rider, RustRover, Eclipse, Apache NetBeans, Android Studio

**Frameworks (27).** React, Next.js, Vue, Nuxt, Angular, Svelte, Vite, Astro, Remix, Express, NestJS, Tailwind, Bootstrap, React Native, Expo, Ionic, Electron, Tauri, Django, Flask, FastAPI, Streamlit, Flet, CustomTkinter, cargo-watch, wasm-pack, EF Core

**Tools (19).** Git, GitHub CLI, Docker, CMake, Flatpak, Postman, npm, Yarn, pnpm, Bun, VenvStudio, uv, Poetry, pipx, Conda, pyenv, kubectl, Helm, Terraform

**Cloud command lines (16).** AWS CLI, Azure CLI, Google Cloud, Cloudflare, Oracle OCI, DigitalOcean, Heroku, Fly.io, Linode, Vultr, Scaleway, IBM Cloud, Alibaba, Tencent, Huawei Cloud, Yandex Cloud

### Profiles

| | Profile | Programs |
|---|---|---|
| 1 | Web front end | Node.js, TypeScript, VS Code, Zed, Git, Yarn, pnpm, Vite, React, Vue, Tailwind |
| 2 | Web full stack | Node.js, Python, TypeScript, PHP, VS Code, Sublime Text, Git, Docker, Postman, Yarn, pnpm, Vite, React, Next.js, Express, Django, Tailwind |
| 3 | Mobile | Java (JDK), Kotlin, Flutter, Swift, Android Studio, VS Code, Git, React Native, Expo |
| 4 | Data science | Python, R, Julia, VS Code, PyCharm, Git, Docker, VenvStudio, uv, Conda, Streamlit, FastAPI |
| 5 | AI and machine learning | Python, Mojo, Rust, Julia, VS Code, PyCharm, Cursor, Git, Docker, VenvStudio, uv, Conda, Streamlit, FastAPI |
| 6 | Systems programming | C/C++ (GCC), Rust, Zig, Go, VS Code, CLion, Neovim, Git, CMake, cargo-watch, wasm-pack |
| 7 | .NET full stack | .NET SDK, Node.js, TypeScript, Visual Studio, VS Code, Rider, Git, Docker, Postman, Yarn, Vite, React, Next.js, EF Core |
| 8 | Game development | C/C++ (GCC), .NET SDK, Lua, Visual Studio, VS Code, Rider, Git, CMake |
| 9 | DevOps and cloud | Python, Go, Rust, VS Code, Neovim, Git, Docker, AWS CLI, Azure CLI, Google Cloud, Terraform, kubectl, Helm |
| 10 | Blockchain | Solidity, Rust, TypeScript, Node.js, VS Code, Cursor, Git, npm, Yarn |
| 11 | Embedded and IoT | C/C++ (GCC), Rust, Python, Lua, VS Code, CLion, Neovim, Git, CMake |
| 12 | Scientific computing | Fortran, Python, R, Julia, Haskell, VS Code, GNU Emacs, Git, VenvStudio, uv, Conda |
| 13 | Functional programming | Haskell, Elixir, Erlang, OCaml, Scala, Gleam, VS Code, GNU Emacs, Neovim, Git |
| 14 | JVM | Java (JDK), Kotlin, Scala, Groovy, IntelliJ IDEA, Eclipse, Apache NetBeans, Git, Docker |
| 15 | Terminal only | Go, Rust, Python, Neovim, Vim, GNU Emacs, Git |

### Where programs come from

| System | Order |
|---|---|
| Debian, Ubuntu and relatives | apt, the maker's own repository or download, Flatpak, Snap |
| Arch, CachyOS, Manjaro | pacman, the AUR (with paru or yay), Flatpak, Snap |
| Fedora, RHEL and relatives | dnf, the maker's own repository or download, Flatpak, Snap |
| openSUSE | zypper, the maker's own download, Flatpak, Snap |
| macOS | Homebrew |
| Windows | winget, Scoop, Chocolatey |

A few programs have no automatic installer on some systems. CodeReady says so and carries on with the rest. Void and Alpine are recognised too, with fewer programs.

## When something goes wrong

- The full output of the last run is in `~/codeready_install.log`.
- A new command is not found: open a new terminal, so that it reads the new `PATH`.
- Docker asks for `sudo` on Linux: sign out and in again after installing it.

## How it is put together

| File | What it does |
|---|---|
| `definitions.sh` | The list of programs, the profiles and the package names. Everything else reads this. |
| `codeready.sh` | Scan, install and remove on Linux and macOS |
| `codeready.ps1`, `codeready.bat` | The same for Windows |
| `ssh_remote_module.sh`, `.ps1` | Other machines over SSH |
| `gui/` | The desktop app: Tauri (Rust) and React. It runs the scripts above and has no installers of its own. |
| `tests/` | Checks that install nothing |

To add a program, add one line to `CATALOG` in `definitions.sh` and its package names below it. For Windows, add its winget id to `$Packages` in `codeready.ps1`. Then run the checks:

```bash
bash tests/run.sh
```

To work on the app you need Node.js and Rust:

```bash
cd gui
npm install
npm run tauri dev
```

## License

[MIT](LICENSE)
