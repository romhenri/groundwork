---
title: Groundwork MVP
labels: [ready-for-agent]
source: "Groundwork - Conceito de Produto.md (Nov 29, 2026)"
---

# Groundwork MVP

## Problem Statement

As a developer on a Mac, the commands I use to set up and maintain my machine are scattered across several package managers and system tools, each with its own flags. Disk space disappears without warning into caches, Docker images, `node_modules` and Homebrew downloads, and finding out where it went means hunting with `du` or juggling several apps. Checking what is outdated means running `brew outdated`, `npm outdated -g` and friends one by one. When a port is taken I have to look up the `lsof` incantation again and kill the process by hand. When I start a long build I forget to run `caffeinate` and the Mac falls asleep in the middle of it.

Existing "cleaner" apps hide what they do and promise magic speedups, so I do not trust them with my machine. The terminal is trustworthy but demands that I remember everything.

## Solution

Groundwork is a native macOS app (SwiftUI, menu bar plus main window) that puts the CLIs I already use behind one calm interface, without hiding the terminal. It orchestrates existing tools (Homebrew, Mole, `lsof`, `caffeinate`) and never reimplements their logic.

Every action follows the same pattern: the app shows the exact command it will run (copyable), runs a dry-run preview first if the action deletes anything, asks for confirmation, streams live output into a Console panel, and ends with a plain summary ("6.2 GB freed in 14 s") that is saved to history. Anything Groundwork does, I could have done in the terminal myself.

The MVP covers: an Overview screen, a Homebrew module, a Cleanup module (backed by Mole), a Local Services module (who is listening on which port), a Keep Awake control in the menu bar (backed by `caffeinate`), the Console panel with run history, and first-run detection of missing CLIs with a one-click install via Homebrew.

## User Stories

### Overview

1. As a developer, I want an Overview screen with cards for free disk space, pending updates, running services and Keep Awake status, so that I can see the state of my machine at a glance.
2. As a developer, I want each Overview card to link to its module, so that I can go from "something needs attention" to acting on it in one click.
3. As a developer, I want the free disk card to show a warning color when the disk is above 85% used, so that I notice before it becomes a problem.
4. As a developer, I want the pending updates card to show the number of outdated Homebrew packages, so that I know whether maintenance is due.
5. As a developer, I want the Overview to load without blocking the window while CLIs are queried, so that the app feels instant even when `brew` is slow.

### Homebrew

6. As a developer, I want to see all installed formulae and casks with their versions, so that I know what is on my machine.
7. As a developer, I want outdated packages highlighted with installed and available versions, so that I can decide what to upgrade.
8. As a developer, I want to upgrade a single package, so that I can update one tool without touching the rest.
9. As a developer, I want an "upgrade all" action, so that I can update everything in one step.
10. As a developer, I want to uninstall a package with a confirmation that names it, so that I do not remove something by accident.
11. As a developer, I want to install a package by name, so that I can add tools without leaving the app.
12. As a developer, I want to see the size of the Homebrew cache, so that I know how much `brew cleanup` would free.
13. As a developer, I want to run `brew cleanup` with a dry-run preview listing what will be removed and how much space it frees, so that I can trust it before it deletes anything.
14. As a developer, I want to see Homebrew services and their status, so that I know which background services Homebrew is running.
15. As a developer, I want to start, stop and restart a Homebrew service, so that I can manage Postgres, Redis and similar without remembering `brew services` syntax.
16. As a developer, I want to filter and search the package list, so that I can find a package quickly in a long list.

### Cleanup (Mole)

17. As a developer, I want to see system health from Mole (disk, memory, CPU), so that I have context before cleaning.
18. As a developer, I want a disk map showing which folders take the most space, so that I can see where my space went.
19. As a developer, I want cleanup categories with how many GB each would recover, so that I can choose what to clean.
20. As a developer, I want every Mole clean, purge or installer action to run with `--dry-run` first and list what will be removed, so that nothing is deleted without my seeing it.
21. As a developer, I want the confirmation to say exactly what will happen ("This removes 214 items (6.2 GB) of Xcode caches. Run?"), so that I can make an informed decision.
22. As a developer, I want a summary after cleaning with the space actually freed and the time taken, so that I know the result.
23. As a developer, I want a history of past cleanups, so that I can see what was removed and when.
24. As a developer, I want a bar that empties as space is freed and an animated GB counter in the summary, so that progress feels tangible.
25. As a developer who has turned on Reduce Motion, I want those animations replaced by static updates, so that the app respects my system setting.

