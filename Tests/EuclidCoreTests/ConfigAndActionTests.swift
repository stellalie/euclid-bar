import Foundation
import Testing
@testable import EuclidCore

@Suite struct ConfigTests {
    @Test func defaultConfigIsValidAndClean() throws {
        let loaded = try ConfigLoader.parse(DefaultConfig.text)
        #expect(loaded.issues.isEmpty, "\(loaded.issues)")
        #expect(loaded.config.hotkey == HotkeySpec(modifiers: [.option], key: "space"))
        #expect(loaded.config.actions.map(\.name) == ["Search web", "Search GitHub"])
    }

    /// The starter file's commented-out examples work when you uncomment them: every commented line
    /// that is TOML (a key, a [table], or a line of a """ string) is uncommented at once; prose stays a comment.
    @Test func defaultConfigExamplesWorkUncommented() throws {
        var inString = false
        let lines = DefaultConfig.text.split(separator: "\n", omittingEmptySubsequences: false).map { line -> String in
            guard line.hasPrefix("# ") else { return String(line) }
            let body = String(line.dropFirst(2))
            let toml = inString
                || body.range(of: #"^(\[|[A-Za-z0-9_"-]+\s*=\s)"#, options: .regularExpression) != nil
                || body.range(of: #"^\s+#"#, options: .regularExpression) != nil   // a comment's continuation
            if toml, body.components(separatedBy: "\"\"\"").count == 2 { inString.toggle() }
            return toml ? body : String(line)
        }
        let text = lines.joined(separator: "\n")
        #expect(text != DefaultConfig.text)
        let loaded = try ConfigLoader.parse(text, fileExists: { _ in true }, readFile: { _ in "" })
        #expect(loaded.issues.isEmpty, "\(loaded.issues)")
        let c = loaded.config
        #expect(c.editor == "Sublime Text")
        #expect(c.environment["AWS_REGION"] == "us-east-1")
        #expect(c.appearance.accent == "#7c5cff")
        #expect(c.obsidianVault != nil)
        #expect(c.actions.map(\.name) == ["Search web", "Search GitHub", "pi in Ghostty"])
        #expect(c.snippets.first?.text == "Yesterday:\nToday:\nBlockers: none ({date})\n")
        #expect(c.pluginPaths == ["~/work/team/euclid-plugins"])
        #expect(c.pluginSettings["github"] == ["limit": "50"])
        #expect(c.aliases.match("code") != nil)
    }

    @Test func emptyFileGivesDefaults() throws {
        let loaded = try ConfigLoader.parse("")
        #expect(loaded.config == EuclidConfig())
        #expect(loaded.issues.isEmpty)
    }

    @Test func syntaxErrorThrowsWithLineNumber() {
        #expect {
            try ConfigLoader.parse("hotkey = \"opt+space\"\n[[action]\nname = 1")
        } throws: { error in
            "\(error)".contains("Line 2") || "\(error)".contains("line 2")
        }
    }

    @Test func actionsKeepFileOrderAndSingleQuotesNeedNoEscaping() throws {
        let toml = """
        [[action]]
        name = "Ask pi"
        run  = 'pi --print "$1"'

        [[action]]
        name = "Web"
        run  = 'open "https://x.com/?q=$EUCLID_QUERY_URL"'
        output = "background"
        """
        let actions = try ConfigLoader.parse(toml).config.actions
        #expect(actions.map(\.name) == ["Ask pi", "Web"])
        #expect(actions[0].run == #"pi --print "$1""#)
    }

    @Test func badPartsAreSkippedWithWarningsNotFatal() throws {
        let toml = """
        hotkey = "space"
        colour = "blue"

        [clipboard]
        limit = 0

        [[action]]
        name = "No command"

        [[action]]
        name = "Typo output"
        run = "true"
        output = "pannel"

        [[action]]
        name = "Later"
        run = "true"
        output = "panel"

        [[action]]
        name = "Old ghostty"
        run = "pi"
        output = "ghostty-tab"

        [[action]]
        name = "Good"
        run = "true"
        """
        let loaded = try ConfigLoader.parse(toml)
        #expect(loaded.config.actions.map(\.name) == ["Good"])
        #expect(loaded.config.hotkey == nil)
        #expect(loaded.config.clipboardLimit == 5_000)
        let messages = loaded.issues.map(\.message).joined(separator: "\n")
        #expect(messages.contains("needs a modifier"))
        #expect(messages.contains("unknown key 'colour'"))
        #expect(messages.contains("clipboard.limit"))
        #expect(messages.contains("'No command': missing run"))
        #expect(messages.contains("unknown output 'pannel'"))
        #expect(messages.contains("isn't supported yet"))
        #expect(messages.contains("use run = 'ghostty-run tab <command>'"))
    }

    @Test func envTable() throws {
        let toml = """
        [env]
        AWS_PROFILE = "dev"
        AWS_REGION = "us-east-1"
        "BAD-NAME" = "x"
        NUM = 3
        """
        let loaded = try ConfigLoader.parse(toml)
        #expect(loaded.config.environment == ["AWS_PROFILE": "dev", "AWS_REGION": "us-east-1"])
        #expect(loaded.issues.count == 2)
    }

    @Test func clipboardAndShellSettings() throws {
        let toml = """
        [clipboard]
        limit = 200
        ignore_apps = ["com.1password.1password"]
        [shell]
        path = "/bin/bash"
        """
        let c = try ConfigLoader.parse(toml, fileExists: { $0 == "/bin/bash" }).config
        #expect(c.clipboardLimit == 200)
        #expect(c.ignoredApps == ["com.1password.1password"])
        #expect(c.shellPath == "/bin/bash")
    }

    @Test func loadOrCreateWritesDefaultOnce() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("config.toml")
        _ = try ConfigLoader.loadOrCreate(at: file)
        #expect(try String(contentsOf: file, encoding: .utf8) == DefaultConfig.text)
        try "hotkey = \"cmd+k\"".write(to: file, atomically: true, encoding: .utf8)
        #expect(try ConfigLoader.loadOrCreate(at: file).config.hotkey?.key == "k") // not overwritten
    }

