# Antigravity Monitor

A [DMS (Dank Material Shell)](https://github.com/AvengeMedia/DankMaterialShell) plugin that monitors your [Google Antigravity](https://antigravity.google) model quotas, reset countdowns, burn-rate pacing, AI credits spending, and daily quota burn (both local and cloud) directly from the taskbar.

Modeled after [dms-claudecode](https://github.com/titeya/dms-claudecode).

![Antigravity Monitor screenshot](./screenshot.png)

## Features

- **Taskbar pill** (horizontal and vertical) with circular progress ring showing 5-hour quota utilization (or remaining %) and over-pace indicator (`↑`)
- **Dynamic model groups** — automatically discovers every quota group returned by `agy usage --json` (e.g. `Gemini`, `Claude & GPT`, `Gemini 4 Argon`) with quick-switch tabs
- **5-hour and weekly rate windows** with circular progress rings, live reset countdowns, and linear burn-rate pacing indicators (e.g. `"6% over pace"`, `"25% under pace"`, `"On pace"`)
- **AI Credits spending tracker (local + cloud)** — tracks your account's remaining AI Credits balance and records credit drops over time for Today, Week, Month, and All-time spend totals
- **Daily Credits Spent / Daily Quota Burn chart (Monday–Sunday)** — shows daily credits spent (or daily `%` of weekly quota burned per model group when no credits are spent) with interactive hover tooltips, reflecting both local and cloud usage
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
2. Queries `agy -p "/credits" --output-format json` for your account's remaining AI Credits balance.
3. Caches the normalized result atomically in `${XDG_CACHE_HOME:-~/.cache}/dms-antigravity/usage-cache.json` (90-second TTL) with stale fallback on transient errors.
4. Tracks credit balance drops and weekly quota utilization deltas across polls in `${XDG_CACHE_HOME:-~/.cache}/dms-antigravity/history.json`, capturing both local and cloud usage for Today / Week / Month spend and the Mon–Sun chart.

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
