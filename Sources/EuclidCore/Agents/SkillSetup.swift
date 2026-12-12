import Foundation

/// `euclid-bar --skill setup|show`: a skill file that teaches Claude Code and Codex to drive Euclid from the shell,
/// for agents that aren't connected to `euclid-bar --mcp`. It says the same as `EuclidSkill.instructions`, with
/// the commands in place of the MCP tools. Written to `~/.claude/skills/euclid/SKILL.md` and
/// `~/.codex/skills/euclid/SKILL.md` for each agent that's installed; a file there that Euclid didn't write is left alone.
public enum SkillSetup {
    public static let marker = "<!-- Written by `euclid-bar --skill setup`; running it again replaces this file. -->"
    /// Agent name and its folder in the home directory.
    public static let agents: [(name: String, folder: String)] = [("Claude Code", ".claude"), ("Codex", ".codex")]

    public static func text(cli: String, configDirectory: String) -> String {
        let c = "`\(cli)"
        return """
            ---
            name: euclid
            description: Change the user's Euclid (their Mac search bar and launcher) - hotkey, theme, apps, folders, \
            snippets, web searches, actions and plugins - or search what Euclid indexed (clipboard, notes, browser \
            history). Use when the user mentions Euclid or wants something added to their search bar.
            ---
            \(marker)

            # Euclid

            Euclid is the user's search bar for their Mac (menu bar app, opens with a hotkey). Everything it does is \
            set in plain files in \(configDirectory): config.toml, plugins/<id>/ (plugin.toml and its scripts) and \
            bin/ (helper scripts on PATH). Euclid reloads on save.

            When the user asks to change Euclid or to add something to the bar (items from a script or an API, an \
            answer, a status badge), edit those files yourself:
            1. Run \(c) --tool euclid_config` for their config.toml, installed plugins and any problems.
            2. Before writing anything, read the guide: \(c) --tool euclid_guide topic=settings` (every setting) or \
            \(c) --tool euclid_guide topic=plugins` (the plugin format).
            3. After editing, run \(c) --check-config` and fix every problem it lists. For a plugin, also run \
            \(c) --try-plugin <id> [query]`.
            4. Tell the user what changed in one or two sentences.

            The user's rules for Euclid's files:
            \(SettingsGuide.rules)

            Also: \(c) --tool euclid_shortcuts` lists every key and prefix in their setup, for "how do I … in Euclid". \
            \(c) --tool` lists the tools that search what Euclid indexed, only the sources they share in [agents] share. \
            \(c) --theme <name>` switches theme; \(c) --plugin add <name|git url>` installs a plugin.

            """
    }

    /// Writes the skill for each installed agent under `home`; returns one line per agent, and 1 when nothing was written.
    public static func install(home: URL, cli: String, configDirectory: String) -> (output: String, status: Int32) {
        let fm = FileManager.default
        let body = text(cli: cli, configDirectory: configDirectory)
        var lines: [String] = [], wrote = 0
        for agent in agents {
            let root = home.appendingPathComponent(agent.folder)
            guard fm.fileExists(atPath: root.path) else { lines.append("\(agent.name): not installed (no ~/\(agent.folder))"); continue }
            let dir = root.appendingPathComponent("skills/euclid")
            let file = dir.appendingPathComponent("SKILL.md")
            let shown = "~/\(agent.folder)/skills/euclid/SKILL.md"
            let old = try? String(contentsOf: file, encoding: .utf8)
            if let old, !old.contains(marker) { lines.append("\(agent.name): left \(shown) alone (yours, not Euclid's)"); continue }
            if old == body { lines.append("\(agent.name): \(shown) (up to date)"); wrote += 1; continue }
            do {
                try fm.createDirectory(at: dir, withIntermediateDirectories: true)
                try body.write(to: file, atomically: true, encoding: .utf8)
                lines.append("\(agent.name): \(old == nil ? "wrote" : "updated") \(shown)"); wrote += 1
            } catch {
                lines.append("\(agent.name): couldn't write \(shown): \(error.localizedDescription)")
            }
        }
        if wrote > 0 { lines += ["", "Ask your agent to \"change my Euclid hotkey\" or \"add my open PRs to Euclid\" to try it."] }
        return (lines.joined(separator: "\n"), wrote > 0 ? 0 : 1)
    }

    public static func run(_ args: [String], home: URL, cli: String, configDirectory: String) -> (output: String, status: Int32) {
        switch args.first {
        case "setup": return install(home: home, cli: cli, configDirectory: configDirectory)
        case "show": return (text(cli: cli, configDirectory: configDirectory), 0)
        default:
            return ("usage: euclid-bar --skill setup   teach Claude Code and Codex to drive Euclid (writes a skill file for each)\n"
                    + "       euclid-bar --skill show    print that skill", args.isEmpty ? 0 : 64)
        }
    }
}
