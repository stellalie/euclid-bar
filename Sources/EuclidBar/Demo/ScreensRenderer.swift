import AppKit
import EuclidCore
import ImageIO
import UniformTypeIdentifiers

/// `euclid-bar --render-screens <dir>`: screenshots of each panel state plus `flow.gif`,
/// an animation of the panel growing, shrinking and opening the preview, and `clips/<name>.mp4`,
/// a few seconds of video leading up to each screenshot (the website shows one per feature).
///
/// Like `--render-demo`, every frame is the real LauncherViewController rendered
/// offscreen with sample data. Size changes are drawn as the real app animates them
/// (the panel's own preferred size, eased out over 80 ms); the GIF plays them at half speed.
@MainActor
enum ScreensRenderer {
    static let canvas = NSSize(width: 1240, height: 680)
    static let scale: CGFloat = 2
    /// Where the panel's top edge sits, like the app's fixed anchor.
    static let panelTop: CGFloat = 600

    struct Frame { let image: CGImage; let duration: Double }

    static func render(to dir: URL) throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try renderBrand(to: dir)
        let clips = DemoRenderer.sampleHistory()
        let vc = LauncherViewController(items: { clips.items })
        var size = LauncherViewController.size
        vc.onPreferredSizeChange = { size = $0 }
        wire(vc, clips: clips)
        // Host it in a window (never shown), like the real panel: the layout engine lives there.
        let window = offscreenWindow(for: vc)
        let view = vc.view
        vc.defaultAppearance = NSAppearance(named: .darkAqua)
        vc.tip = Tips.all[0]
        vc.demoSetQuery("")

        var frames: [Frame] = []
        var shown = size
        var shotNumber = 0
        var clipStart = 0
        let clipsDir = dir.appendingPathComponent("clips")
        try FileManager.default.createDirectory(at: clipsDir, withIntermediateDirectories: true)