### Local Services

26. As a developer, I want a single table mapping each listening TCP port to its process (name, PID, user), so that I can answer "who is using port 3000?" instantly.
27. As a developer, I want the table to also show Homebrew services alongside processes, merged where they are the same thing, so that "is Postgres running?" and "what is on 5432?" have the same answer.
28. As a developer, I want to stop a process listening on a port, with a confirmation naming the process and PID, so that I can free the port safely.
29. As a developer, I want to restart a Homebrew service from that table, so that I do not have to switch to the Homebrew module.
30. As a developer, I want to open `localhost:<port>` in my browser from a row, so that I can check a dev server quickly.
31. As a developer, I want to refresh the table manually and have it refresh when the module is shown, so that it reflects the current state.
32. As a developer, I want to filter the table by port or process name, so that I can find one service among many.

### Keep Awake (caffeinate)

33. As a developer, I want a cup icon in the menu bar that toggles Keep Awake, so that I can prevent sleep in one click.
34. As a developer, I want to keep the Mac awake for a chosen duration (for example 30 min, 1 h, 2 h), so that it goes back to normal on its own.
35. As a developer, I want to keep the Mac awake until a specific process ends (by PID), so that a long build or download finishes before the Mac sleeps.
36. As a developer, I want to see whether Keep Awake is active and until when, so that I know the current state.
37. As a developer, I want Keep Awake to stop when I turn it off or quit the app, so that no orphaned `caffeinate` process is left behind.

### Menu bar

38. As a developer, I want the menu bar to show free disk space, so that I can see it without opening the window.
39. As a developer, I want the menu bar to show the number of pending updates, so that I know when maintenance is due.
40. As a developer, I want the menu bar to list active listening ports, so that I can check running services quickly.
41. As a developer, I want a "quick maintenance" button in the menu bar that leads to the standard preview and confirmation flow, so that routine maintenance takes seconds without skipping safety.
42. As a developer, I want the app to live in the menu bar with near-zero memory use when the window is closed, so that it does not cost me resources.
43. As a developer, I want to open the main window from the menu bar, so that I can move from glance to detail.

### Action pattern and Console

44. As a developer, I want every action to display the exact command before it runs, with a copy button, so that I can trust and reproduce what the app does.
45. As a developer, I want destructive actions to always run a dry-run preview and require confirmation, so that nothing is deleted silently.
46. As a developer, I want a collapsible Console panel at the bottom of the main window showing live stdout and stderr, so that I can watch what is happening.
47. As a developer, I want to cancel a running command, so that I can stop something that is taking too long or was a mistake.
48. As a developer, I want a clear message when a command fails ("`brew upgrade` exited with code 1. See output in Console."), so that I know what failed and where to look.
49. As a developer, I want a summary at the end of each action ("3 packages updated"), so that I know the outcome without reading the output.
50. As a developer, I want a history of every executed command with its time, exit code, duration and output, so that I can review what was run.
51. As a developer, I want history to persist across app launches, so that I can look back at what happened yesterday.
52. As a developer, I want the Console to use SF Mono with tabular numbers on a warm near-black background, so that output reads like a terminal.

### First run and CLI detection

53. As a new user, I want the app to detect which CLIs (brew, mo) are installed on first launch, so that I know what works out of the box.
54. As a new user, I want missing CLIs shown with a one-click "Install with brew?" action, so that I can get set up without searching.
55. As a new user without Homebrew, I want to be told Homebrew is required and shown the official install command to copy, so that I can install it myself.
56. As a developer, I want modules whose CLI is missing to show an install prompt instead of an error, so that the app degrades gracefully.
57. As a developer on Apple Silicon or Intel, I want binaries found in `/opt/homebrew/bin` or `/usr/local/bin`, so that the app works on either architecture.

