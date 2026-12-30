<p align="center">
  <img src="docs/icon.png" alt="SwitchCLO icon" width="96">
</p>

# SwitchCLO

A small macOS menu bar app for people who use more than one Claude Code account on one Mac: a personal one and a work one, or two plans. It shows the usage limits of every account at a glance and starts Claude Code with the right account for each project.

[![Release](https://img.shields.io/github/v/release/vbcherepanov/switchclo)](https://github.com/vbcherepanov/switchclo/releases/latest)
[![macOS 14+](https://img.shields.io/badge/macOS-14%2B-black.svg)](#requirements)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![Donate with PayPal](https://img.shields.io/badge/donate-PayPal-0070ba.svg)](https://www.paypal.com/paypalme/vbcherepanov)
[![GitHub Sponsors](https://img.shields.io/badge/sponsor-GitHub-ea4aaa.svg)](https://github.com/sponsors/vbcherepanov)

[Download](https://github.com/vbcherepanov/switchclo/releases/latest) · [Changelog](CHANGELOG.md) · [Donate](#support-the-project)

<p align="center">
  <img src="docs/panel.png" alt="SwitchCLO panel: two profiles, Main on the Ultra plan with weekly and Fable limits, Work on the Max plan with 5-hour and weekly limits and two bound project folders" width="400">
</p>

The accounts in the picture are made up.

## The problem

Claude Code keeps one login per config folder. A second account means a second folder and `CLAUDE_CONFIG_DIR` typed by hand, and then three things go wrong:

- You do not see how much of the limits each account has left until one of them stops in the middle of work. Plans differ: one has a 5-hour limit, another only a weekly one, some have a separate limit for one model.
- The second account starts empty: no MCP servers, no hooks, no memory of the project.
- It is easy to open a project with the wrong account.

SwitchCLO puts every account in the menu bar with its limits, binds project folders to accounts, and can start the second account with the same settings, MCP servers and project memory as the first one, while sessions and logins stay separate.

## What it does

- **Profiles.** Each profile is a Claude Code config folder. Claude Code keeps settings, session history and the login per folder, selected by the `CLAUDE_CONFIG_DIR` environment variable. This is the documented way to run two accounts side by side.
- **Menu bar.** An icon and the highest known usage among all windows of your profiles.
- **Panel on hover.** One card per profile: name, email and plan, one bar per limit window that the plan reports, with percent and time to reset, and when the data was last updated. Plans differ: a plan without a 5-hour limit has no 5-hour bar, and a window the app has never seen, for example one for a single model, gets its own bar.
- **Open terminal.** Starts `claude` for a profile in the folder you chose. It uses your default terminal.
- **Add profile.** Creates `~/.claude-profiles/<name>` and can link `CLAUDE.md`, `rules`, `skills`, `agents`, `commands`, `hooks`, `plugins` and `keybindings.json` from `~/.claude`. You can also add a folder that already exists.
- **Projects.** Bind a project folder to a profile in the card menu. The folder then shows in the card (click it to open a terminal there), and `clo` in that folder or below it starts that profile.
- **Shared environment.** One switch in the settings menu: other profiles start with the settings, hooks, MCP servers and project memory of Main, while logins and sessions stay separate.
- **Shell helper.** `clo [claude args]` runs Claude Code with the profile of the current folder, or Main when the folder is not bound. `clo <profile> [claude args]` picks a profile by name. `clo --list` shows profiles and projects.
- **Launch at login.** In the settings menu.

## How limits are read

Claude Code can run a command for its status line and gives it JSON on stdin. For Pro and Max subscribers that JSON has `rate_limits` with `used_percentage` and `resets_at` for each limit window, usually `five_hour` and `seven_day`. The field appears after the first reply of a session, and each window can be missing. SwitchCLO keeps every window it finds there, also ones with other names.

Limits for a single model, such as the weekly Fable limit, are not in that JSON. If a status line script keeps a `.usage-cache.json` file in the config folder (the reply of the usage endpoint with a `limits` list), SwitchCLO reads the extra windows from it. It only reads the file: it does not fetch it and does not touch credentials.

When you press "Enable limits" on a card, SwitchCLO sets the `statusLine` command in that profile's `settings.json` to a small program, `switchclo-hook`. The hook saves the numbers to a file in `~/Library/Application Support/SwitchCLO/usage` and then runs your previous status line command, if you had one, with the same input and passes its output through. Without a previous command the hook prints a short line with the model and the percentages.

Before the edit the app asks you to confirm and saves a backup named `settings.json.switchclo-bak-<date>` next to the file. "Disable limits" puts your previous command back. All other keys of `settings.json` stay as they were.

If a window has already reset since the last update, the card shows it as 0 percent and says so. A profile with no data yet shows "no data yet: open a session with this profile".

## Shared environment

A second account is useful only if it works like the first one. With "Share Main settings, MCP and memory" on, a profile other than Main starts like this:

- **Settings and hooks.** `claude --settings ~/.claude/settings.json`: the same permissions, hooks, status line and plugins list. The file is only read.
- **MCP servers.** Claude Code keeps personal MCP servers inside `.claude.json`, next to the account, so that file cannot be shared. SwitchCLO copies the `mcpServers` part of `~/.claude.json` to `~/Library/Application Support/SwitchCLO/shared/mcp.json` (mode 0600, entries can hold API keys) and passes it with `--mcp-config`. The copy is refreshed when `~/.claude.json` changes, while the app runs.
- **Memory.** Claude Code keeps a project's memory in `<config folder>/projects/<project>/memory`. SwitchCLO links that one folder to the same folder of Main. A profile that already has its own memory for a project keeps it.
- **Sessions.** Transcripts stay in the profile's own `projects` folder, so `--continue` and `--resume` of one account never show sessions of the other. Bind a project to one profile to keep it with one account.

Connectors of the claude.ai account (Gmail, Calendar and so on) belong to the account, not to the Mac: connect them again in the second account. A status line script borrowed from Main is started with `SWITCHCLO_BORROWED=1` and `STATUSLINE_USAGE_LIMITS=0`, because account data it reads on its own would be Main's.

## What it never does

- It makes no network connections.
- It never copies anything between accounts but the MCP server list, and that only after you switch sharing on.
- It never reads the Keychain, `.credentials.json`, OAuth tokens or any other secret. Limits come from the status line data and, when it exists, from the `.usage-cache.json` file described above. The account name comes from the `oauthAccount` description in the account file, which has the email and plan but no token.
- It never switches accounts by itself, also not when a limit is reached. You switch by hand, by opening a profile.
- It never types a password and never logs in for you. To log in, it opens a terminal and you run `/login` there.
- It never edits `~/.zshrc`. The panel copies one line for you and you add it yourself.
- It never deletes a config folder. Removing a profile only removes it from the list.
- It edits `settings.json` only after you press a button and confirm, and always after a backup.

## Install

1. Download `SwitchCLO-<version>.dmg` from the [latest release](https://github.com/vbcherepanov/switchclo/releases/latest).
2. Open it and drag SwitchCLO to Applications.
3. Start SwitchCLO. Its icon appears in the menu bar near the clock. Move the pointer over it to open the panel.
4. Choose "Enable limits" in the menu of the Main card, and send one message in any Claude Code session. The bars appear.

The app is signed with a Developer ID and notarized by Apple, so it opens without a Gatekeeper warning.

To remove it: choose "Disable limits" in each card, quit SwitchCLO from the panel and delete it from Applications. Its own files are in `~/Library/Application Support/SwitchCLO`. Profile folders in `~/.claude-profiles` are yours and stay.

## Add a profile

1. Press "Add", then "New profile" in the panel.
2. Type a name, for example Work. Tick the items you want to share with `~/.claude`.
3. Choose "Open terminal" when asked, and run `/login` there with the other account.
4. Choose "Enable limits" in the menu of the new card to see its usage. With the shared environment on this is not needed: the profile uses the status line of Main.

Use "Add", then "Existing folder" for a config folder you made before.

## Shell helper

Choose "Copy shell helper line" in the settings menu. The panel copies this kind of line:

```
source "/Users/you/Library/Application Support/SwitchCLO/shell.zsh"
```

Add it to `~/.zshrc` yourself. Then `clo work` runs Claude Code with the Work profile and `clo main` runs the default one. The file is rewritten when profiles change. Profile names are matched by a short form: lowercase letters, digits and dashes.

## Your accounts, your responsibility

Holding several accounts is your own responsibility under Anthropic's terms. Read them and make sure your use is allowed. SwitchCLO does not switch accounts automatically and does not move work between accounts when a limit is reached.

## Requirements

- macOS 14 Sonoma or later.
- Apple silicon or Intel. The build is universal; it has been tested on Apple silicon only.
- Claude Code installed as `claude` on your PATH. Tested with Claude Code 2.1.358.

## Build from source

Needs Xcode 15 or later. There are no third-party dependencies.

```bash
git clone https://github.com/vbcherepanov/switchclo.git
cd switchclo
swift test
SIGN_IDENTITY=- scripts/build-app.sh   # build/SwitchCLO.app, ad hoc signature
```

`scripts/build-app.sh` puts the hook program inside the app at `Contents/MacOS/switchclo-hook`. On launch the app copies it to `~/Library/Application Support/SwitchCLO/bin/switchclo-hook`, a stable path that the settings files point to.

A notarized disk image is made by `scripts/release.sh` with `NOTARY_PROFILE` set to a `notarytool` keychain profile.

## Project layout

- `Sources/SwitchCLOCore`: profiles, account files, status line parsing, usage files, settings installer, launcher and shell helper. No UI, covered by tests.
- `Sources/SwitchCLO`: the menu bar item and the panel.
- `Sources/switchclo-hook`: the status line program.
- `Tests/SwitchCLOCoreTests`: 70 unit tests that use temporary folders only.
- `Tests/SwitchCLOTests`: builds the panel from a made-up home folder. With `SWITCHCLO_SNAPSHOT_DIR=docs` it also saves the picture above.
- `scripts/make-icon.swift`: draws the app icon.

## Support the project

SwitchCLO is free and open source, with no ads and no subscription. If it is useful to you, support its development with any amount:

- [PayPal](https://www.paypal.com/paypalme/vbcherepanov): a one-time donation.
- [GitHub Sponsors](https://github.com/sponsors/vbcherepanov): monthly or one-time, needs a GitHub account.

Bug reports and ideas are welcome in [Issues](https://github.com/vbcherepanov/switchclo/issues).

SwitchCLO is an independent project. It is not made or endorsed by Anthropic. Claude and Claude Code are trademarks of Anthropic.

## License

MIT. See [LICENSE](LICENSE). Copyright 2026 Vitalii Cherepanov.
