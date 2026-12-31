# <img src="docs/logo.png" width="40" align="center" alt=""> Groundwork
> Native macOS control panel to set up and maintain a dev Mac: updates, disk cleanup and busy ports.

The commands that keep a dev Mac healthy are spread across a handful of tools, each with its own flags: `brew outdated`, `npm outdated -g`, `mo clean --dry-run`, `lsof -iTCP -sTCP:LISTEN`, `caffeinate`. Groundwork puts them on one window and a menu bar panel, without hiding the terminal. It does not reimplement any of them. It runs your own installed CLIs, reads their JSON output, and shows you the exact command before anything runs.

Nothing destructive happens without a preview. Every cleanup, uninstall or kill first runs a dry-run (or lists exactly what goes), asks you to confirm in plain words, streams the live output into a Console panel, and ends with a summary like "6.2 GB freed in 14 s", saved to a history you can review later. It is a native SwiftUI app with no dependencies, built only with the Swift toolchain, and nothing leaves your Mac.

![Groundwork Overview: free disk, memory, updates, Mole score, services and Keep Awake cards](docs/overview.png)

## Installation

Requires macOS 14 or later, the Xcode Command Line Tools (`xcode-select --install`) and [Homebrew](https://brew.sh). Xcode itself is not needed.

```sh
git clone https://github.com/romhenri/groundwork.git
cd groundwork
./bundle.sh
ditto dist/Groundwork.app /Applications/Groundwork.app
```

`bundle.sh` builds a universal (Apple Silicon and Intel) app into `dist/Groundwork.app` and a zipped copy in `dist/Groundwork.zip`. The app is not notarized, so the first time, open it with right click > Open.

To update, quit the app, `git pull`, and run the same two commands. `ditto` overwrites the installed app in place, which keeps it in Spotlight and Launchpad.

Optional tools light up more of the app when they are installed. Groundwork detects them on launch and offers to install the missing ones with brew:

| Tool | Used for |
|---|---|
| `brew` | Packages, Homebrew services, Homebrew cleanup (required) |
| [`mo` (Mole)](https://github.com/tw93/Mole) | Mole cleanups, System health, Memory and Mole score cards |
| `npm` | Global npm packages in Packages, npm cache cleanup |
| `pipx` | pipx apps in Packages |
| `uv`, `pip3`, `pnpm`, `yarn`, `docker` | Targeted cache cleanups, each shown only when installed |

## Usage example

The UI is in English, or in Brazilian Portuguese when that is your system language. The sidebar is split in two: **This Mac** (Overview, System, Cleanup, Packages, Local Services) and **CLI tools** (Docker, Mole, then the ones you add). Switch pages with it or with ⌘1 to ⌘9 in that order, and refresh a list with ⌘R.

### Overview

Cards for free disk, memory, pending updates, Mole's health score, running services and Keep Awake (screenshot above). Each card opens its page. Below them, the CLIs Groundwork found and their versions, with an Install button for the missing ones.

### System

![System: Mole health score with live CPU, memory and disk gauges](docs/system.png)

Mole's health score with live CPU, memory and disk gauges, streamed from `mo status --watch` only while the page is visible. Below it, **Memory by program** lists what is using the most RAM, from `ps`, with each app counted together with all its helper processes (so Chrome is one line, not forty).

### Cleanup

![Cleanup: storage summary and the disk map](docs/cleanup.png)

Everything about the disk:

1. **Storage.** Free, used and total space on the startup disk, and how much macOS can purge by itself. It turns yellow above 85% used.
2. **Disk map.** `mo analyze` for the whole Mac (about 30 s), then click a folder to drill into it.
3. **Recent cleanups**, from the history.
4. **Targeted cleanups**, the same list as on the Mole page, so the page ends with what can be cleaned.

### Packages

![Packages: one table for Homebrew formulae and casks, npm and pipx, with outdated versions in yellow](docs/packages.png)

One table for Homebrew formulae and casks, global npm packages and pipx apps. Filter by manager or by outdated, search by name, and right click a row to upgrade or uninstall it. The toolbar installs a package with the manager you pick, and **Upgrade all** queues one upgrade per manager in the current filter (`brew upgrade`, `npm update -g`, `pipx upgrade-all`), each with its own confirmation. The **Services** filter lists Homebrew services with Start, Stop and Restart.

### Local Services

![Local Services: every listening TCP port with its process, PID, status and address](docs/services.png)

"Who is using port 3000?" answered in one table: every listening TCP port with its process, PID and address, from `lsof`. Homebrew services are merged into the same rows, so "is Postgres running?" and "what is on 5432?" are the same answer. Your own apps go by their project: `shop/front` and `shop/back` instead of two rows called `node`. Double click a row to open it in the browser, at the address it listens on, or right click to stop the process (with a confirmation naming it and its PID) or restart the brew service.

### Mole

![Mole page: Mole's banner, version and links, then its commands with Estimate and Run buttons](docs/mole.png)

A page for [Mole](https://github.com/tw93/Mole) itself: its banner, version and links, then one card per cleaning command:

| Command | Frees | How it runs |
|---|---|---|
| `mo clean` | Caches, logs and leftovers of removed apps | Estimate, then Run |
| `mo purge --yes` | Project build artifacts (`node_modules`, `.venv`, `.next`…) | Estimate, then Run |
| `mo installer` | `.dmg`, `.pkg` and other installers | Estimate, then Open in Terminal |
| `mo slim` | The Intel half of universal apps | Estimate, then Open in Terminal |
| `mo uninstall` | Apps you no longer use, with their support files | Open in Terminal |

**Estimate** runs the dry-run and shows how many GB would be freed, with the full item list. **Run…** confirms with that same estimate, without running the dry-run twice, then closes and keeps running in the background: the command's card shows the progress, a Stop button and the result, and you can keep using the app. Mole only lets you pick installers, apps to slim and apps to uninstall in a real terminal, so those open Terminal with the command.

#### Targeted cleanups

Below Mole's commands, and at the end of Cleanup: one cache at a time, each with its own tool's command, shown only when that tool is installed: Homebrew downloads (`brew cleanup --prune=all`), npm (`npm cache clean --force`), pip (`pip3 cache purge`), uv (`uv cache clean`), pnpm (`pnpm store prune`), Yarn (`yarn cache clean`) and Docker (`docker system prune -f`). **Estimate** measures the folder or runs the tool's dry-run, **Run…** confirms with that estimate, and **Estimate all** adds up the card. **Clear all…**, next to it on this card and on Mole's commands, estimates what is missing, asks once with everything that would be removed, then runs the cleanups one after another in the background, with the progress at the top of the card. Cleanups that need Terminal are left out.

### Docker and your own CLI tools

Docker comes registered, first in the list, with its everyday commands: running containers, images, disk use, logs, start, stop and prune. It is a tool like any you add, so you can edit it or remove it.

**Add tool…** in the sidebar (⌘N) gives any CLI installed on your Mac a page like Mole's. Type its name (`gh`, `docker`, `cargo`…) or choose its file, and Groundwork runs its `--version` and `--help`, nothing else, to find its description and commands. Pick the ones you want, and the page lists them, one card each:

- Type arguments right in the command line of a card. **Run…** shows the exact line before it runs. Arguments are passed as typed: quotes work, but variables, wildcards and pipes don't, since no shell is involved.
- The command runs in the background and puts its output on the card. **Open in Terminal** is for commands that ask questions or fill the screen.
- Commands that look like they remove things (`delete`, `prune`, `rm`…) ask for confirmation first. Groundwork guesses this from the words, so check it in **Edit command…**, where you can also give the command's dry-run option to preview it before it runs.
- Add commands the help doesn't list, such as `pr list --limit 10`, and use the page's menu to rename it, look for new commands or remove it. Removing a page never uninstalls the tool.

Your tools are kept in `~/Library/Application Support/Groundwork/tools.json`. Commands don't run inside a project folder, so those that need one are better run from Terminal.

### Menu bar

<img src="docs/menubar.png" width="300" alt="Menu bar panel: free disk, updates, listening ports, quick maintenance and Keep Awake">

The cup icon lives in the menu bar, and Groundwork keeps running there after you close the window. The panel shows free disk, pending updates and listening ports, runs **Quick maintenance** (Homebrew cleanup, then Mole clean, each previewed first), and holds **Keep awake**: `caffeinate` for 30 min, 1 h, 2 h, until a PID exits, or until you stop it. The cup fills while it is on, and quitting the app always stops it.

### Console and history

The collapsible Console at the bottom of the window shows every command Groundwork runs, with its live output, and can stop the one running. Data queries show the command and a line count instead of thousands of lines of JSON. **History** lists every action and preview with its command, exit code, duration and full output, kept between launches.

## Development setup

The project is a Swift package with no dependencies. `GroundworkCore` holds the command runner, the CLI adapters, the action safety flow and history, and `Groundwork` is the SwiftUI app.

```sh
swift run Groundwork   # run the app in development
swift test             # 121 tests
./bundle.sh            # build the .app and .zip into dist/
```

Every command goes through one `CLIRunner` boundary. Tests swap in a `FakeRunner` that replays output recorded from the real CLIs (fixtures in `Tests/GroundworkCoreTests/Fixtures`), and cover the parsers, the merge of ports with brew services, Keep Awake's process lifecycle and the rule that a destructive action never runs without a preview and a confirmation. A few runner tests use real harmless binaries (`echo`, `false`, `sleep`). Contributor conventions and the stack are in [CLAUDE.md](CLAUDE.md), and the product spec is [issue #1](https://github.com/romhenri/groundwork/issues/1).
