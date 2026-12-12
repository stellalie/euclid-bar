import Foundation
import Testing
@testable import EuclidCore

@Suite struct BetaCommandTests {
    func settings(_ text: String) throws -> UpdateSettings { try ConfigLoader.parse(text).config.updates }

    @Test func joinsAndLeavesTheDevChannel() throws {
        let start = "# mine\n[updates]\nauto_install = false # keep\n"
        let status = BetaCommand.run([], configText: start, current: try settings(start))
        #expect(status.output.hasPrefix("beta: off"))
        #expect(status.newText == nil)

        let on = BetaCommand.run(["on"], configText: start, current: try settings(start))
        let joined = try #require(on.newText)
        #expect(on.status == 0 && on.output.hasPrefix("beta: on."))
        #expect(try settings(joined).channel == .dev)
        #expect(joined.contains("# mine") && joined.contains("auto_install = false # keep")) // the rest stays

        #expect(BetaCommand.run(["on"], configText: joined, current: try settings(joined)).output == "beta: on (already)")
        let off = BetaCommand.run(["off"], configText: joined, current: try settings(joined))
        #expect(try settings(#require(off.newText)).channel == .stable)
        #expect(off.output.contains("until the next stable release"))
    }

    /// A beta you never hear from isn't one: joining turns update checks back on.
    @Test func joiningTurnsChecksOn() throws {
        let start = "[updates]\ncheck = false\n"
        let on = BetaCommand.run(["join"], configText: start, current: try settings(start))
        let s = try settings(#require(on.newText))
        #expect(s.channel == .dev && s.check)
        #expect(BetaCommand.run(["maybe"], configText: start, current: try settings(start)).status == 64)
    }
}

@Suite struct SkillSetupTests {
    let cli = "/Applications/Euclid.app/Contents/MacOS/euclid-bar"

    @Test func writesASkillForEachInstalledAgent() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("skill-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: home) }
        try FileManager.default.createDirectory(at: home.appendingPathComponent(".claude"), withIntermediateDirectories: true)

        let first = SkillSetup.install(home: home, cli: cli, configDirectory: "~/.config/euclid")
        #expect(first.status == 0)
        #expect(first.output.contains("Claude Code: wrote ~/.claude/skills/euclid/SKILL.md"))
        #expect(first.output.contains("Codex: not installed"))
        let file = home.appendingPathComponent(".claude/skills/euclid/SKILL.md")
        let text = try String(contentsOf: file, encoding: .utf8)
        #expect(text.hasPrefix("---\nname: euclid\ndescription: "))  // frontmatter first, as agents read it
        let description = try #require(text.split(separator: "\n").first { $0.hasPrefix("description: ") })
        #expect(!description.dropFirst(13).contains(": "))  // plain YAML, no quoting needed
        #expect(text.contains("`\(cli) --tool euclid_guide topic=plugins`"))
        #expect(text.contains("`\(cli) --check-config`"))
        #expect(text.contains(SettingsGuide.rules))
        #expect(SkillSetup.install(home: home, cli: cli, configDirectory: "~/.config/euclid").output.contains("(up to date)"))

        // A skill the user wrote themselves is never replaced.
        try "my own euclid notes".write(to: file, atomically: true, encoding: .utf8)
        let mine = SkillSetup.install(home: home, cli: cli, configDirectory: "~/.config/euclid")
        #expect(mine.output.contains("left ~/.claude/skills/euclid/SKILL.md alone"))
        #expect(mine.status == 1)
        #expect(try String(contentsOf: file, encoding: .utf8) == "my own euclid notes")
    }

    /// Every command the skill tells an agent to run is one euclid-bar has, and every tool it names exists.
    @Test func theSkillOnlyNamesRealCommands() throws {
        let text = SkillSetup.text(cli: "euclid-bar", configDirectory: "~/.config/euclid")
        let flags = Set(Completions.flags.map(\.0))
        for m in text.matches(of: /`euclid-bar (--[a-z-]+)/) { #expect(flags.contains(String(m.1)), "no flag \(m.1)") }
        let tools = Set(EuclidSkill.tools(paths: EuclidPaths(environment: [:])).map(\.name))
        for m in text.matches(of: /--tool (euclid_[a-z_]+)/) { #expect(tools.contains(String(m.1)), "no tool \(m.1)") }
        #expect(SkillSetup.run(["show"], home: URL(fileURLWithPath: "/nonexistent"), cli: "euclid-bar", configDirectory: "~/.config/euclid").output == text)
        #expect(SkillSetup.run(["nope"], home: URL(fileURLWithPath: "/nonexistent"), cli: "euclid-bar", configDirectory: "~").status == 64)
    }
}

@Suite struct PluginProtocolDocTests {
    /// docs/plugin-protocol.md is PluginGuide.guide, published. EUCLID_WRITE_DOCS=1 rewrites it.
    @Test func publishedProtocolMatchesTheGuide() throws {
        let root = #filePath.components(separatedBy: "/Tests/")[0]
        let path = root + "/docs/plugin-protocol.md"
        if ProcessInfo.processInfo.environment["EUCLID_WRITE_DOCS"] == "1" {
            try PluginGuide.protocolDoc.write(toFile: path, atomically: true, encoding: .utf8)
        }
        let doc = try String(contentsOfFile: path, encoding: .utf8)
        #expect(doc == PluginGuide.protocolDoc, "docs/plugin-protocol.md is out of date: run the tests with EUCLID_WRITE_DOCS=1")
        #expect(!doc.contains("<!-- Written by Euclid"))
        let readme = try String(contentsOfFile: root + "/README.md", encoding: .utf8)
        #expect(readme.contains("](docs/plugin-protocol.md)"))
    }
}

@Suite struct SetupSuggestionsTests {
    @Test func offersWhatFitsThisMac() {
        let have: Set<String> = ["/opt/homebrew/bin/rex", "/Applications/OrbStack.app", "/Users/me/.claude"]
        let found = SetupSuggestions.find(home: "/Users/me", installedPlugins: ["docker"], exists: { have.contains($0) })
        #expect(found.map(\.id) == ["rex", "skill"])     // Docker's plugin is in already; no herdr here
        #expect(found[0].title == "Add the Rex Plugin")
        #expect(found[0].tip.text == "You use Rex · type" && found[0].tip.examples == ["rex"])
        #expect(found[1].title == "Teach Claude Code Your Euclid")
        // Set up: nothing left to offer.
        let done = have.union(["/Users/me/.claude/skills/euclid/SKILL.md"])
        #expect(SetupSuggestions.find(home: "/Users/me", installedPlugins: ["rex", "docker"], exists: { done.contains($0) }).isEmpty)
        // Only the app, in ~/.local/bin, or nothing at all.
        #expect(SetupSuggestions.find(home: "/Users/me", installedPlugins: [], exists: { $0 == "/Applications/Rex.app" }).map(\.id) == ["rex"])
        #expect(SetupSuggestions.find(home: "/Users/me", installedPlugins: [], exists: { $0 == "/Users/me/.local/bin/herdr" }).map(\.id) == ["herdr"])
        #expect(SetupSuggestions.find(home: "/Users/me", installedPlugins: [], exists: { _ in false }).isEmpty)
    }

    /// Every offer can be carried out: a plugin Euclid ships, or the skill.
    @Test func everyOfferIsInstallable() {
        for p in SetupSuggestions.plugins { #expect(PluginGuide.examples[p.id] != nil, "\(p.id) isn't an example plugin") }
    }
}