### General

58. As a developer, I want the UI to follow system light and dark mode with native materials and SF Symbols, so that it feels like a proper Mac app.
59. As a developer, I want the app to open in under one second, so that it is faster than opening a terminal and typing.
60. As a developer, I want no data to leave my Mac and no telemetry, so that my machine details stay private.
61. As a developer, I want the UI in English with Portuguese available, so that I can use it in my language.
62. As a keyboard user, I want sidebar navigation and primary actions reachable by keyboard, so that I do not need the mouse.

## Implementation Decisions

### Platform

- SwiftUI app, macOS 14+, Swift 6 with strict concurrency. Main window is a `NavigationSplitView` with sidebar items Overview, Homebrew, Cleanup, Local Services. Menu bar via `MenuBarExtra`.
- Not sandboxed (the App Store sandbox forbids spawning CLIs and full-disk access). Distribution is a notarized DMG; Sparkle and the Homebrew cask are distribution work, not part of this MVP build.
- No third-party dependencies in the MVP. Persistence for history uses a plain JSON file in Application Support (rung: stdlib before a database).

### Modules

- **CLIRunner** (the single seam). The only component that touches `Process`. Interface: given a command (executable name plus arguments), it resolves the binary, runs it, streams stdout and stderr lines as an `AsyncStream`, supports cancellation, and reports the exit code and duration. It is a protocol with one real implementation and one test fake. Binary resolution checks `/opt/homebrew/bin`, then `/usr/local/bin`, then `/usr/bin`, `/bin`, `/usr/sbin` for system tools. Also exposes a "which" lookup used by CLI detection.
- **Command** value type: executable plus arguments, with a rendered display string that is exactly what the user sees and can copy. The display string and the executed arguments come from the same value, so the shown command cannot drift from the run command.
- **Adapters**, one per module, each a thin layer that builds Commands and parses output. Adapters depend only on CLIRunner. Shaped so that in v2 they can be replaced by declarative manifests (keep them as "commands + parser", no UI logic inside).
  - BrewAdapter: `brew info --json=v2 --installed`, `brew outdated --json=v2`, `brew upgrade [name]`, `brew uninstall <name>`, `brew install <name>`, `brew cleanup --dry-run` / `brew cleanup`, `brew services list --json`, `brew services start|stop|restart <name>`, cache size via `brew --cache` plus a size query.
  - MoleAdapter: `mo status --json` (and `--watch` for live updates), `mo analyze --json`, `mo clean|purge|installer` with `--dry-run` for preview and without it for execution. Mole is never bundled (GPL-3.0); it is detected or installed via `brew install mole` and called as a separate process. Mole is credited in the app.
  - PortsAdapter: `lsof -iTCP -sTCP:LISTEN -nP` parsed into port, process name, PID, user. Merges with BrewAdapter services into one Local Services table. Stop process uses `kill <PID>`.
  - CaffeinateAdapter: `caffeinate -di -t <seconds>` and `caffeinate -w <PID>`. Holds the running process handle; state is "active until <date>" or "active until PID <n> exits" or inactive. Terminates its child on toggle off and on app quit.
  - Disk free space for Overview and menu bar comes from the system volume resource values (native API), not a CLI.
- **ActionPipeline**: the shared flow every action goes through. An action declares its Command, whether it is destructive, an optional preview Command (dry-run) with a preview parser, and a summary builder. The pipeline states:

  ```
  idle -> showingCommand -> (destructive? previewing -> awaitingConfirmation) -> running -> finished(summary) | failed(exitCode) | cancelled
  ```

  A destructive action can never reach `running` without passing through `previewing` and `awaitingConfirmation`. This is the rule the MVP exit criterion depends on, so it lives in one place and not in each view.
