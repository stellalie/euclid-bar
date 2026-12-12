# The Euclid plugin protocol

<!-- Generated from PluginGuide.guide in Sources/EuclidCore/Plugins/PluginGuide.swift; a test checks they match. -->

Plugins live in `~/.config/euclid/plugins/<id>/`. Their scripts print plain text or JSON, in any language;
nothing here needs Swift, an SDK or Euclid's source.

The protocol is open. Write plugins for it, share them (`euclid-bar --plugin add <git url>` installs one),
or build another app that runs them. Euclid keeps a plugin written to this page working.

This is the same text Euclid gives a coding agent when it writes a plugin for you, so it's complete by design.

A plugin is a folder here with a `plugin.toml` and the scripts it runs. It can add things
to the bar (search items, answers, badges, actions) or change how Euclid behaves (hooks and
keys: a "mod"). Euclid reloads it when you save, so write it, try it, and it's live. This file is the whole format.

## Make one (people and coding agents)

1. Make a folder: `~/.config/euclid/plugins/<id>/` (lowercase, no spaces; the id is the folder name).
2. Write `plugin.toml` and a script (any language; make it executable with `chmod +x`).
3. Try it: `/Applications/Euclid.app/Contents/MacOS/euclid-bar --try-plugin <id> [query]`.
   It runs every part once and prints the rows, the badge text or the exact error. Fix and repeat.
4. It's already live: open Euclid (⌥Space). Problems show in the footer and in `--check-config`.

## plugin.toml

```toml
name = "GitHub"                    # shown as the section title
description = "What it does, one line"

[source]                           # items in search, refreshed in the background
run = "./items.sh"                 # runs in this folder, in your login shell
refresh_minutes = 5                # 1–1440, default 10

[answer]                           # replies to what you type, below the instant results
run    = "./tz.sh"                 # gets the text as $1 (and $EUCLID_QUERY)
prefix = "tz"                      # `tz 3pm` runs it with "3pm"
match  = '^\d+(am|pm)$'            # and/or: runs on the whole query when it matches
                                   # one of the two is required; 2 s limit
on_enter = true                    # optional: show “Ask”, run on ↵ with up to 60 s (an AI model)

[badge]                            # a short status chip on the search bar
run   = "./today.sh"               # first line of output, up to 40 characters; empty = hidden
icon  = "gauge"                    # optional SF Symbol name
refresh_minutes = 5                # default 5
click = 'ghostty-run tab ccusage'  # optional: runs when you click the badge

[[action]]                         # added to ⌘K, after your own actions
name = "Search GitHub code"
run  = 'open "https://github.com/search?type=code&q=$EUCLID_QUERY_URL"'

[settings]                         # defaults; users override in config.toml: [plugin.<id>]
limit = 30                         # scripts get $EUCLID_SETTING_LIMIT
```

Every part is optional, but a plugin needs at least one of `[source]`, `[answer]`, `[badge]`
or `[[action]]`.

## What scripts print

One JSON object per line (or a single JSON array). Only `title` is required.

```json
{"title":"Fix login on Safari","subtitle":"acme/web · #412","open":"https://github.com/acme/web/pull/412","label":"Review","suggest":true}
```

| Field | Meaning |
|---|---|
| `title` | The row's text (searched) |
| `subtitle` | Second line (searched) |
| `open` | `↵` opens this URL or file path |
| `paste` | `↵` pastes this text into the app you were in |
| `copy` | `↵` copies this text (and `⌘C` copies it) |
| `run` | `↵` runs this shell command in the plugin folder |
| `icon` | SF Symbol name (`arrow.triangle.pull`), an emoji (`🌤`) or an image file path (`~/pics/a.png`, or relative to the plugin folder) |
| `label` | Shown on the right; default: the plugin's name |
| `preview` | Text for the preview pane (`→`) |
| `id` | Stable identity, so Euclid learns what you pick; default: `open`, then `title` |
| `suggest` | `true` = also shown when the search box is empty (3 per plugin) |
| `arguments` | Up to 3 fields to fill in before `run` runs (see below) |
| `actions` | More things to do with it, shown by `⌘K`: a list of items like this one (up to 20) |

