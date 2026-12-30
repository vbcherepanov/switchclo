# Changelog

## 1.1.0

- Only the limit windows the plan reports are shown: a plan without a 5-hour limit has no 5-hour bar. Windows with unknown names are shown too.
- Limits for one model, such as the weekly Fable limit, are read from `.usage-cache.json` in the config folder when a status line script keeps one.
- The menu bar shows the highest usage among all windows, not only the 5-hour one.
- Project folders can be bound to a profile. `clo` without a name starts the profile of the current folder. `clo --list` replaces the old `clo` listing, and a first word that is not a profile name now goes to Claude Code.
- Shared environment: other profiles can start with the settings, hooks, MCP servers and project memory of Main. Sessions and logins stay separate.
- New panel design.

## 1.0.0

First release.

- Several Claude Code profiles on one Mac, each with its own config folder (`CLAUDE_CONFIG_DIR`).
- Menu bar item with the highest known usage. Panel on hover with one card per profile.
- Usage per limit window with reset time, read from the Claude Code status line data. Only the windows the plan reports are shown; windows with unknown names are shown too.
- Open a terminal for a profile, in a folder you choose.
- Add a profile with optional links to shared items from `~/.claude`, or add an existing folder.
- `clo <profile>` shell helper.
- Launch at login.