    @Test func pathsRespectOverridesAndXDG() {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        #expect(EuclidPaths(environment: [:]).configFile.path == "\(home)/.config/euclid/config.toml")
        #expect(EuclidPaths(environment: ["XDG_CONFIG_HOME": "/x"]).configFile.path == "/x/euclid/config.toml")
        #expect(EuclidPaths(environment: ["EUCLID_CONFIG_DIR": "/c", "XDG_CONFIG_HOME": "/x"]).configFile.path == "/c/config.toml")
        #expect(EuclidPaths(environment: [:]).historyDatabase.path == "\(home)/Library/Application Support/Euclid/history.sqlite")
        #expect(EuclidPaths(environment: ["EUCLID_DATA_DIR": "/d"]).historyDatabase.path == "/d/history.sqlite")
    }
}

@Suite struct HotkeySpecTests {
    @Test func parsesAliasesAndSymbols() throws {
        #expect(try HotkeySpec.parse("Opt+Space").get() == HotkeySpec(modifiers: [.option], key: "space"))
        #expect(try HotkeySpec.parse("cmd + shift + K").get() == HotkeySpec(modifiers: [.command, .shift], key: "k"))
        #expect(try HotkeySpec.parse("ctrl+alt+enter").get().key == "return")
        #expect(try HotkeySpec.parse("f5").get() == HotkeySpec(modifiers: [], key: "f5"))
    }

    @Test func rejectsBadInput() {
        #expect((try? HotkeySpec.parse("f").get()) == nil)      // bare letter
        #expect((try? HotkeySpec.parse("hyper+a").get()) == nil)
        #expect((try? HotkeySpec.parse("cmd+pageup").get()) == nil)
        #expect((try? HotkeySpec.parse("").get()) == nil)
    }
}

@Suite struct CommandRunnerTests {
    func run(_ command: String, query: String, env: [String: String] = [:]) async -> Result<Void, CommandRunner.Failure> {
        var base = ProcessInfo.processInfo.environment
        base.merge(env) { $1 }
        return await withCheckedContinuation { c in
            CommandRunner.runInBackground(shell: "/bin/zsh", command: command, query: query, baseEnvironment: base) { c.resume(returning: $0) }
        }
    }

    @Test func queryCannotInjectCommands() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let out = dir.appendingPathComponent("out").path
        let pwned = dir.appendingPathComponent("pwned").path
        let evil = #"x"; touch \#(pwned); echo "$(touch \#(pwned))`touch \#(pwned)`"#