`↵` does the first of `open`, `paste`, `copy`, `run` that is set, else its first action. All fields are strings except
`suggest` and `arguments`. Print errors to stderr and exit non-zero: Euclid shows the first stderr line.

### Arguments: ask before running

An item with `run` can ask for up to 3 values first. `↵` shows the fields in the search bar
(`tab` moves between them, `↵` runs, `esc` cancels); the values reach `run` as `$1`–`$3` and
`$EUCLID_ARG_1`–`3`. Same format as a Raycast script's `@raycast.argument1`:

```json
{"title":"Weather","run":"./weather.sh","arguments":[
  {"type":"text","placeholder":"City"},
  {"type":"dropdown","placeholder":"Units","optional":true,"data":[{"title":"Metric","value":"m"},{"title":"US","value":"u"}]}]}
```

`type` is `text` (default), `password` (hidden as you type) or `dropdown` (pick one of `data`;
the script gets its `value`). `optional: true` fields may stay empty.

### What `run` prints: effects and views

When `↵` runs an item's `run` (or you click a badge), Euclid reads what it prints, like a key's
output (see Mods below): `{"notice":"Volume 40%"}` shows in the footer with the panel still
open, `{"copy":…}`, `{"paste":…}`, `{"open":…}` and `{"show":…}` work too. It waits up to 1 s
with the panel open; a slower command keeps going in the background and its effects still apply.

A script can also open a view in the panel by printing a header line first:

```sh
echo '{"view":"grid","title":"Emoji","placeholder":"Search emoji…","columns":8}'
echo '{"title":"grinning face","icon":"😀","paste":"😀"}'     # items, as a source prints them
```

| View | Shows |
|---|---|
| `list` | The item lines after the header, as rows. Typing filters them. |
| `grid` | The same, as tiles: big `icon` (emoji, image or symbol) with the title under it. `columns`: 3–10, default 6. |
| `detail` | Everything printed after the header, as text to read; `"code":true` for monospaced output. `↵` or `⌘C` copies it. |

`esc` goes back. Items in a view work like any item, so a `run` can open another view
(a confirm step, a drill-down).

**Actions.** An item's `actions` are items too (`open`, `copy`, `run`, `arguments`…). `⌘K` on it
opens them as a list; `↵` runs one and goes back, and a live view under it reloads:

```json
{"title":"Fix login","open":"https://github.com/acme/web/pull/412","actions":[
  {"title":"Copy URL","copy":"https://github.com/acme/web/pull/412"},
  {"title":"Approve","run":"gh pr review https://github.com/acme/web/pull/412 --approve"},
  {"title":"Comment…","run":"./comment.sh 412","arguments":[{"placeholder":"Comment"}]}]}
```

**Search as you type.** Add `"search":"./find.sh"` to a list or grid header and Euclid hands what
you type to that command as `$1` after each pause (0.15 s), and shows exactly the rows it prints
(no header needed). Use it when only the script can search: an API, a server, a big index.

**Live views.** Add `"reload"` to the header, a command that prints the view again, and Euclid
keeps it current without the script remembering anything: it reruns it after a `run` in the view
that printed no new view (a kill, a stop), when you come back to it with `esc`, and every
`refresh_seconds` (1–3600) while it's on screen. The rows change in place: your filter text stays
and the selection follows its item (give items an `id`). Only one reload runs at a time, and none
while the panel is closed. Keep `reload` fast (well under a second): it's the whole refresh.

```sh
echo '{"view":"list","title":"Processes","reload":"./list.sh","refresh_seconds":3}'
```

### dmenu: pick from any list

`euclid-bar --pick` reads lines from stdin, opens the panel to pick one and prints it
(exit 1 if you press `esc`). Lines can be plain text or JSON items (for icons and subtitles);
the chosen line is printed exactly as it came in. `--grid` shows tiles, `--prompt "Branch"`
sets the placeholder.