        /// Let async work (app icons) land, then draw the panel at `size`.
        func settle() { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        func panelImage(at s: NSSize) -> CGImage {
            window.setContentSize(s)
            // The real panel sizes itself the same way, so a mismatch is a layout bug: fail the check.
            if abs(view.frame.height - s.height) >= 1 || abs(view.frame.width - s.width) >= 1 {
                print("error: panel took \(view.frame.size) for \(s) (fitting \(view.fittingSize))")
                for c in view.subviews.flatMap({ $0.constraintsAffectingLayout(for: .vertical) }) { print("  \(c)") }
                for v in view.subviews.flatMap(\.subviews) {
                    print("  \(v.className) \(v.frame) intrinsic \(v.intrinsicContentSize) hug \(v.contentHuggingPriority(for: .vertical).rawValue)")
                }
                exit(1)
            }
            return DemoRenderer.snapshot(view)
        }
        /// Animate from the last drawn size to the current one, then hold.
        func step(_ caption: String, hold: Double, name: String? = nil) throws {
            settle()
            let target = size
            if target != shown {
                let steps = 5
                for i in 1...steps {
                    let t = easeOut(Double(i) / Double(steps))
                    let s = NSSize(width: lerp(shown.width, target.width, t), height: lerp(shown.height, target.height, t))
                    frames.append(Frame(image: compose(panelImage(at: s), size: s, caption: caption), duration: 0.16 / Double(steps)))
                }
                shown = target
            }
            let image = compose(panelImage(at: target), size: target, caption: caption)
            frames.append(Frame(image: image, duration: hold))
            if let name {
                shotNumber += 1
                try writePNG(image, to: dir.appendingPathComponent(String(format: "%02d-%@.png", shotNumber, name)))
                try DemoRenderer.writeMP4(frames[clipStart...].map { .init(image: $0.image, duration: $0.duration) }, size: canvas, to: clipsDir.appendingPathComponent("\(name).mp4"))
                clipStart = frames.count
            }
        }
        func type(_ text: String, caption: String, from prefix: String = "") throws {
            for i in 1...text.count {
                vc.demoSetQuery(prefix + String(text.prefix(i)))
                try step(caption, hold: 0.12)
            }
        }

        try step("Empty box: suggestions, plugin picks, clipboard", hold: 1.8, name: "empty")
        vc.demoPageScopes(true)
        try step("+ N more: the rest of the sources, then every shortcut", hold: 1.4)
        vc.demoPageScopes(false)
        vc.demoSetQuery("")
        try type("rebase", caption: "Sections, matched letters highlighted, search speed in the footer")
        vc.setContentResults([
            ContentHit(ref: "/Users/me/Notes/Git tips.md", title: "Git tips", snippet: "…interactive rebase: squash, fixup, reword…"),
        ], for: "rebase")
        try step("Sections, matched letters highlighted, search speed in the footer", hold: 2.0, name: "search-sections")

        vc.demoSetQuery("")
        try type("1697040000", caption: "Developer answers: epoch → date")
        try step("Developer answers: epoch → date", hold: 1.6, name: "epoch")
        vc.demoSetQuery("#7c5cff")
        try step("Colours with a swatch", hold: 1.4, name: "colour")
        vc.demoSetQuery(#"{"name":"euclid","fast":true}"#)
        try step("JSON: pretty or minified", hold: 1.4, name: "json")

        vc.demoSetQuery("docker")
        vc.demoSelect(row: 1)
        try step("↑/↓ through results opens the preview", hold: 0.8)
        vc.demoMove(by: -1) // back up to the clip: the site's preview clip shows its code card
        try step("↑/↓ through results opens the preview", hold: 2.0, name: "preview-clip")
        vc.demoTogglePreview()
        try step("esc closes it", hold: 0.8)

        vc.demoSetQuery("standup")
        try step("Snippets: the keyword pins it first", hold: 1.6, name: "snippet")

        vc.demoSetQuery("")
        try type("explain git reflog", caption: "No match? Your actions are right there")
        try step("No match? Your actions are right there", hold: 1.4, name: "no-match-actions")
        vc.demoToggleActions()
        try step("⌘K lists every action", hold: 1.6, name: "actions")
        vc.demoToggleActions()

        vc.commands = AppCommand.updates(UpdateSettings(), version: "1.0.0", enabled: true)
        vc.demoSetQuery("")
        try type("update", caption: "Updates: check now, or let them install automatically")
        vc.demoSelect(row: 1)
        try step("Updates: check now, or let them install automatically", hold: 1.8, name: "updates")

        vc.commands += AppCommand.licence(summary: "Unregistered", licensed: false, work: true)
        vc.licenceNote = "Unregistered"
        vc.notice = "Your 30-day trial is over. Euclid keeps working; search “licence” to buy or register."
        vc.demoSetQuery("")
        try type("licence", caption: "After the trial: still works, says Unregistered, reminds every 3 days")
        try step("After the trial: still works, says Unregistered, reminds every 3 days", hold: 2.0, name: "licence")
        vc.notice = nil
        vc.licenceNote = ""

        var compact = Appearance()
        compact.density = .compact
        compact.accent = "#ff8a3d"
        vc.theme = Theme(compact)
        vc.demoSetQuery("git")
        try step("[appearance] density = \"compact\", accent = \"#ff8a3d\"", hold: 2.0, name: "compact-accent")

        vc.theme = Theme(Appearance())
        vc.commands += [.expansion(enabled: false)]
        vc.demoSetQuery("")
        try type("expansion", caption: "Text expansion: type a snippet's keyword in any app")
        try step("Text expansion: type a snippet's keyword in any app", hold: 1.8, name: "expansion")
        vc.demoSetQuery("term")
        try step("[hotkeys] Terminal = \"ctrl+opt+t\" opens it from anywhere", hold: 1.8, name: "hotkeys")
        vc.badges = [.init(pluginID: "tokens", text: "1.2M tok · $4.10", icon: "gauge.with.dots.needle.33percent", hasClick: true)]
        vc.demoSetQuery("")
        try type("filters", caption: "Plugins: GitHub from a script, today's Claude tokens as a badge")
        try step("Plugins: GitHub from a script, today's Claude tokens as a badge", hold: 2.0, name: "plugins")

        // One scene per example plugin, for the website's Plugins page.
        vc.demoSetQuery("")
        try step("tokens plugin: a badge on the bar, refreshed every 5 minutes", hold: 2.0, name: "plugin-tokens")
        vc.badges = []
        let sources = samplePluginSources()
        let items = sources.enumerated().map { $0.element.item.searchItem(id: $0.offset) }
        vc.pluginProvider = { items }
        vc.pluginEntry = { sources[safe: $0] }
        func plugin(_ query: String, caption: String, name: String, answers: [PluginService.Entry] = []) throws {
            vc.demoSetQuery("")
            try type(query, caption: caption)
            if !answers.isEmpty { vc.setPluginAnswers(answers, for: query) }
            try step(caption, hold: 2.0, name: name)
        }
        try plugin("onboarding", caption: "linear plugin: issues assigned to you", name: "plugin-linear")
        try plugin("slack deploy failed", caption: "slack plugin: type slack and words to search messages", name: "plugin-slack",
                   answers: sampleSlackMatches())
        try plugin("lovelace", caption: "contacts plugin: people by name, company, email or phone", name: "plugin-contacts")
        try plugin("log water", caption: "shortcuts plugin: ↵ runs a shortcut", name: "plugin-shortcuts")
        try plugin("define serendipity", caption: "define plugin: the macOS Dictionary, inline", name: "plugin-define", answers: [
            entry("define", "Dictionary", PluginItem(
                title: "serendipity: the occurrence of events by chance in a happy or beneficial way",
                subtitle: "serendipity · Dictionary", open: "dict://serendipity", icon: "character.book.closed")),
        ])
        try plugin("100 usd to eur", caption: "currency plugin: daily rates, no API key", name: "plugin-currency", answers: [
            entry("currency", "Currency", PluginItem(
                title: "86.12 EUR", subtitle: "100 USD · 1 USD = 0.8612 EUR · sample rate", copy: "86.12",
                icon: "dollarsign.arrow.circlepath", label: "Currency")),
        ])
        if case .success(let g) = HotkeySpec.parse("cmd+g") {
            vc.modKeys = [("github", Plugin.Key(key: g, name: "GitHub Desktop", run: "open -a 'GitHub Desktop' \"$1\"", when: ["github"]))]
        }
        vc.demoSetQuery("filters")
        try step("A mod's [[key]]: ⌘G opens the selected PR in GitHub Desktop", hold: 1.8, name: "mod-key")
        vc.modKeys = []

        vc.commands += AppCommand.settingsWithAI(problems: true)
        vc.demoSetQuery("")
        try type("settings", caption: "Change settings in plain words with any AI chat")
        try step("Change settings in plain words with any AI chat", hold: 2.0, name: "settings-ai")

        try SettingsDialogs.renderFlow(to: dir, snapshot: DemoRenderer.snapshot) { image, name, caption in
            var size = NSSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
            let room: CGFloat = 540 // above the caption
            if size.height > room { size = NSSize(width: (size.width * room / size.height).rounded(), height: room) }
            try writePNG(compose(image, size: size, caption: caption), to: dir.appendingPathComponent("\(name).png"))
        }

        // Every built-in theme, last so the numbers of the shots above stay put.
        for name in Themes.names.dropFirst() {
            var look = Appearance()
            look.theme = name
            look.palette = Themes.builtIn[name]
            vc.theme = Theme(look)
            vc.demoSetQuery("git")
            try step("[appearance] theme = \"\(name)\"", hold: 1.2, name: "theme-\(name)")
        }
        vc.theme = Theme(Appearance())

        // Plugin views, typed arguments and --pick (after the themes, so earlier shot numbers stay put).
        let emoji = sampleEmoji()
        vc.demoSetQuery("")
        vc.present(PluginView(layout: .grid, title: "Emoji", placeholder: "Search emoji…", columns: 8, items: emoji),
                   pluginID: "emoji", pluginName: "Emoji")
        try step("emoji plugin: a script prints {\"view\":\"grid\"} and its items; ↵ pastes", hold: 2.0, name: "view-grid")
        try type("heart", caption: "Typing filters the grid")
        try step("Typing filters the grid", hold: 1.6, name: "view-grid-filter")
        vc.prepareForShow()
        vc.present(PluginView(layout: .detail, title: "Weather", text: sampleWeather, code: true), pluginID: "raycast", pluginName: "Raycast scripts")
        try step("raycast plugin: a fullOutput script command, shown as a detail view", hold: 2.0, name: "view-detail")
        vc.prepareForShow()
        let weather = PluginItem(title: "Weather", subtitle: "Web", run: "./run.sh weather.sh", icon: "🌤", label: "Script", arguments: [
            PluginArgument(placeholder: "City"),
            PluginArgument(type: .dropdown, placeholder: "Units", optional: true,
                           data: [.init(title: "Metric", value: "m"), .init(title: "US", value: "u")]),
        ])
        vc.present(PluginView(layout: .list, title: "Raycast scripts", items: [weather]), pluginID: "raycast", pluginName: "Raycast scripts")
        vc.demoActivate()
        try step("Typed arguments: ↵ asks for a script's @raycast.argument fields, tab moves, ↵ runs", hold: 2.0, name: "arguments")
        vc.prepareForShow()
        vc.standalone = true
        let branches = ["main", "claude/project-thread-f6u4dp", "feature/grid-view", "fix/safari-export", "release/1.4"]
        vc.present(PluginView(layout: .list, title: "Branch", placeholder: "Branch…", items: branches.map {
            PluginItem(title: $0, icon: "arrow.triangle.branch")
        }), pluginID: "pick", pluginName: "Pick")
        try step("git branch | euclid-bar --pick --prompt Branch: dmenu for the Mac", hold: 2.0, name: "pick")
        vc.standalone = false
        vc.prepareForShow()

        // Live views (kill-process, docker): a reload swaps the rows in place.
        func process(_ name: String, _ cpu: String, _ mem: String, _ pid: Int, app: String? = nil) -> PluginItem {
            PluginItem(title: name, subtitle: "\(cpu)% CPU · \(mem) · PID \(pid)", run: "./kill.sh \(pid)",
                       icon: app ?? "gearshape", id: "pid:\(pid)")
        }
        let processes = [
            process("Safari", "38.2", "1.4 GB", 812, app: "/Applications/Safari.app"),
            process("node", "21.7", "512 MB", 4410),
            process("Terminal", "9.3", "210 MB", 655, app: "/System/Applications/Utilities/Terminal.app"),
            process("Finder", "1.2", "98 MB", 402, app: "/System/Library/CoreServices/Finder.app"),
            process("mds_stores", "0.8", "64 MB", 311),
        ]
        vc.present(PluginView(layout: .list, title: "Processes", placeholder: "Filter processes…", items: processes,
                              reload: "./list.sh", refreshSeconds: 3), pluginID: "kill-process", pluginName: "Kill Process")
        try step("kill-process plugin: a live view, refreshed every 3 s; ↵ quits, ↵ again force-quits", hold: 2.0, name: "live-processes")
        vc.prepareForShow()
        let containers = [
            PluginItem(title: "web", subtitle: "nginx:1.27 · Up 3 minutes", run: "./container.sh a1", icon: "🟢", id: "docker:a1"),
            PluginItem(title: "api", subtitle: "acme/api:dev · Up 2 hours", run: "./container.sh b2", icon: "🟢", id: "docker:b2"),
            PluginItem(title: "db", subtitle: "postgres:16 · Exited (0) 2 hours ago", run: "./container.sh c3", icon: "⚪️", id: "docker:c3"),
        ]
        vc.present(PluginView(layout: .list, title: "Containers", placeholder: "Filter containers…", items: containers,
                              reload: "./containers.sh", refreshSeconds: 3), pluginID: "docker", pluginName: "Docker")
        try step("docker plugin: containers, live; ↵ opens logs, a shell, its port, start, stop, restart", hold: 2.0, name: "live-docker")
        let webActions = [
            PluginItem(title: "Logs", run: "./logs.sh a1", icon: "doc.text"),
            PluginItem(title: "Open Shell", run: "./shell.sh a1", icon: "terminal"),
            PluginItem(title: "Restart", run: "./act.sh restart a1", icon: "arrow.clockwise"),
            PluginItem(title: "Stop", run: "./act.sh stop a1", icon: "stop.fill"),
            PluginItem(title: "Copy ID", copy: "a1", icon: "doc.on.doc"),
        ]
        vc.present(PluginView(layout: .list, title: "web", placeholder: "Actions for web…", items: webActions),
                   pluginID: "docker", pluginName: "Docker", isActions: true)
        try step("⌘K on a row: its own actions (an item's \"actions\"); ↵ runs one and goes back", hold: 2.0, name: "item-actions")
        vc.prepareForShow()

        // ⇥ filters and ⌘/ (last, so earlier shot numbers stay put).
        vc.demoSetQuery("")
        try type("clip", caption: "Type a source's name…")
        vc.demoTab()
        try step("…and ⇥: only the clipboard", hold: 1.4)
        try type("kube", caption: "⇥ narrows to one source; esc goes back to everything")
        try step("⇥ narrows to one source; esc goes back to everything", hold: 2.0, name: "filter")
        vc.demoTogglePreview()
        try step("→ previews it: a card with light syntax colour", hold: 2.0, name: "filter-preview")
        vc.prepareForShow()
        vc.demoShowShortcuts()
        try step("⌘/ lists every key, source, alias and keyword, from your config", hold: 2.0, name: "shortcuts")
        vc.prepareForShow()

        // `[search] sources` (or dragging a chip): your order on the chips and for ⇥.
        vc.sourceOrder = ["clipboard"]
        vc.demoSetQuery("")
        try step("Drag a chip to reorder; saved as [search] sources", hold: 1.6, name: "sources-order")
        vc.demoTab()
        try step("⇥ follows it: Clipboard first", hold: 1.6, name: "sources-tab")
        vc.sourceOrder = []
        vc.prepareForShow()

        // Agents: the herdr plugin (who needs you, live) and claude-sessions (pick a session back up).
        vc.badges = [.init(pluginID: "herdr", text: "1 needs you · 2 working", icon: "person.2.wave.2", hasClick: true)]
        vc.demoSetQuery("")
        try step("herdr plugin: the badge says when an agent needs you; click it to jump there", hold: 2.0, name: "herdr-badge")
        let agents = [
            PluginItem(title: "codex", subtitle: "needs you · ~/code/web", run: "./focus.sh w1:p2", icon: "🔴", id: "herdr:w1:p2"),
            PluginItem(title: "pi", subtitle: "done · ~/code/euclid", run: "./focus.sh w2:p1", icon: "🟢", id: "herdr:w2:p1"),
            PluginItem(title: "claude", subtitle: "working · ~/code/api", run: "./focus.sh w1:p1", icon: "🟡", id: "herdr:w1:p1"),
            PluginItem(title: "claude", subtitle: "working · ~/code/infra", run: "./focus.sh w3:p1", icon: "🟡", id: "herdr:w3:p1"),
            PluginItem(title: "shell", subtitle: "idle · ~", run: "./focus.sh w2:p2", icon: "⚪️", id: "herdr:w2:p2"),
        ]
        vc.present(PluginView(layout: .list, title: "Herdr Agents", placeholder: "Filter agents…", items: agents,
                              reload: "./agents.sh", refreshSeconds: 2), pluginID: "herdr", pluginName: "Herdr")
        try step("herdr plugin: your agents, live, the ones waiting on you first; ↵ jumps to the pane", hold: 2.2, name: "live-herdr")
        vc.prepareForShow()
        vc.badges = []
        func session(_ id: String, _ title: String, _ subtitle: String) -> PluginService.Entry {
            entry("claude-sessions", "Claude Sessions", PluginItem(title: title, subtitle: subtitle, run: "./resume.sh \(id)",
                                                                   icon: "sparkles", label: "Claude", id: "claude:\(id)"))
        }
        let sessions = [
            session("1", "Fix login redirect on Safari", "~/code/web · fix/safari-login · 2 h ago"),
            session("2", "Login rate limiting for the API", "~/code/api · main · 1 d ago"),
            session("3", "Why is CI red on the login tests", "~/code/web · main · 3 d ago"),
        ]
        let sessionItems = sessions.enumerated().map { $0.element.item.searchItem(id: $0.offset) }
        vc.pluginProvider = { sessionItems }
        vc.pluginEntry = { sessions[safe: $0] }
        vc.demoSetQuery("")
        try type("login", caption: "claude-sessions plugin: find a Claude Code session by what it was about")
        try step("claude-sessions plugin: ↵ resumes it in Ghostty, in its own folder", hold: 2.2, name: "claude-sessions")
        vc.pluginProvider = { [] }
        vc.prepareForShow()

        // The first thing a new install shows (after the diagnostics question). Last, so the other shots keep their numbers.
        vc.notice = AppDelegate.welcome(hotkey: "⌥Space")
        vc.demoSetQuery("")
        try step("First launch: one line on how to come back", hold: 2.0, name: "welcome")
        vc.notice = PanelController.copiedOnlyNotice
        try step("↵ on a clip without Accessibility copies, and says so next time", hold: 2.0, name: "copied-only")
        vc.notice = nil

        try writeGIF(frames, to: dir.appendingPathComponent("flow.gif"))
        let total = frames.reduce(0) { $0 + $1.duration }
        print("rendered \(shotNumber) screenshots and \(frames.count) frames (\(String(format: "%.1f", total))s) → \(dir.path)")
    }

    // MARK: - Sample data

    /// The emoji plugin's grid, from its own data.
    static func sampleEmoji() -> [PluginItem] {
        (PluginGuide.examples["emoji"]?.first { $0.name == "emoji.tsv" }?.text ?? "")
            .split(separator: "\n").prefix(400).map { line -> PluginItem in
                let f = line.split(separator: "\t").map(String.init)
                return PluginItem(title: f[1], subtitle: f.count > 2 ? f[2] : nil, copy: f[0], paste: f[0], icon: f[0], id: f[0])
            }
    }

    /// A Raycast fullOutput script's page.
    static let sampleWeather = """
        Weather for Sydney
            \\  /       Partly cloudy
          _ /"".-.     22 °C
            \\_(   ).   ↗ 11 km/h
            /(___(__)  10 km
                       0.0 mm
        """

    static func wire(_ vc: LauncherViewController, clips: ClipHistory) {
        let pages = DemoRenderer.samplePages()
        vc.historyProvider = { pages }
        vc.historyURL = { id in ["https://git-scm.com/docs/git-rebase",
                                 "https://stackoverflow.com/questions/5189560",
                                 "https://developer.apple.com/documentation/appkit/nspanel"][safe: id] }
        vc.clip = { clips.clip(id: $0) }
        let apps = [("Safari", "/Applications/Safari.app"), ("Terminal", "/System/Applications/Utilities/Terminal.app"),
                    ("Notes", "/System/Applications/Notes.app"), ("Calculator", "/System/Applications/Calculator.app")]
        let appItems = apps.enumerated().map { SearchItem(id: $0.offset, title: $0.element.0, subtitle: $0.element.1) }
        vc.appsProvider = { appItems }
        let projects = [ProjectEntry(name: "euclid-bar", path: "/Users/me/code/euclid-bar"),
                        ProjectEntry(name: "git-rebase-helper", path: "/Users/me/code/tools/git-rebase-helper")]
        let projectItems = projects.enumerated().map { $0.element.searchItem(id: $0.offset) }
        vc.projectsProvider = { projectItems }
        vc.project = { projects[safe: $0] }
        func gh(_ title: String, _ sub: String, _ url: String, _ label: String, icon: String = "arrow.triangle.pull") -> PluginService.Entry {
            .init(pluginID: "github", pluginName: "GitHub",
                  item: PluginItem(title: title, subtitle: sub, open: url, icon: icon, label: label))
        }
        let github = [
            gh("Add search filters to the public API", "acme/search · #231", "https://github.com/acme/search/pull/231", "Review"),
            gh("Filter results by repo in the CLI", "acme/cli · #57", "https://github.com/acme/cli/pull/57", "Your PR"),
            gh("Saved filters disappear after sign-out", "acme/web · #1204", "https://github.com/acme/web/issues/1204", "Issue",
               icon: "smallcircle.filled.circle"),
        ]
        let githubItems = github.enumerated().map { $0.element.item.searchItem(id: $0.offset) }
        vc.pluginProvider = { githubItems }
        vc.pluginEntry = { github[safe: $0] }
        vc.actions = [
            Action(name: "pi in Ghostty", run: #"ghostty-run tab pi "$1""#),
            Action(name: "Claude in a split", run: #"ghostty-run split claude "$1""#),
            Action(name: "Search web", run: #"open "https://www.google.com/search?q=$EUCLID_QUERY_URL""#),
            Action(name: "Search GitHub", run: #"open "https://github.com/search?type=code&q=$EUCLID_QUERY_URL""#),
        ]
        vc.snippets = [Snippet(name: "Standup template", keyword: "standup", text: "Yesterday:\nToday:\nBlockers: none ({date})")]
        vc.favorites = ["Terminal", "euclid-bar", "pi in Ghostty"]
        let hotkeys: [(String, CommandHotkey.Kind?, String)] = [("Terminal", nil, "ctrl+opt+t"), ("Standup template", .snippet, "ctrl+opt+s")]
        vc.hotkeys = hotkeys.compactMap { name, kind, key in
            (try? HotkeySpec.parse(key).get()).map { CommandHotkey(hotkey: $0, target: name, kind: kind) }
        }
    }

    static func entry(_ id: String, _ name: String, _ item: PluginItem) -> PluginService.Entry {
        .init(pluginID: id, pluginName: name, item: item)
    }

    /// Rows the linear, slack, contacts and shortcuts example plugins print.
    static func samplePluginSources() -> [PluginService.Entry] {
        [
            entry("linear", "Linear", PluginItem(title: "Onboarding checklist for new hires", subtitle: "ENG-311 · In Progress",
                                                 open: "https://linear.app/acme/issue/ENG-311", copy: "ENG-311", icon: "checklist", label: "ENG")),
            entry("linear", "Linear", PluginItem(title: "Onboarding emails go to spam", subtitle: "ENG-298 · Todo",
                                                 open: "https://linear.app/acme/issue/ENG-298", copy: "ENG-298", icon: "checklist", label: "ENG")),
            entry("slack", "Slack", PluginItem(title: "#deploys", subtitle: "Every production deploy", open: "slack://channel", icon: "number")),
            entry("contacts", "Contacts", PluginItem(title: "Ada Lovelace", subtitle: "Analytical Engines · ada@example.com",
                                                     open: "addressbook://ada", copy: "ada@example.com", icon: "person.crop.circle")),
            entry("shortcuts", "Shortcuts", PluginItem(title: "Log water", subtitle: "Shortcut", run: "shortcuts run 'Log water'",
                                                       icon: "square.2.layers.3d")),
        ]
    }

    static func sampleSlackMatches() -> [PluginService.Entry] {
        [
            ("deploy failed on web-3: health check timed out", "#deploys · deploybot"),
            ("rolled back, deploy failed again after the cache change", "#incidents · sam"),
        ].map { entry("slack", "Slack", PluginItem(title: $0.0, subtitle: $0.1, open: "https://acme.slack.com/archives/C1", icon: "bubble.left")) }
    }

    static func offscreenWindow(for vc: NSViewController) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: LauncherViewController.size),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentViewController = vc
        window.setContentSize(LauncherViewController.size)
        return window
    }

    // MARK: - Drawing

    static func compose(_ panel: CGImage, size: NSSize, caption: String) -> CGImage {
        let w = Int(canvas.width * scale), h = Int(canvas.height * scale)
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue)!
        ctx.scaleBy(x: scale, y: scale)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        NSAppearance(named: .darkAqua)!.performAsCurrentDrawingAppearance {
            NSGradient(colors: [NSColor(srgbRed: 0.10, green: 0.11, blue: 0.24, alpha: 1),
                                NSColor(srgbRed: 0.33, green: 0.16, blue: 0.42, alpha: 1),
                                NSColor(srgbRed: 0.86, green: 0.40, blue: 0.36, alpha: 1)])!
                .draw(in: NSRect(origin: .zero, size: canvas), angle: 35)
            let rect = NSRect(x: ((canvas.width - size.width) / 2).rounded(), y: panelTop - size.height, width: size.width, height: size.height)
            DemoRenderer.card(rect, radius: 16, fill: NSColor(white: 0.13, alpha: 0.94))
            NSGraphicsContext.current!.cgContext.draw(panel, in: rect)
            let s = NSAttributedString(string: caption, attributes: [
                .font: NSFont.systemFont(ofSize: 19, weight: .semibold), .foregroundColor: NSColor.white,
            ])
            let pill = NSRect(x: (canvas.width - s.size().width) / 2 - 16, y: 24, width: s.size().width + 32, height: s.size().height + 14)
            NSColor.black.withAlphaComponent(0.35).setFill()
            NSBezierPath(roundedRect: pill, xRadius: pill.height / 2, yRadius: pill.height / 2).fill()
            s.draw(at: NSPoint(x: pill.minX + 16, y: pill.minY + 7))
        }
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()!
    }

    /// The app icon and the menu bar glyph (light and dark bar, 1× and 4×), for reviewing the mark.
    static func renderBrand(to dir: URL) throws {
        try IconRenderer.png(IconRenderer.image(pixels: 1024)).write(to: dir.appendingPathComponent("00-icon.png"))
        let size = NSSize(width: 220, height: 60)
        let image = NSImage(size: size, flipped: false) { _ in
            for (i, (bar, ink)) in [(NSColor(white: 0.17, alpha: 1), NSColor.white), (NSColor(white: 0.92, alpha: 1), NSColor.black)].enumerated() {
                let x = CGFloat(i) * 110
                bar.setFill()
                NSRect(x: x, y: 0, width: 110, height: 60).fill()
                // The glyph cuts its waves out, so draw it on its own layer like the real status item.
                let glyph = NSImage(size: NSSize(width: 48, height: 48), flipped: false) { r in
                    BrainMark.draw(in: r, color: ink, style: .glyph)
                    return true
                }
                glyph.draw(in: NSRect(x: x + 12, y: 21, width: 18, height: 18))
                glyph.draw(in: NSRect(x: x + 46, y: 6, width: 48, height: 48))
            }
            return true
        }
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2,
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(origin: .zero, size: size))
        NSGraphicsContext.restoreGraphicsState()
        try IconRenderer.png(rep).write(to: dir.appendingPathComponent("00-menubar.png"))
    }

    static func writePNG(_ image: CGImage, to url: URL) throws {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { throw CocoaError(.fileWriteUnknown) }
    }

    /// Half the 2× render, so the GIF stays a sensible size.
    static func writeGIF(_ frames: [Frame], to url: URL) throws {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.gif.identifier as CFString, frames.count, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        for f in frames {
            let props = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: f.duration,
                                                         kCGImagePropertyGIFUnclampedDelayTime: f.duration]] as CFDictionary
            CGImageDestinationAddImage(dest, DemoRenderer.resize(f.image, width: Int(canvas.width), height: Int(canvas.height)), props)
        }
        guard CGImageDestinationFinalize(dest) else { throw CocoaError(.fileWriteUnknown) }
    }

    static func lerp(_ a: CGFloat, _ b: CGFloat, _ t: Double) -> CGFloat { a + (b - a) * CGFloat(t) }
    static func easeOut(_ t: Double) -> Double { 1 - pow(1 - t, 3) }
}

private extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