- **History store**: appends a record per run (command display string, start time, duration, exit code, summary, captured output) and persists to JSON. Loaded on launch.
- **CLI detection**: on launch, uses CLIRunner's lookup for `brew` and `mo`. Missing `mo` offers `brew install mole` through the ActionPipeline. Missing `brew` shows the official install command to copy; the app does not pipe a remote script itself.
- **Views**: Overview, Homebrew, Cleanup, Local Services, Console panel (collapsible, live output plus history list), menu bar content, confirmation sheet. Views observe view models; no CLI or parsing logic in views.

### Visual identity

- Accent "Clay" #C2703D, dark accent #8E4A22, Console background #16130F, success #3FA66B, warning #D9A23A, danger #D2553F. Neutrals are system colors. Define these once in an asset catalog.
- SF Pro for UI, SF Mono with tabular numbers for commands, paths, sizes and the Console.
- Monochrome SF Symbols in the sidebar, accent only on the selected item (`shippingbox` Homebrew, `externaldrive` Cleanup, `cup.and.saucer` Keep Awake).
- Respect Reduce Motion.

### Copy

- Direct, technical, calm. No alarmism. Confirmation states the concrete effect and size. Failure names the command and exit code. Missing CLI asks "Mole is not installed. Install with brew?".
- Strings in a String Catalog with English as base and Portuguese (pt-BR) as the second language.

## Testing Decisions

- A good test drives behavior through the CLIRunner seam: a fake runner that, given a Command, replays recorded stdout, stderr and exit code. Tests assert on what the user would see (parsed packages, port rows, preview items, summaries, pipeline state transitions, history records), never on private helpers or view internals.
- Fixtures are real recorded outputs from the actual CLIs (`brew info --json=v2 --installed`, `brew outdated --json=v2`, `brew services list --json`, `brew cleanup --dry-run`, `mo status --json`, `mo analyze --json`, `mo clean --dry-run`, `lsof -iTCP -sTCP:LISTEN -nP`), including edge cases: empty lists, casks with no version, IPv6 listeners, the same port on IPv4 and IPv6, non-zero exit codes, and stderr noise.
- Modules tested above the seam: BrewAdapter, MoleAdapter, PortsAdapter (including the merge with brew services), CaffeinateAdapter state, ActionPipeline, History store, CLI detection.
- The key ActionPipeline test: a destructive action cannot reach `running` without a preview and a confirmation, and declining confirmation runs nothing (the fake runner records zero executions of the destructive Command).
- Another key test: the Command display string equals the arguments actually passed to the runner.
- CLIRunner itself gets a few real-process tests against harmless binaries: `echo` for streamed output, `false` for a non-zero exit code, `sleep` for cancellation, and a missing binary for the not-found path.
- No UI tests in the MVP.
- Prior art: none, the repo is empty. Use XCTest or Swift Testing (pick Swift Testing, it ships with the Swift 6 toolchain).

## Out of Scope

- v1 modules: npm/pnpm, pipx, Docker, GitHub (`gh`), SSH keys, System (`system_profiler`, `diskutil`, `tmutil`, `pmset`), the unified Packages table across managers, the Setup checklist and Brewfile import/export, and the command palette (⌘K).
- v2: manifest-based community plugins, setup profiles, scheduled cleanups, mise, Xcode `simctl`, the Pro tier, sync.
- Distribution: Sparkle updates, notarization pipeline, the Homebrew cask, the landing page.
- Telemetry of any kind.
- Installing Homebrew itself on the user's behalf.
- The final app icon (a placeholder is fine).

## Further Notes

- MVP exit criterion from the concept doc: two weeks of daily personal use with no destructive action ever running without a preview. The ActionPipeline invariant and its test exist to make that verifiable.
- Before release, check name availability for "Groundwork" on the App Store, Homebrew Casks, domain and trademark registries.
- If Groundwork is ever sold, confirm with a lawyer that calling the GPL-3.0 Mole binary as a separate process is fine.
- Product principles that should guide any ambiguous call: show the command, nothing destructive without preview, orchestrate do not reimplement, native and light, local and private, no lock-in, keyboard first.