        let r = await run(#"printf '%s|%s' "$1" "$EUCLID_QUERY" > "$OUT""#, query: evil, env: ["OUT": out])
        #expect(throws: Never.self) { try r.get() }
        #expect(try String(contentsOfFile: out, encoding: .utf8) == "\(evil)|\(evil)")
        #expect(!FileManager.default.fileExists(atPath: pwned))
    }

    @Test func failureReportsExitAndStderr() async {
        let r = await run("echo boom >&2; exit 3", query: "")
        #expect(throws: CommandRunner.Failure(status: 3, stderr: "boom")) { try r.get() }
    }

    /// The message is never lost, even when the exit arrives while the last chunk is being read.
    @Test func failureMessageSurvivesManyRuns() async {
        let results = await withTaskGroup(of: Result<Void, CommandRunner.Failure>.self) { group in
            for _ in 0..<200 { group.addTask { await self.run("echo boom >&2; exit 3", query: "") } }
            return await group.reduce(into: []) { $0.append($1) }
        }
        let lost = results.filter { if case .failure(let f) = $0 { return f.stderr != "boom" } else { return true } }
        #expect(lost.isEmpty, "\(lost.count) of 200 runs lost their message")
    }

    /// A background child that keeps stderr open doesn't hold the result back. macOS only: on Linux,
    /// Foundation reports a Process as ended only once its background children have ended too.
    #if os(macOS)
    @Test func backgroundChildDoesNotHoldTheResult() async {
        let started = Date()
        // The child outlives the shell by 30 s; the result comes ~1 s after the exit. 10 s leaves room
        // for a slow login shell on a busy runner and still fails if the runner waits for the child.
        let r = await run("echo late >&2; sleep 30 >&2 & exit 4", query: "")
        #expect(throws: CommandRunner.Failure(status: 4, stderr: "late")) { try r.get() }
        #expect(Date().timeIntervalSince(started) < 10)
    }
    #endif

    @Test func loginShellFindsUserPath() async {
        // Mimics a GUI launch: minimal environment, PATH must come from the login shell.
        let r = await withCheckedContinuation { c in
            CommandRunner.runInBackground(shell: "/bin/zsh", command: "command -v brew >/dev/null || command -v ls >/dev/null",
                                          query: "", baseEnvironment: ["HOME": NSHomeDirectory()]) { c.resume(returning: $0) }
        }
        #expect(throws: Never.self) { try r.get() }
    }

