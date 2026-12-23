# Antigravity Monitor

A [DMS (Dank Material Shell)](https://github.com/AvengeMedia/DankMaterialShell) plugin that monitors your [Google Antigravity](https://antigravity.google) model quotas, reset countdowns, pacing, AI credits, and local CLI/IDE session activity directly from the taskbar.

Modeled after [dms-claudecode](https://github.com/titeya/dms-claudecode).

![Antigravity Monitor screenshot](./screenshot.png)

## Features

- **Taskbar pill** (horizontal and vertical) with circular progress ring showing 5-hour quota utilization (or remaining %) and over-pace indicator (`↑`)
- **Dynamic model groups** — automatically discovers every quota group returned by `agy usage --json` (e.g. `Gemini`, `Claude & GPT`, `Gemini 4 Argon`) with quick-switch tabs
- **5-hour and weekly rate windows** with circular progress rings, live reset countdowns, and linear burn-rate pacing indicators (e.g. `"6% over pace"`, `"25% under pace"`, `"On pace"`)
- **AI Credits** balance displayed in the popout header when available
- **Local CLI & IDE activity tracking** (optional, via `sqlite3`) — combines `~/.gemini/antigravity-cli/conversation_summaries.db` and `~/.gemini/antigravity/conversation_summaries.db` for:
  - Today, calendar week, and calendar month step & session counts
  - Weekly activity bar chart (Monday–Sunday) with interactive hover tooltips
  - All-time session and step totals with first-session date
- **Flexible display & settings**:
  - Configurable refresh interval (2 to 15 minutes, default 5)
  - Toggle pacing indicators
  - Toggle between `% used` and `% left`
  - Pin a specific model group to the taskbar pill (or auto-track the highest-usage 5-hour bucket)
  - Custom `agy` binary path override
- **Localization** — English, French, and Spanish

## Requirements

- [DMS Shell](https://github.com/AvengeMedia/DankMaterialShell)
- [jq](https://jqlang.github.io/jq/) (JSON processor)
- [Google Antigravity CLI (`agy`)](https://antigravity.google/docs/cli/reference) signed in via `agy login`
- `sqlite3` (optional, for local CLI/IDE activity stats and daily chart)

## Installation

### Manual

Clone this repository into your DMS plugins directory:

```bash
git clone https://github.com/waarmachine/dms-antigravity \
  ~/.config/DankMaterialShell/plugins/antigravityMonitor
```

Ensure the collector script is executable:

```bash
chmod +x ~/.config/DankMaterialShell/plugins/antigravityMonitor/get-antigravity-usage
```

Then restart DMS and enable **Antigravity Monitor** in DMS Settings (`Mod + ,` > Plugins).

## Configuration

Open DMS Settings (`Mod + ,` > Plugins > Antigravity Monitor) to configure:

- **Refresh Interval** — how often to query `agy usage` (2–15 minutes)
- **Show pacing** — show pace ticks on the rings and over/under pace labels
- **Show remaining quota** — display `% left` instead of `% used`
- **Taskbar Quota Group** — leave blank to auto-track the highest-usage 5-hour group, or enter a match such as `Gemini` or `Claude`
- **Custom `agy` Binary Path** — optional override if `agy` is installed outside `PATH`, `~/.local/bin`, or `~/.antigravity/bin`

## How It Works

At the configured interval, the widget runs `get-antigravity-usage`, which:

1. Queries `agy usage --json` (falling back to `agy -p "/usage" --output-format json` on older CLI versions) — slash commands expand locally without starting a model turn (`num_turns: 0`).
2. Queries `agy -p "/credits" --output-format json` for AI Credits balance.
3. Caches the normalized result atomically in `${XDG_CACHE_HOME:-~/.cache}/dms-antigravity/usage-cache.json` (90-second TTL) with stale fallback on transient errors.
4. Optionally reads `conversation_summaries.db` from both `~/.gemini/antigravity-cli/` and `~/.gemini/antigravity/` via `sqlite3` for local session/step counts and the Mon–Sun activity chart.

No OAuth tokens are read or stored by this plugin; authentication is handled entirely by `agy`.

### Sign-in & Status Notices

| Notice | Meaning |
| --- | --- |
| Antigravity CLI (`agy`) not found | `agy` was not found in `PATH`, `~/.local/bin`, `~/.antigravity/bin`, or the custom path setting. |
| Not signed in to Antigravity CLI | Run `agy login` to authenticate. |
| No per-model quota summary available | Account is using Gemini API key mode or an enterprise plan without per-model quota bars. |
| Could not refresh Antigravity quotas | Network or transient CLI error; last cached values are shown dimmed. |

## Development & Tests

Run the full test suite locally:

```bash
for t in tests/test-*.sh; do bash "$t"; done
```

## License

[MIT](LICENSE)
