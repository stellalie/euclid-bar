# Your coding agents in the bar (herdr)

Run Claude Code, codex or pi in [herdr](https://herdr.dev) panes, and answer them from Euclid
without finding the right pane: the bar shows which agent needs you, what it's asking, and lets
you answer with one key.

## Set it up (2 minutes)

1. `brew install herdr jq` (and `brew install terminal-notifier` to make notifications clickable).
2. `euclid-bar --plugin add herdr`
3. Start agents in herdr panes as usual. Open Euclid (⌥Space) and type `herdr`.

## What you see

Each agent is a row, the one that has waited on you longest first:

| Row | Means |
|---|---|
| 🔴 `needs you (12 min) · Edit app.ts?` | Waiting on you for 12 minutes; the question it's asking |
| 🟢 `done (40 min)` | Finished and not looked at yet |
| 🟡 `working · Fix login bug · ~/code/api` | What it's working on, then its folder |
| ⚪️ `idle` | Nothing to do |

When an agent reports its own label to herdr (`Waiting for approval`), that label is shown instead.

The menu-bar badge reads `1 needs you · 2 working` and hides when no agent runs.

## Answer

- **↵ on an agent that needs you** opens *Answer…*: the choices on its screen, one row each
  (`1. Yes`, `2. Yes, and don't ask again`, or *Yes* / *No* for a `[y/n]` prompt). The one you
  picked last time it asked this question says *your last answer*. *Type a reply…* sends anything else.
- **Several waiting?** The list starts with *Answer All*: every agent's choices in one list.
- **Click the badge**: answers the agents that need you, or jumps to one that's done.
- **↵ on any other agent** jumps to its pane and brings your terminal to the front.

What you send goes to the agent as typed text through `herdr agent prompt`; it's never run as a command.

## ⌘K on an agent

| Action | Does |
|---|---|
| Read Its Screen | Its last 40 lines, live |
| Answer… | Its choices, as above |
| Jump to Pane | Shows its pane in herdr |
| Why This Status? | herdr's own explanation (`herdr agent explain`) |
| Mute for 30 Min | No notifications from that agent for 30 minutes (the `mute` setting), or until it finishes its task; it stays in the list and the badge |
| Unmute | Notifications again (shown instead of Mute while it's muted; its row says "muted until 14:30") |
| Unmute All | Shown while every agent is muted (see below) |
| Copy Pane ID | For scripts: `herdr agent read <id>` |

**In a meeting?** The live list (Herdr Agents) ends with **Mute All for 1 Hour**: no banners from any
agent, while the badge keeps counting (with 🔕 in front). The same row then says **Unmute All**.

## Settings

In `~/.config/euclid/config.toml`:

```toml
[plugin.herdr]
app    = "Ghostty"  # the terminal running herdr, brought to the front when you jump ("" = don't)
notify = true       # a notification when an agent starts waiting on you, with its question
nudge  = 10         # one more notification if it's still waiting after 10 minutes (leave it out = never)
mute   = 30         # how long ⌘K Mute silences one agent, in minutes (or until it finishes)
quiet  = "22-8"     # no notifications from 10 pm to 8 am; the badge still counts, with 🔕
sound  = "claude=Glass, codex=Ping, *=Pop"  # know who's asking without looking
```

With `quiet` hours set, nothing pings you in those hours; when they end you get one banner instead of a
pile: "3 agents waited on you during quiet hours". Clicking it jumps to the first one.

`sound` gives each agent its own sound, matched on its name in the list; `*` covers the rest, and a single
name (`sound = "Glass"`) is for every agent. Sounds are the ones in `/System/Library/Sounds`: Basso, Blow,
Bottle, Frog, Funk, Glass, Hero, Morse, Ping, Pop, Purr, Sosumi, Submarine, Tink.

## Agents you start from Euclid

The `handoff` mod (⇧⌘A) and the `claude-sessions` plugin open agents in a new herdr tab while herdr
runs, named after what you handed off, so they show up here too. `herdr-run tab|split|split-down <command>`
does the same from your own actions. In `~/.config/euclid/config.toml`:

```toml
[[action]]                                   # type a task, ⌘1: Claude starts on it in a new herdr tab
name = "Claude in a new herdr tab"
run  = 'herdr-run tab claude "$1"'

[[action]]                                   # ⌘2: pi beside the pane you're in
name = "pi in a herdr split"
run  = 'herdr-run split pi "$1"'
```

They appear in Herdr Agents as soon as they start, and ping you like any other agent.