    /// The login profile reorders PATH; scripts in the bin dir must still win.
    @Test func binDirectoryWinsOverLoginProfilePath() async throws {
        let bin = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: bin) }
        let shadow = bin.appendingPathComponent("ls") // collides with /bin/ls
        try "#!/bin/sh\necho fake\n".writeScript(to: shadow)
        let p = CommandRunner.makeProcess(shell: "/bin/zsh", command: "command -v ls", query: "",
                                          pathPrefix: bin.path, baseEnvironment: ["HOME": NSHomeDirectory()])
        let pipe = Pipe()
        p.standardOutput = pipe
        try p.run()
        p.waitUntilExit()
        let found = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        #expect(found.trimmingCharacters(in: .whitespacesAndNewlines) == shadow.path)
    }

    @Test func urlEncodingIsStrict() {
        #expect(CommandRunner.urlEncode("a b&c=d/é+#") == "a%20b%26c%3Dd%2F%C3%A9%2B%23")
    }

    /// Full chain for `run = 'ghostty-run tab printf "%s" "$1"'`:
    /// Euclid → login shell → ghostty-run (dry run: prints what Ghostty would get)
    /// → `/bin/sh -c <command>` with EUCLID_CMD in env, exactly like Ghostty.
    @Test func ghosttyRunScriptKeepsQueryInert() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let bin = dir.appendingPathComponent("bin")
        try ConfigLoader.installDefaultScripts(in: bin)
        let pwned = dir.appendingPathComponent("pwned").path
        let out = dir.appendingPathComponent("out").path
        let evil = "it's \"q\" $(touch \(pwned)) `touch \(pwned)` a\\b\nline2"

        // 1. What ghostty-run would hand to Ghostty.
        let p = CommandRunner.makeProcess(shell: "/bin/zsh", command: #"ghostty-run tab printf "%s" "$1""#, query: evil,
                                          pathPrefix: bin.path,
                                          baseEnvironment: ["HOME": NSHomeDirectory(), "GHOSTTY_RUN_DRY": "1"])
        let pipe = Pipe()
        p.standardOutput = pipe
        try p.run()
        let printed = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        p.waitUntilExit()
        #expect(p.terminationStatus == 0)
        let lines = printed.split(separator: "\n", maxSplits: 1).map(String.init)
        let termCommand = try #require(lines.first)
        let envValue = try #require(lines.last?.trimmingCharacters(in: .newlines))
        #expect(envValue.hasPrefix("EUCLID_CMD="))

        // 2. Do what Ghostty does. Swap the trailing interactive shell for a no-op.
        let g = Process()
        g.executableURL = URL(fileURLWithPath: "/bin/sh")
        g.arguments = ["-c", termCommand]
        g.environment = ["HOME": NSHomeDirectory(), "SHELL": "/usr/bin/true",
                         "EUCLID_CMD": String(envValue.dropFirst("EUCLID_CMD=".count)) + " > \(out)"]
        try g.run()
        g.waitUntilExit()
        #expect(try String(contentsOfFile: out, encoding: .utf8) == evil)
        #expect(!FileManager.default.fileExists(atPath: pwned))
    }

    @Test func installDefaultScriptsNeverOverwrites() throws {
        let bin = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: bin) }
        try ConfigLoader.installDefaultScripts(in: bin)
        let script = bin.appendingPathComponent("ghostty-run")
        #expect(FileManager.default.isExecutableFile(atPath: script.path))
        try "# mine".write(to: script, atomically: true, encoding: .utf8)
        try ConfigLoader.installDefaultScripts(in: bin)
        #expect(try String(contentsOf: script, encoding: .utf8) == "# mine")
    }

    /// Euclid installs herdr-run too, the same script as the docs/recipes copy.
    @Test func herdrRunIsInstalledAndMatchesTheRecipe() throws {
        let recipe = URL(fileURLWithPath: #filePath.components(separatedBy: "/Tests/")[0] + "/docs/recipes/herdr-run")
        #expect(DefaultScripts.herdrRun + "\n" == (try String(contentsOf: recipe, encoding: .utf8)))
        let bin = FileManager.default.temporaryDirectory.appendingPathComponent("euclid-bin-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: bin) }
        try ConfigLoader.installDefaultScripts(in: bin)
        let installed = bin.appendingPathComponent("herdr-run")
        #expect(FileManager.default.isExecutableFile(atPath: installed.path))
        #expect(try String(contentsOf: installed, encoding: .utf8) == DefaultScripts.herdrRun)
    }

    /// A herdr-run copied by hand from the old recipe, unedited, gets tab names; an edited one is left alone.
    @Test func handCopiedHerdrRunIsUpgradedUnlessEdited() throws {
        let v1 = URL(fileURLWithPath: #filePath.components(separatedBy: "/Tests/")[0] + "/Tests/fixtures/herdr-run-v1")
        let old = try String(contentsOf: v1, encoding: .utf8)
        #expect(!old.contains("HERDR_RUN_LABEL"))
        for (text, upgraded) in [(old, true), (old + "# mine\n", false)] {
            let bin = FileManager.default.temporaryDirectory.appendingPathComponent("euclid-bin-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: bin) }
            try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
            try text.write(to: bin.appendingPathComponent("herdr-run"), atomically: true, encoding: .utf8)
            try ConfigLoader.installDefaultScripts(in: bin)
            let now = try String(contentsOf: bin.appendingPathComponent("herdr-run"), encoding: .utf8)
            #expect((now == DefaultScripts.herdrRun) == upgraded)
        }
    }

    /// An unmodified older version is upgraded; that's how ghostty-run v1 users get the fix.
    @Test func installDefaultScriptsUpgradesUnmodifiedOldVersions() throws {
        let bin = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: bin) }
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        let script = bin.appendingPathComponent("ghostty-run")
        try Self.ghosttyRunV1.write(to: script, atomically: true, encoding: .utf8)
        try ConfigLoader.installDefaultScripts(in: bin)
        #expect(try String(contentsOf: script, encoding: .utf8) == DefaultScripts.ghosttyRun)
    }

    /// The exact v1 text (commit c92f825), kept as a file so shallow clones can run this test too.
    static var ghosttyRunV1: String {
        get throws {
            let url = URL(fileURLWithPath: #filePath.components(separatedBy: "/Tests/")[0] + "/Tests/fixtures/ghostty-run-v1")
            return String(try String(contentsOf: url, encoding: .utf8).dropLast()) // the file ends in a newline; the literal didn't
        }
    }

    /// herdr-run (installed into bin, the same as docs/recipes/herdr-run) against a fake `herdr`
    /// that answers like the real CLI (JSON IDs) and, for `pane run`, types the text into a shell
    /// with the pane's --env set.
    @Test(arguments: ["tab", "split", "split-down"])
    func herdrRunScriptKeepsQueryInert(place: String) async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let bin = dir.appendingPathComponent("bin")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        let recipe = URL(fileURLWithPath: #filePath.components(separatedBy: "/Tests/")[0] + "/docs/recipes/herdr-run")
        try FileManager.default.copyItem(at: recipe, to: bin.appendingPathComponent("herdr-run"))
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bin.appendingPathComponent("herdr-run").path)
        let fake = bin.appendingPathComponent("herdr")
        try #"""
        #!/bin/zsh
        state=${0:h}/../state; mkdir -p $state
        print -r -- "$*" >> $state/calls
        for a in "$@"; do [[ $a == EUCLID_CMD=* ]] && print -rn -- "${a#EUCLID_CMD=}" > $state/env; done
        case "$1 $2" in
          "tab create") print '{"result":{"root_pane":{"pane_id":"w:p1"},"tab":{"tab_id":"w:t1"}}}' ;;
          "pane split") print '{"result":{"pane":{"pane_id":"w:p2"}}}' ;;
          "pane run")   EUCLID_CMD="$(<$state/env)" /bin/zsh -c "$4" ;;
        esac
        """#.writeScript(to: fake)

        let env = ["HOME": NSHomeDirectory(), "HERDR_RUN_APP": ""]
        // Safety first: never let this test reach the user's real herdr session.
        let resolved = Pipe()
        let check = CommandRunner.makeProcess(shell: "/bin/zsh", command: "command -v herdr", query: "",
                                              pathPrefix: bin.path, baseEnvironment: env)
        check.standardOutput = resolved
        try check.run()
        check.waitUntilExit()
        let herdrPath = String(decoding: resolved.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        try #require(herdrPath.trimmingCharacters(in: .whitespacesAndNewlines) == fake.path,
                     "fake herdr is shadowed by \(herdrPath); refusing to run")

        let out = dir.appendingPathComponent("out").path
        let pwned = dir.appendingPathComponent("pwned").path
        let evil = "it's \"q\" $(touch \(pwned)) `touch \(pwned)` a\\b\nline2"
        let command = #"herdr-run "#  + place + #" zsh -c 'printf "%s" "$1" > "$2"' x "$1" "# + out
        let r = await withCheckedContinuation { c in
            CommandRunner.runInBackground(shell: "/bin/zsh", command: command, query: evil, pathPrefix: bin.path,
                                          baseEnvironment: env) {
                c.resume(returning: $0)
            }
        }
        #expect(throws: Never.self) { try r.get() }
        #expect(try String(contentsOfFile: out, encoding: .utf8) == evil)
        #expect(!FileManager.default.fileExists(atPath: pwned))

        let calls = try String(contentsOf: dir.appendingPathComponent("state/calls"), encoding: .utf8)
        let first = calls.split(separator: "\n").first.map(String.init) ?? ""
        switch place {
        case "tab":
            #expect(first.hasPrefix("tab create --focus --label zsh"))
            // HERDR_RUN_LABEL names the tab instead.
            var named = env
            named["HERDR_RUN_LABEL"] = "Fix login on Safari"
            _ = await withCheckedContinuation { c in
                CommandRunner.runInBackground(shell: "/bin/zsh", command: "herdr-run tab true", query: "", pathPrefix: bin.path,
                                              baseEnvironment: named) { c.resume(returning: $0) }
            }
            let again = try String(contentsOf: dir.appendingPathComponent("state/calls"), encoding: .utf8)
            #expect(again.contains("tab create --focus --label Fix login on Safari --env"))
        case "split": #expect(first.hasPrefix("pane split --direction right --focus"))
        default: #expect(first.hasPrefix("pane split --direction down --focus"))
        }
        #expect(calls.contains("pane run w:p"))
    }
}