```sh
git branch --format='%(refname:short)' | euclid-bar --pick --prompt Branch | xargs git switch
```

## What scripts get

- Working directory: the plugin folder. `$EUCLID_PLUGIN_DIR` is its path.
- `$1` and `$EUCLID_QUERY`: the text (answers and actions); `$EUCLID_QUERY_URL`: URL-encoded.
- `$EUCLID_SETTING_<KEY>` for each setting, uppercased.
- `~/.config/euclid/bin` first on PATH: `ghostty-run tab|split|window <cmd>` opens a
  terminal running a command.
- `[env]` from config.toml. Scripts run in a login shell, so Homebrew tools are on PATH.

The text you type is only ever passed as `$1` and environment variables, never pasted into a
command, so quote it: `"$1"`.

## Mods: hooks and keys

A plugin can also change how Euclid behaves. Same folder, same scripts.

```toml
[[on]]                             # run when something happens
event = "clipboard"                # clipboard: you copied text ($1 = the text)
run   = "./clean.sh"               # open: the panel opened ($1 = the app you were in)
                                   # choose: you picked a result with ↵ ($1 = its URL, path or text)
                                   # app: you switched apps ($1 = the app's name)

[[key]]                            # a shortcut in the panel, on the selected result
key  = "cmd+g"                     # needs a modifier; Euclid's own keys (⌘K, ⌘C, ⌘/, ⌘1…) are taken
name = "Open in GitHub Desktop"    # shown in the footer when it applies
when = ["github", "project"]       # optional: kinds it applies to, or a plugin's id
run  = 'open -a "GitHub Desktop" "$1"'   # $1 = the result's URL, path or text
```

Kinds: `app` `project` `file` `clip` `snippet` `note` `history` `action` `answer`
`command` `plugin` (a plugin's own items also match their plugin's id). Keys and `choose` hooks
also get `$EUCLID_ITEM_KIND`, `_TITLE`, `_SUBTITLE`, `_URL`, `_PATH`, `_TEXT` and `_PLUGIN`.

A hook or key script can ask Euclid to do something by printing JSON lines (anything else it
prints is ignored):

```json
{"notice":"Cleaned a tracking link"}   shown in the panel's footer
{"copy":"https://example.com/x"}       put on the clipboard (a clipboard hook doesn't see its own copy)
{"paste":"Fixed text"}                 keys only: paste into the app you were in
{"show":"A long answer…"}              keys only: open the panel with this text to read
{"open":"https://example.com"}         open a URL or file
{"query":"jira "}                      open hooks only: start the search with this text
```

Hooks run in the background with a 10 s limit and never slow the panel down; keys get 60 s
(enough for an AI CLI). Try one with
sample text: `euclid-bar --try-plugin <id> "https://example.com/?utm_source=x"`. Keys aren't run
by `--try-plugin`; it checks them and lists them.

## Port a Raycast extension

Most Raycast extensions are an API or a CLI plus lists, and port to a plugin. Ask your agent:

> Port the Raycast extension at <github.com/raycast/extensions/tree/main/extensions/NAME> to a
> Euclid plugin in ~/.config/euclid/plugins/NAME. Read its package.json and src/ to see each
> command and what it calls, then follow ~/.config/euclid/plugins/AGENTS.md:
> a command with a list → a source row whose `run` opens a list view; `<List.Item>` → an item;
> its `<ActionPanel>` → the item's `actions` (first one = ↵); `onSearchTextChange` that calls a
> server → `"search"`; `useCachedPromise` / `setInterval` / `revalidate` → `"reload"` with
> `refresh_seconds`; `<Detail markdown>` → a detail view; `<Form>` with ≤3 fields → `arguments`;
> preferences → `[settings]`; tokens → the Keychain (`security find-generic-password`).
> Prefer the service's CLI (gh, docker, brew, kubectl) over raw HTTP. Keep each script fast.
> Check it with `euclid-bar --try-plugin NAME` until it runs clean, and tell me what you left out.

What doesn't port: extensions that need Raycast's AI, a browser extension, window management, or
forms with more than 3 fields. Worked examples: `docker` and `kill-process` (Raycast has both),
`github` (search, actions).

## Rules of thumb

- Keep sources fast and quiet: they run in the background with a 30 s limit, answers with 2 s.
- Put secrets in the Keychain and read them in the script:
  `security find-generic-password -s my-service -w`. Never in plugin.toml.
- At most 2,000 items per source.
- A team can share plugins from a repo: `[plugins] paths = ["~/work/team/euclid-plugins"]`.
- Turn one off without deleting it: `[plugins] disabled = ["<id>"]`.

## Examples

`euclid-bar --plugin add <name>` writes a working example into this folder. Read them, copy them,
change them:

- `github`: your PRs, review requests and issues, through the `gh` CLI; ⌘K copies, approves or
  comments; `gh <words>` searches issues and PRs as you type (a source, `actions`, a `search` view).
- `linear`: Linear issues assigned to you, through the GraphQL API (a source, key in the Keychain).
- `bitbucket`: your PRs, review requests and repos, Cloud or Data Center (a source, token in the Keychain).
- `jira`: your issues and ones you viewed; `ABC-123` opens any issue; ⇧⌘C copies a branch name
  (a source, an answer with a `match`, and a `[[key]]`).
- `slack`: jump to channels, and `slack <words>` searches messages (a source and an answer).
- `tokens`: today's Claude Code tokens and cost on the bar, through `ccusage` (a badge).
- `define`: `define <word>` from the macOS Dictionary, in JavaScript for Automation (an answer).
- `currency`: `100 usd to eur` with daily rates, cached (an answer with a `match`).
- `contacts`: people in Contacts, through JavaScript for Automation (a source).
- `shortcuts`: run your Shortcuts, through the `shortcuts` CLI (a source and an action).
- `cleanlinks`: strips tracking parameters from links you copy (a `clipboard` hook).
- `reveal`: ⇧⌘R shows the selected file, project or app in Finder (a `[[key]]`).
- `handoff`: ⇧⌘A on any result opens your agent CLI (claude, codex, gemini) in a new terminal,
  already told about it; projects and files open in their folder (a `[[key]]` on every kind).
- `ai`: `ai <question>` answers in the bar; on a clip ⇧⌘F fixes the writing and pastes it back,
  ⇧⌘T translates, ⇧⌘E explains; ⇧⌘↵ on an answer continues in a terminal with your AI CLI.
  Apple's on-device model by default, or the `claude`, `codex` or `gemini` CLI you're logged into
  (an `on_enter` answer and `[[key]]`s).
- `raycast`: runs Raycast script commands from a folder (default `~/.config/euclid/raycast`):
  each script is a row, `rc <name> <args>` runs one with arguments. Reads `@raycast.title`, `mode`
  (silent, compact, fullOutput, inline), `argument1`–`3`, `needsConfirmation`, `icon`,
  `packageName` and `currentDirectoryPath`. Clone github.com/raycast/script-commands and pick some
  (a source, an answer, views and arguments).
- `emoji`: “Emoji” opens a grid of every emoji; `emoji heart` lists matches. ↵ pastes (a grid view).
- `volume`: Volume Up / Down / Mute rows, `vol 40`, and Set Volume with a dropdown (effects and arguments).
- `kill-process`: your processes, busiest first, refreshing every 3 s; ↵ quits one, ↵ again
  force-quits; `kill chrome` finds one (a live view and an answer).
- `docker`: your containers, live: logs (live too), a shell, open its port, start, stop, restart
  (live views that drill down).
- `herdr`: your herdr coding agents, the ones waiting on you first, live; ↵ jumps to the pane;
  agents that need you show on the empty bar, and a badge says how many (a source with
  `suggest`, a badge and a live view).
- `claude-sessions`: your recent Claude Code sessions by title, folder and age; ↵ resumes one
  in a terminal, in its own folder (a source that reads local files).
