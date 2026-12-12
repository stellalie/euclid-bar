import Foundation
import Testing
@testable import EuclidCore

/// Views, typed arguments, `--pick` input, and the raycast / emoji / volume example plugins,
/// run for real in a shell.
@Suite struct PluginViewTests {
    // MARK: - What `run` prints

    @Test func effectsOnly() {
        let r = PluginResult.parse(Data("log line\n{\"notice\":\"Volume 40%\"}\n".utf8))
        #expect(r.view == nil)
        #expect(r.effects == [PluginEffect(notice: "Volume 40%")])
    }

    @Test func gridViewWithItems() throws {
        let out = """
            {"notice":"loaded"}
            {"view":"grid","title":"Emoji","placeholder":"Search emoji…","columns":8}
            {"title":"grinning face","icon":"😀","paste":"😀","copy":"😀"}
            not json
            {"title":"red heart","icon":"❤️","paste":"❤️"}
            """
        let r = PluginResult.parse(Data(out.utf8))
        let view = try #require(r.view)
        #expect(view.layout == .grid)
        #expect(view.title == "Emoji")
        #expect(view.placeholder == "Search emoji…")
        #expect(view.columns == 8)
        #expect(view.items.map(\.title) == ["grinning face", "red heart"])
        #expect(r.effects == [PluginEffect(notice: "loaded")]) // only lines before the header
        #expect(r.problems == ["line 2: not a JSON object"])
        // An item's `copy` after the header is the item's, not a copy effect.
        #expect(!r.effects.contains { $0.copy != nil })
    }

    @Test func detailViewKeepsTheTextAsIs() throws {
        let out = "{\"view\":\"detail\",\"title\":\"Weather\",\"code\":true}\n  Sydney\n{\"title\":\"not an item\"}\n\n"
        let view = try #require(PluginResult.parse(Data(out.utf8)).view)
        #expect(view.layout == .detail)
        #expect(view.code)
        #expect(view.text == "  Sydney\n{\"title\":\"not an item\"}")
        let short = try #require(PluginResult.parse(Data(#"{"view":"detail","text":"one line"}"#.utf8)).view)
        #expect(short.text == "one line")
        #expect(!short.code)
    }

    @Test func columnsAreClampedAndUnknownViewsSaySo() throws {
        #expect(PluginResult.parse(Data(#"{"view":"grid","columns":40}"#.utf8)).view?.columns == 10)
        #expect(PluginResult.parse(Data(#"{"view":"LIST"}"#.utf8)).view?.layout == .list)
        let bad = PluginResult.parse(Data(#"{"view":"form"}"#.utf8))
        #expect(bad.view == nil)
        #expect(bad.effects.first?.notice?.contains("unknown view") == true)
    }

    @Test func liveViewsReloadAndRefresh() throws {
        let live = try #require(PluginResult.parse(Data(#"{"view":"list","reload":" ./list.sh ","refresh_seconds":3}"#.utf8)).view)
        #expect(live.reload == "./list.sh")
        #expect(live.refreshSeconds == 3)
        #expect(PluginResult.parse(Data(#"{"view":"list","reload":"./l.sh","refresh_seconds":0}"#.utf8)).view?.refreshSeconds == 1)
        #expect(PluginResult.parse(Data(#"{"view":"list","reload":"./l.sh","refresh_seconds":9999}"#.utf8)).view?.refreshSeconds == 3600)
        // Refreshing needs something to run; a blank reload is none.
        let plain = try #require(PluginResult.parse(Data(#"{"view":"list","reload":" ","refresh_seconds":3}"#.utf8)).view)
        #expect(plain.reload == nil)
        #expect(plain.refreshSeconds == nil)
    }

    @Test func itemActionsDecode() throws {
        let nested = (1...25).map { #"{"title":"A\#($0)","run":"./a.sh \#($0)","actions":[{"title":"deeper"}]}"# }.joined(separator: ",")
        let line = #"{"title":"PR #42","open":"https://x","actions":[\#(nested)]}"#
        let item = try #require(PluginOutput.parse(Data(line.utf8)).items.first)
        let actions = try #require(item.actions)
        #expect(actions.count == PluginItem.maxActions)
        #expect(actions.first?.run == "./a.sh 1")
        #expect(actions.allSatisfy { $0.actions == nil }) // one level only
        #expect(PluginItem(title: "x", actions: []).actions == nil)
    }

    @Test func searchViewsAndBareRows() throws {
        let view = try #require(PluginResult.parse(Data(#"{"view":"list","search":"./find.sh","refresh_seconds":30}"#.utf8)).view)
        #expect(view.search == "./find.sh")
        #expect(view.reload == nil)
        #expect(view.refreshSeconds == 30) // a search can refresh too, with what's typed
        #expect(PluginResult.parse(Data(#"{"view":"detail","search":"./find.sh"}"#.utf8)).view?.search == nil)
        // What a search prints: rows with no header.
        let rows = "{\"title\":\"one\"}\nnope\n{\"title\":\"two\"}\n"
        let r = PluginResult.parse(Data(rows.utf8), rows: true)
        #expect(r.view?.items.map(\.title) == ["one", "two"])
        #expect(r.problems == ["line 2: not a JSON object"])
        #expect(PluginResult.parse(Data(rows.utf8)).view == nil) // only when asked
    }

    // MARK: - Arguments

    @Test func raycastStyleArgumentsDecode() throws {
        let line = #"""
            {"title":"Weather","run":"./w.sh","arguments":[{ "type": "text", "placeholder": "City", "percentEncoded": true },{"type":"dropdown","placeholder":"Units","optional":true,"data":[{"title":"Metric","value":"m"},{"value":"u"}]},{"type":"password"},{"type":"text"}]}
            """#
        let (items, problems) = PluginOutput.parse(Data(line.utf8))
        #expect(problems.isEmpty)
        let fields = try #require(items.first).fields
        #expect(fields.count == 3) // at most 3
        #expect(fields[0] == PluginArgument(placeholder: "City"))
        #expect(fields[1].type == .dropdown)
        #expect(fields[1].data == [.init(title: "Metric", value: "m"), .init(title: "u", value: "u")])
        #expect(fields[2].type == .password)

        #expect(fields[0].value(for: "Sydney") == "Sydney")
        #expect(fields[0].value(for: "  ") == nil) // required
        #expect(fields[1].value(for: "") == "") // optional
        #expect(fields[1].value(for: "metric") == "m")
        #expect(fields[1].value(for: "u") == "u")
        #expect(fields[1].value(for: "Kelvin") == nil)
        // Without `run` there's nothing to pass them to.
        #expect(PluginItem(title: "x", arguments: [PluginArgument()]).fields.isEmpty)
    }

    @Test func argumentsReachTheCommand() async throws {
        let plugin = Plugin(id: "t", name: "T", description: "", directory: FileManager.default.temporaryDirectory.path)
        let out = try await PluginRunner.output(of: #"printf '%s|%s|%s' "$1" "$2" "$EUCLID_ARG_2"; :"#, plugin: plugin,
                                                arguments: ["São Paulo", "it's"], shell: "/bin/zsh", pathPrefix: nil,
                                                timeout: .seconds(10))
        #expect(String(decoding: out, as: UTF8.self) == "São Paulo|it's|it's")
    }

    @Test func aLongRunKeepsGoingWithoutTheWait() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("euclid-keep-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let plugin = Plugin(id: "t", name: "T", description: "", directory: dir.path)
        let done = dir.appendingPathComponent("done").path
        do {
            // 8 s, far past the 0.2 s wait: on a busy 3-core CI runner running every suite at once,
            // getting back to this test can take a few seconds on its own (a 3 s sleep was too close).
            _ = try await PluginRunner.output(of: "sleep 8; touch done", plugin: plugin, shell: "/bin/zsh", pathPrefix: nil,
                                              timeout: .milliseconds(200), keepRunning: true)
            Issue.record("should have stopped waiting")
        } catch let f as PluginRunner.Failure {
            #expect(f.stillRunning)
        }
        // Didn't wait the 8 s out: the script hasn't finished. (A wall-clock bound flaked at 6.02 s on a busy runner.)
        #expect(!FileManager.default.fileExists(atPath: done))
        for _ in 0..<75 where !FileManager.default.fileExists(atPath: done) { try await Task.sleep(for: .milliseconds(200)) }
        #expect(FileManager.default.fileExists(atPath: done)) // not killed
    }

    // MARK: - --pick

    @Test func pickInput() {
        let lines = PickInput.parse("main\n\n  feature/x  \n{\"title\":\"Sydney\",\"icon\":\"🌤\"}\n{not json\n")
        #expect(lines.map(\.line) == ["main", "  feature/x  ", "{\"title\":\"Sydney\",\"icon\":\"🌤\"}", "{not json"])
        #expect(lines.map(\.item.title) == ["main", "feature/x", "Sydney", "{not json"])
        #expect(lines[2].item.icon == "🌤")
    }

    // MARK: - Example plugins

    struct Installed {
        let dir: URL
        let plugin: Plugin
        func run(_ command: String, query: String = "", arguments: [String]? = nil, env: [String: String] = [:],
                 bin: URL? = nil) async throws -> String {
            let data = try await PluginRunner.output(of: command, plugin: plugin, query: query, arguments: arguments, shell: "/bin/zsh",
                                                     pathPrefix: bin?.path,
                                                     environment: ProcessInfo.processInfo.environment.merging(env) { $1 },
                                                     timeout: .seconds(20))
            return String(decoding: data, as: UTF8.self)
        }

        /// ↵ on `item`: its `run`, read as the panel reads it.
        func activate(_ item: PluginItem, arguments: [String]? = nil, bin: URL? = nil) async throws -> PluginResult {
            guard let run = item.run else { throw PluginRunner.Failure("\(item.title) has no run") }
            return PluginResult.parse(Data(try await self.run(run, arguments: arguments, bin: bin).utf8))
        }
    }

    func install(_ name: String, settings: [String: String] = [:]) throws -> Installed {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("euclid-ex-\(UUID().uuidString)")
        let folder = try PluginGuide.installExample(name, in: dir.appendingPathComponent("plugins"))
        var issues: [ConfigIssue] = []
        let text = try String(contentsOf: folder.appendingPathComponent("plugin.toml"), encoding: .utf8)
        var plugin = try #require(PluginLoader.parse(text, id: name, directory: folder.path, &issues))
        #expect(issues.isEmpty)
        plugin.settings.merge(settings) { $1 }
        return Installed(dir: dir, plugin: plugin)
    }

    func script(_ dir: URL, _ name: String, _ text: String) throws {
        let url = dir.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try PluginGuide.writeScript(text, to: url, executable: true) // never "text file busy" on Linux
    }

    @Test func raycastScriptCommands() async throws {
        let scripts = FileManager.default.temporaryDirectory.appendingPathComponent("euclid-rc-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: scripts) }
        try script(scripts, "weather.sh", #"""
            #!/bin/bash
            # @raycast.schemaVersion 1
            # @raycast.title Weather
            # @raycast.mode fullOutput
            # @raycast.icon 🌤
            # @raycast.packageName Web
            # @raycast.argument1 { "type": "text", "placeholder": "City", "percentEncoded": true }
            # @raycast.argument2 { "type": "dropdown", "placeholder": "Units", "optional": true, "data": [{"title": "Metric", "value": "m"}] }
            printf '\033[32mWeather for %s\033[0m (%s)\nsunny\n' "$1" "$2"
            """#)
        try script(scripts, "tools/hi.py", """
            #!/bin/sh
            # @raycast.schemaVersion 1
            # @raycast.title Say "Hi"
            # @raycast.mode compact
            # @raycast.needsConfirmation true
            # @raycast.icon images/hi.png
            echo working; echo 'Hi there'
            """)
        try script(scripts, "clock.sh", "#!/bin/sh\n# @raycast.title Clock\n# @raycast.mode inline\necho '12:34'\n")
        try script(scripts, "fail.sh", "#!/bin/sh\n# @raycast.title Fails\n# @raycast.mode silent\necho boom >&2; exit 3\n")
        try script(scripts, "quiet.sh", "#!/bin/sh\n# @raycast.title Quiet\n# @raycast.mode silent\necho done\n")
        try "# @raycast.title Not a script\n".write(to: scripts.appendingPathComponent("README.md"), atomically: true, encoding: .utf8)

        let rc = try install("raycast", settings: ["folders": scripts.path])
        defer { try? FileManager.default.removeItem(at: rc.dir) }

        // The source: one row per script, sorted by path; inline output is the subtitle.
        let (rows, problems) = PluginOutput.parse(Data(try await rc.run("./list.sh").utf8))
        #expect(problems.isEmpty)
        #expect(rows.map(\.title) == ["Clock", "Fails", "Quiet", "Say \"Hi\"", "Weather"])
        let clock = rows[0], hi = rows[3], weather = rows[4]
        #expect(clock.subtitle == "12:34")
        #expect(hi.icon == scripts.appendingPathComponent("tools/images/hi.png").path)
        #expect(weather.icon == "🌤")
        #expect(weather.subtitle == "Web")
        #expect(weather.fields.map(\.placeholder) == ["City", "Units"])

        // ↵ with the fields filled in: fullOutput → a detail view, colours stripped, arguments percent-encoded.
        let full = try await rc.activate(weather, arguments: ["São Paulo", "m"])
        let detail = try #require(full.view)
        #expect(detail.layout == .detail)
        #expect(detail.title == "Weather")
        #expect(detail.code)
        // macOS passes arguments decomposed (a + U+0303), Linux as typed: either encoding is right.
        #expect(["Weather for S%C3%A3o%20Paulo (m)\nsunny", "Weather for Sa%CC%83o%20Paulo (m)\nsunny"].contains(detail.text))

        // needsConfirmation: a list view asking first; its Run item runs it for real.
        let asked = try await rc.activate(hi)
        let ask = try #require(asked.view)
        #expect(ask.layout == .list)
        #expect(ask.items.map(\.title) == ["Run Say \"Hi\"", "Cancel"])
        let ran = try await rc.activate(ask.items[0])
        #expect(ran.effects == [PluginEffect(notice: "Hi there")]) // compact: the last line

        // silent: nothing on success, the error otherwise.
        let quiet = try await rc.activate(rows[2]), fails = try await rc.activate(rows[1])
        #expect(quiet.effects.isEmpty)
        #expect(fails.effects == [PluginEffect(notice: "⚠︎ Fails: boom")])

        // `rc wea Sydney metric`: the first words fill the first arguments, the last takes the rest.
        let answer = PluginOutput.parse(Data(try await rc.run("./list.sh", query: "wea Sydney New South Wales").utf8)).items
        #expect(answer.map(\.title) == ["Weather · Sydney New South Wales"])
        #expect(answer[0].fields.isEmpty) // already filled in
        let typedResult = try await rc.activate(answer[0])
        let typed = try #require(typedResult.view)
        #expect(typed.text == "Weather for Sydney (New South Wales)\nsunny")
        #expect(PluginOutput.parse(Data(try await rc.run("./list.sh", query: "say").utf8)).items.map(\.title) == ["Say \"Hi\""])
        #expect(try await rc.run("./list.sh", query: "nothing").isEmpty)
    }

    @Test func raycastWithNoScriptsSaysWhere() async throws {
        let rc = try install("raycast", settings: ["folders": "/nonexistent/euclid-rc"])
        defer { try? FileManager.default.removeItem(at: rc.dir) }
        let rows = PluginOutput.parse(Data(try await rc.run("./list.sh").utf8)).items
        #expect(rows.map(\.title) == ["No Raycast scripts yet"])
        #expect(try await rc.run("./list.sh", query: "x").isEmpty)
    }

    @Test func emojiGridAndAnswer() async throws {
        let emoji = try install("emoji")
        defer { try? FileManager.default.removeItem(at: emoji.dir) }
        let rows = PluginOutput.parse(Data(try await emoji.run("./items.sh").utf8)).items
        let row = try #require(rows.first)
        let grid = try await emoji.activate(row)
        let view = try #require(grid.view)
        #expect(grid.problems.isEmpty)
        #expect(view.layout == .grid)
        #expect(view.items.count > 1_800 && view.items.count <= PluginOutput.maxItems)
        #expect(view.items.first == PluginItem(title: "grinning face", subtitle: "face-smiling", copy: "😀", paste: "😀",
                                               icon: "😀", id: "😀"))
        let hearts = PluginOutput.parse(Data(try await emoji.run("./find.sh", query: "red heart").utf8)).items
        #expect(hearts.first?.paste == "❤️")
        #expect(PluginOutput.parse(Data(try await emoji.run("./find.sh", query: "face").utf8)).items.count == 9)
    }

    @Test func volumeRowsAndAnswer() async throws {
        let vol = try install("volume")
        defer { try? FileManager.default.removeItem(at: vol.dir) }
        let (rows, problems) = PluginOutput.parse(Data(try await vol.run("./items.sh").utf8))
        #expect(problems.isEmpty)
        #expect(rows.map(\.title) == ["Volume Up", "Volume Down", "Mute", "Unmute", "Set Volume"])
        let levels = try #require(rows.last?.fields.first)
        #expect(levels.type == .dropdown)
        #expect(levels.value(for: "50%") == "50")
        #expect(PluginOutput.parse(Data(try await vol.run("./find.sh", query: "40").utf8)).items.map(\.run) == ["./set.sh 40"])
        #expect(PluginOutput.parse(Data(try await vol.run("./find.sh", query: "mute").utf8)).items.map(\.run) == ["./set.sh mute"])
        #expect(try await vol.run("./find.sh", query: "400").isEmpty)
        #expect(try await vol.run("./find.sh", query: "loud").isEmpty)
    }

    @Test func killProcessListsAndKills() async throws {
        let kp = try install("kill-process")
        defer { try? FileManager.default.removeItem(at: kp.dir) }
        let entry = try #require(PluginOutput.parse(Data(try await kp.run("./items.sh").utf8)).items.first)
        let opened = try await kp.activate(entry)
        let view = try #require(opened.view)
        #expect(opened.problems.isEmpty)
        #expect(view.reload == "./list.sh")
        #expect(view.refreshSeconds == 3)
        #expect(!view.items.isEmpty)
        #expect(view.items.allSatisfy { $0.run?.hasPrefix("./kill.sh ") == true && $0.id?.hasPrefix("pid:") == true })
        #expect(!view.items.contains { ["ps", "sort", "awk"].contains($0.title) }) // not its own pipeline

        // A process that ignores ↵'s polite quit: `kill sleep` finds it, ↵ asks, ↵ again force-quits.
        let sleeper = Process()
        sleeper.executableURL = URL(fileURLWithPath: "/bin/sh")
        sleeper.arguments = ["-c", "trap '' TERM; exec sleep 30"]
        try sleeper.run()
        defer { if sleeper.isRunning { sleeper.terminate() } }
        try await Task.sleep(for: .milliseconds(200)) // until it's `sleep`
        let found = PluginOutput.parse(Data(try await kp.run(#"./list.sh rows "$1""#, query: "slee").utf8)).items
        let row = try #require(found.first { $0.id == "pid:\(sleeper.processIdentifier)" })
        #expect(row.title == "sleep")
        #expect(row.subtitle?.contains("PID \(sleeper.processIdentifier)") == true)
        let asked = try await kp.activate(row)
        #expect(asked.view == nil) // effects only, so a live view reloads
        #expect(asked.effects.first?.notice == "Asked sleep to quit · ↵ again force-quits it")
        #expect(try await kp.activate(row).effects.first?.notice == "Force-quit sleep")
        try await Task.sleep(for: .milliseconds(100))
        // Not reaped yet (a zombie), and already counts as gone.
        #expect(try await kp.activate(row).effects.first?.notice == "It already quit")
        for _ in 0..<50 where sleeper.isRunning { try await Task.sleep(for: .milliseconds(50)) } // never block a test thread
        #expect(try await kp.run(#"./list.sh rows "$1""#, query: "no-such-process-name").isEmpty)
    }

    @Test func dockerContainersDrillDown() async throws {
        let dk = try install("docker")
        defer { try? FileManager.default.removeItem(at: dk.dir) }
        // A fake docker with one running and one stopped container.
        let bin = dk.dir.appendingPathComponent("bin")
        try script(bin, "docker", #"""
            #!/bin/sh
            echo "$*" >> "$(dirname "$0")/calls"
            case $1 in
              ps) printf 'exited\tbbb222\t"db"\t"postgres:16"\t"Exited (0) 2 hours ago"\n'
                  printf 'running\taaa111\t"web \\"x\\""\t"nginx:1"\t"Up 3 minutes"\n' ;;
              inspect) [ "$4" = aaa111 ] && printf 'running\t"/web"\n' || printf 'exited\t"/db"\n' ;;
              port) echo '80/tcp -> 0.0.0.0:8080'; echo '80/tcp -> [::]:8080' ;;
              logs) printf 'first\nsecond\n' ;;
              start|stop|restart) echo "$2" ;;
            esac
            """#)
        func open(_ command: String) async throws -> PluginResult { PluginResult.parse(Data(try await dk.run(command, bin: bin).utf8)) }

        let list = try #require(try await open("./containers.sh").view)
        #expect(list.reload == "./containers.sh")
        #expect(list.items.map(\.title) == [#"web "x""#, "db"]) // running first
        #expect(list.items.map(\.icon) == ["🟢", "⚪️"])
        #expect(list.items.first?.subtitle == "nginx:1 · Up 3 minutes")

        let web = try #require(try await open("./container.sh aaa111").view)
        #expect(web.title == "web")
        #expect(web.items.map(\.title) == ["Logs", "Open Shell", "Open localhost:8080", "Restart", "Stop", "Copy ID"])
        #expect(web.items[2].open == "http://localhost:8080")
        let db = try #require(try await open("./container.sh bbb222").view)
        #expect(db.items.map(\.title) == ["Start", "Logs", "Copy ID"])

        let logs = try #require(try await open("./logs.sh aaa111").view)
        #expect(logs.layout == .detail)
        #expect(logs.text == "second\nfirst") // newest first
        #expect(logs.refreshSeconds == 2)

        #expect(try await open("./act.sh start bbb222").effects.first?.notice == "Started")
        #expect(try await open("./act.sh stop aaa111").effects.first?.notice == "Stopping…")
        // Ids go into commands, so only hex is accepted.
        await #expect(throws: PluginRunner.Failure.self) { _ = try await dk.run("./container.sh 'a;b'", bin: bin) }

        // Docker not running: one clear line.
        let down = dk.dir.appendingPathComponent("down")
        try script(down, "docker", "#!/bin/sh\necho 'Cannot connect to the Docker daemon' >&2\nexit 1\n")
        do {
            _ = try await dk.run("./containers.sh", bin: down)
            Issue.record("expected a failure")
        } catch let failure as PluginRunner.Failure {
            #expect(failure.description.contains("Docker isn't running: Cannot connect to the Docker daemon"))
        }
    }

    /// The `herdr` example against a fake `herdr` through the real `jq`: who needs you first, ↵ focuses.
    @Test(.enabled(if: FileManager.default.isExecutableFile(atPath: "/usr/bin/jq")))
    func herdrAgentsNeedYouFirst() async throws {
        let hd = try install("herdr", settings: ["app": ""])
        defer { try? FileManager.default.removeItem(at: hd.dir) }
        let bin = hd.dir.appendingPathComponent("bin")
        try script(bin, "herdr", #"""
            #!/bin/sh
            echo "$*" >> "$(dirname "$0")/calls"
            case "$1 $2" in
              "agent list") cat <<'JSON'
            {"result":{"type":"agent_list","agents":[
              {"pane_id":"w1:p1","name":"claude","agent_status":"working","foreground_cwd":"/tmp/api"},
              {"pane_id":"w1:p2","name":"codex","agent_status":"blocked","foreground_cwd":"/tmp/web"},
              {"pane_id":"w2:p1","name":"pi","agent_status":"done","terminal_title":"pi: fix tests"},
              {"pane_id":"w2:p2","agent_status":"idle"},
              {"pane_id":"w3:p1","agent":"claude","agent_session":{"source":"claude","agent":"claude","kind":"id","value":"abc"},"agent_status":"idle"}]}}
            JSON
              ;;
              "agent focus") ;;
              "agent explain") echo "matched approval prompt" ;;
              "agent read") if [ "$5" = visible ]; then cat <<'SCREEN'
             1. Old menu, scrolled away
             2. Also old
            Do you want to make this edit to app.ts?
            ❯ 1. Yes
              2. Yes, and don't ask again this session
              3. No, and tell Claude what to do differently
            Allow it? [y/n]
            SCREEN
                else echo "Allow edit to src/app.ts? [y/n]  ($3 $4 $5 $6)"; fi ;;
            esac
            """#)
        func open(_ command: String) async throws -> PluginResult { PluginResult.parse(Data(try await hd.run(command, bin: bin).utf8)) }

        let rows = PluginOutput.parse(Data(try await hd.run("./items.sh", bin: bin).utf8)).items
        #expect(rows.first?.title == "Herdr Agents")
        #expect(rows.first?.subtitle == "1 needs you · 1 working · 1 done")
        #expect(rows.dropFirst().map(\.title) == ["codex", "pi", "claude", "w2:p2", "claude"]) // blocked, done, working, idle; an
                                                                                           // agent_session never stands in for the name
        #expect(rows[1].icon == "🔴")
        #expect(rows[1].subtitle == "needs you · Allow it? [y/n]") // what it asks, not its folder
        #expect(rows[3].subtitle == "working · /tmp/api")
        #expect(rows[1].run == "./answers.sh w1:p2") // ↵ on one that needs you: its answers
        #expect(rows[2].run == "./focus.sh w2:p1")   // any other: its pane
        #expect(rows[1].actions?.map(\.title) == ["Read Its Screen", "Answer…", "Jump to Pane", "Why This Status?", "Mute for 30 Min", "Copy Pane ID"])
        // Answer…: the choices on the agent's screen, one row each, plus a typed reply.
        let answers = try #require(try await open("./answers.sh w1:p2").view)
        #expect(answers.items.map(\.title) == ["Yes", "Yes, and don't ask again this session", "No, and tell Claude what to do differently",
                                               "Yes", "No", "Jump to Pane", "Type a reply…"])
        #expect(answers.items.map(\.subtitle) == ["Sends 1", "Sends 2", "Sends 3", "Sends y", "Sends n", "See it all in herdr", "Anything else, sent as you type it"])
        _ = try await hd.activate(answers.items[1], bin: bin)
        // The badge's click: the answers of the first agent that needs you.
        #expect(try await open("./answers.sh next").view?.title == "Answer w1:p2")
        // A typed reply reaches herdr as one argument, never run.
        let typed = answers.items[6]
        #expect(typed.arguments?.count == 1)
        let sent = try await hd.activate(typed, arguments: ["1 $(touch /tmp/pwned) --help"], bin: bin)
        #expect(sent.effects.first?.notice == "Sent")
        let replyCalls = try String(contentsOf: bin.appendingPathComponent("calls"), encoding: .utf8)
        #expect(replyCalls.contains("agent prompt w1:p2 2\n"))
        #expect(replyCalls.contains("agent prompt w1:p2 1 $(touch /tmp/pwned) --help\n"))
        await #expect(throws: PluginRunner.Failure.self) { _ = try await hd.activate(typed, arguments: [""], bin: bin) }
        #expect(rows.filter { $0.suggest == true }.map(\.title) == ["codex"]) // only who needs you, on the empty bar

        let list = try #require(try await open("./agents.sh").view)
        #expect(list.reload == "./agents.sh")
        #expect(list.refreshSeconds == 2)
        #expect(list.items.map(\.id) == ["herdr:w1:p2", "herdr:w2:p1", "herdr:w1:p1", "herdr:w2:p2", "herdr:w3:p1", "herdr:mute-all"])

        #expect(try await hd.run("./badge.sh", bin: bin).trimmingCharacters(in: .whitespacesAndNewlines)
                == "1 needs you · 1 working · 1 done")
        _ = try await hd.run("./focus.sh next", bin: bin) // the blocked one
        _ = try await hd.run("./focus.sh w2:p1", bin: bin)
        let calls = try String(contentsOf: bin.appendingPathComponent("calls"), encoding: .utf8)
        #expect(calls.contains("agent focus w1:p2\n"))
        #expect(calls.contains("agent focus w2:p1\n"))
        let screen = try #require(try await open("./read.sh w1:p2").view)
        #expect(screen.layout == .detail && screen.refreshSeconds == 2 && screen.reload == "./read.sh w1:p2")
        #expect(screen.text == "Allow edit to src/app.ts? [y/n]  (w1:p2 --source recent --lines)")
        await #expect(throws: PluginRunner.Failure.self) { _ = try await hd.run("./read.sh '-x'", bin: bin) }
        let why = try #require(try await open("./explain.sh w1:p2").view)
        #expect(why.text == "matched approval prompt")
        // Ids go into commands, so only plain ids are accepted.
        await #expect(throws: PluginRunner.Failure.self) { _ = try await hd.run("./focus.sh 'a;b'", bin: bin) }

        // herdr not running: the badge hides, the list says why.
        let down = hd.dir.appendingPathComponent("down")
        try script(down, "herdr", "#!/bin/sh\necho 'no herdr server' >&2\nexit 1\n")
        #expect(try await hd.run("./badge.sh", bin: down).isEmpty)
        do {
            _ = try await hd.run("./agents.sh", bin: down)
            Issue.record("expected a failure")
        } catch let failure as PluginRunner.Failure {
            #expect(failure.description.contains("herdr isn't running: no herdr server"))
        }
    }

    /// herdr's real `agent list` output (shape from herdr's src/api/schema, AgentInfo and the
    /// agent_list response, at e8d7d97): every field it sends, optional ones left out as it does.
    @Test(.enabled(if: FileManager.default.isExecutableFile(atPath: "/usr/bin/jq")))
    func herdrRealOutputShape() async throws {
        let hd = try install("herdr", settings: ["app": ""])
        defer { try? FileManager.default.removeItem(at: hd.dir) }
        let fixture = URL(fileURLWithPath: #filePath.components(separatedBy: "/Tests/")[0] + "/Tests/fixtures/herdr-agent-list.json")
        let bin = hd.dir.appendingPathComponent("bin")
        try script(bin, "herdr", "#!/bin/sh\n[ \"$1 $2\" = 'agent list' ] && cat '\(fixture.path)'\nexit 0\n")
        let list = try #require(PluginResult.parse(Data(try await hd.run("./agents.sh", bin: bin).utf8)).view)
        #expect(list.items.map(\.title) == ["reviewer", "pi", "Claude", "w2:p2", "Mute All for 1 Hour"]) // your name, else herdr's display name
        #expect(list.items.map(\.icon) == ["🔴", "🟢", "🟡", "❔", "bell.slash"])
        #expect(list.items.map(\.run) == ["./answers.sh w1:p2", "./focus.sh w2:p1", "./focus.sh w1:p1", "./focus.sh w2:p2", "./mute.sh all"])
        #expect(list.items[2].subtitle == "working · Fix login bug · /Users/me/code/api") // its task, then its folder
        #expect(try await hd.run("./badge.sh", bin: bin) == "1 needs you · 1 working · 1 done\n")
    }

    /// The herdr badge notifies once per agent that starts waiting on you, never on its first check.
    @Test(.enabled(if: FileManager.default.isExecutableFile(atPath: "/usr/bin/jq")))
    func herdrNotifiesWhenAnAgentNeedsYou() async throws {
        let hd = try install("herdr", settings: ["app": ""])
        defer { try? FileManager.default.removeItem(at: hd.dir) }
        let bin = hd.dir.appendingPathComponent("bin")
        try script(bin, "herdr", """
            #!/bin/sh
            d=$(dirname "$0")
            if [ "$2" = read ]; then cat "$d/screen-$3" 2>/dev/null; else cat "$d/agents.json"; fi
            """)
        // A fake terminal-notifier, first on PATH: a real one (CI runners have it) never runs.
        try script(bin, "terminal-notifier", """
            #!/bin/sh
            printf '%s\\n' "$@" > "$(dirname "$0")/clicked"
            echo "$4" >> "$(dirname "$0")/notified"
            """)
        func agents(_ list: [(String, String, String)]) throws {
            let rows = list.map { #"{"pane_id":"\#($0.0)","name":"\#($0.1)","agent_status":"\#($0.2)"}"# }
            try #"{"result":{"agents":[\#(rows.joined(separator: ","))]}}"#
                .write(to: bin.appendingPathComponent("agents.json"), atomically: true, encoding: .utf8)
        }
        func notified() -> [String] {
            ((try? String(contentsOf: bin.appendingPathComponent("notified"), encoding: .utf8)) ?? "")
                .split(separator: "\n").map(String.init)
        }

        try agents([("w1:p1", "claude", "blocked")])
        #expect(try await hd.run("./badge.sh", bin: bin) == "1 needs you\n")
        #expect(notified().isEmpty) // the first check only takes note
        try agents([("w1:p1", "claude", "blocked"), ("w1:p2", "codex", "blocked")])
        _ = try await hd.run("./badge.sh", bin: bin)
        #expect(notified() == ["codex needs you"])
        _ = try await hd.run("./badge.sh", bin: bin)
        #expect(notified() == ["codex needs you"]) // once
        try agents([("w1:p1", "claude", "working"), ("w1:p2", "codex", "blocked")])
        _ = try await hd.run("./badge.sh", bin: bin)
        try agents([("w1:p1", "claude", "blocked"), ("w1:p2", "codex", "blocked")])
        _ = try await hd.run("./badge.sh", bin: bin)
        #expect(notified() == ["codex needs you", "claude needs you"]) // blocked again after working

        // A click runs `herdr agent focus` on that agent, then brings the app forward.
        let clicky = try install("herdr", settings: ["app": "Ghostty"])
        defer { try? FileManager.default.removeItem(at: clicky.dir) }
        _ = try await clicky.run("./badge.sh", bin: bin)
        try agents([("w1:p1", "claude", "blocked"), ("w1:p2", "codex", "blocked"), ("w9:p1", "pi", "blocked")])
        _ = try await clicky.run("./badge.sh", bin: bin)
        let clicked = try String(contentsOf: bin.appendingPathComponent("clicked"), encoding: .utf8).split(separator: "\n").map(String.init)
        #expect(clicked == ["-title", "Herdr", "-message", "pi needs you", "-group", "herdr-w9:p1", "-execute",
                            "'\(bin.path)/herdr' agent focus 'w9:p1' && open -a 'Ghostty'"])
        #expect(notified() == ["codex needs you", "claude needs you", "pi needs you"])

        // The banner says what it asks: the last question on its screen, not a menu choice, and never run.
        try """
            Earlier: should I run the tests? Done.
            ╭──────────────────────────────────────╮
            │ Do you want to make this edit to app.ts?  │
            │ ❯ 1. Yes                               │
            │   2. Yes, and don't ask again?         │
            ╰──────────────────────────────────────╯
            """.write(to: bin.appendingPathComponent("screen-w9:p2"), atomically: true, encoding: .utf8)
        try String(repeating: "$(touch /tmp/pwned) é ", count: 20).appending("?")
            .write(to: bin.appendingPathComponent("screen-w9:p3"), atomically: true, encoding: .utf8)
        try agents([("w9:p2", "reviewer", "blocked"), ("w9:p3", "pi", "blocked")])
        _ = try await clicky.run("./badge.sh", bin: bin)
        let asked = notified().suffix(2)
        #expect(asked.first == "reviewer needs you: Do you want to make this edit to app.ts?")
        #expect(asked.last?.hasPrefix("pi needs you: $(touch /tmp/pwned) é") == true)
        #expect(asked.last?.hasSuffix("…") == true)
        #expect(asked.last.map { $0.count == "pi needs you: ".count + 100 } == true)
        #expect(!FileManager.default.fileExists(atPath: "/tmp/pwned"))

        // sound: one per agent, matched on its name (any case), `*` for the rest; no flag when unset; odd names ignored.
        func sounds(_ setting: String, _ list: [(String, String)]) async throws -> [String] {
            let sh = try install("herdr", settings: ["app": "", "sound": setting])
            defer { try? FileManager.default.removeItem(at: sh.dir) }
            try agents([])
            _ = try await sh.run("./badge.sh", bin: bin)
            var out: [String] = []
            for (pane, name) in list {
                try agents([(pane, name, "blocked")])
                _ = try await sh.run("./badge.sh", bin: bin)
                let args = try String(contentsOf: bin.appendingPathComponent("clicked"), encoding: .utf8)
                    .split(separator: "\n").map(String.init)
                out.append(args.firstIndex(of: "-sound").map { args[$0 + 1] } ?? "-")
                try agents([])
                _ = try await sh.run("./badge.sh", bin: bin)
            }
            return out
        }
        #expect(try await sounds("claude=Glass, Codex = Ping ,*=Pop", [("s:1", "claude"), ("s:2", "codex"), ("s:3", "pi")])
                == ["Glass", "Ping", "Pop"])
        #expect(try await sounds("claude=Glass", [("s:4", "claude"), ("s:5", "pi")]) == ["Glass", "-"])
        #expect(try await sounds("Submarine", [("s:6", "pi")]) == ["Submarine"])
        #expect(try await sounds("pi=$(touch /tmp/pwned)", [("s:7", "pi")]) == ["-"])
        #expect(try await sounds("", [("s:8", "pi")]) == ["-"])
        #expect(!FileManager.default.fileExists(atPath: "/tmp/pwned"))
        let before = notified().count

        let quiet = try install("herdr", settings: ["app": "", "notify": "false"])
        defer { try? FileManager.default.removeItem(at: quiet.dir) }
        _ = try await quiet.run("./badge.sh", bin: bin)
        try agents([("w1:p3", "pi", "blocked")])
        _ = try await quiet.run("./badge.sh", bin: bin)
        #expect(notified().count == before)
    }

    /// herdr's own state label wins over ours; a waiting agent's screen is read once per state, not every refresh.
    @Test func herdrUsesItsLabelsAndReadsEachQuestionOnce() async throws {
        let hd = try install("herdr", settings: ["app": "", "notify": "false"])
        defer { try? FileManager.default.removeItem(at: hd.dir) }
        let bin = hd.dir.appendingPathComponent("bin")
        try script(bin, "herdr", """
            #!/bin/sh
            d=$(dirname "$0")
            case "$1 $2" in
              "agent list") cat "$d/agents.json" ;;
              "agent read") echo "$3" >> "$d/reads"; cat "$d/screen" ;;
            esac
            """)
        func state(seq: Int, labels: String = "{}") throws {
            try #"""
                {"result":{"agents":[
                  {"pane_id":"w1:p1","name":"claude","agent_status":"blocked","state_change_seq":\#(seq),
                   "state_labels":\#(labels),"foreground_cwd":"/tmp/api"},
                  {"pane_id":"w1:p2","name":"codex","agent_status":"working","state_labels":{"working":"Thinking hard"}},
                  {"pane_id":"w1:p3","name":"old","agent_status":"blocked"}]}}
                """#.write(to: bin.appendingPathComponent("agents.json"), atomically: true, encoding: .utf8)
        }
        func reads() -> [String] {
            ((try? String(contentsOf: bin.appendingPathComponent("reads"), encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
        }
        func rows() async throws -> [PluginItem] { try #require(PluginResult.parse(Data(try await hd.run("./agents.sh", bin: bin).utf8)).view).items }
        try "Edit app.ts?\n❯ 1. Yes\n".write(to: bin.appendingPathComponent("screen"), atomically: true, encoding: .utf8)

        try state(seq: 4, labels: #"{"blocked":"Waiting for approval"}"#)
        var list = try await rows()
        #expect(list.map(\.subtitle) == ["Answer All 2" == list.first?.title ? "Every agent that needs you, in one list" : nil,
                                         "Waiting for approval · Edit app.ts?", "needs you · Edit app.ts?",
                                         "Thinking hard", "No notifications from any agent; they stay listed"].compactMap { $0 })
        _ = try await rows()
        _ = try await rows()
        // w1:p1 (seq 4) read once; w1:p3 reports no seq (an older herdr), so it's read every time.
        #expect(reads().filter { $0 == "w1:p1" }.count == 1)
        #expect(reads().filter { $0 == "w1:p3" }.count == 3)

        // How long it has waited: from when Euclid first saw the state (here, 12 minutes ago).
        let since = try await hd.run(#"printf %s "${TMPDIR:-/tmp}/euclid-herdr-since-$(printf %s "$PWD" | cksum | cut -d ' ' -f 1)""#, bin: bin)
        try "w1:p1\t4\t\(Int(Date().timeIntervalSince1970) - 12 * 60 - 5)\n".write(toFile: since, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(atPath: since) }
        #expect(try await rows()[1].subtitle == "Waiting for approval (12 min) · Edit app.ts?")
        #expect(try await rows()[2].subtitle == "needs you · Edit app.ts?") // no seq from herdr: no age

        try "Run the migration?\n".write(to: bin.appendingPathComponent("screen"), atomically: true, encoding: .utf8)
        try state(seq: 6) // its state moved on: read again; no label from the agent: ours
        list = try await rows()
        #expect(list[1].subtitle == "needs you · Run the migration?")
        #expect(reads().filter { $0 == "w1:p1" }.count == 2)
    }

    /// The agent that has waited on you longest comes first, and the badge click goes to it.
    @Test func herdrOldestWaitFirst() async throws {
        let hd = try install("herdr", settings: ["app": "", "notify": "false"])
        defer { try? FileManager.default.removeItem(at: hd.dir) }
        let bin = hd.dir.appendingPathComponent("bin")
        try script(bin, "herdr", """
            #!/bin/sh
            d=$(dirname "$0")
            echo "$*" >> "$d/calls"
            [ "$1 $2" = "agent list" ] && cat <<'JSON'
            {"result":{"agents":[
              {"pane_id":"w1:p1","name":"new","agent_status":"blocked","state_change_seq":3},
              {"pane_id":"w1:p2","name":"old","agent_status":"blocked","state_change_seq":8},
              {"pane_id":"w1:p3","name":"busy","agent_status":"working","state_change_seq":2},
              {"pane_id":"w1:p4","name":"unseen","agent_status":"blocked","state_change_seq":1}]}}
            JSON
            exit 0
            """)
        let since = try await hd.run(#"printf %s "${TMPDIR:-/tmp}/euclid-herdr-since-$(printf %s "$PWD" | cksum | cut -d ' ' -f 1)""#, bin: bin)
        defer { try? FileManager.default.removeItem(atPath: since) }
        let now = Int(Date().timeIntervalSince1970)
        // "old" has waited 40 min, "new" 5; "unseen" isn't in the file yet; a stale seq for "new" doesn't count.
        try "w1:p1\t2\t\(now - 9000)\nw1:p1\t3\t\(now - 300)\nw1:p2\t8\t\(now - 2400)\n"
            .write(toFile: since, atomically: true, encoding: .utf8)
        let list = try #require(PluginResult.parse(Data(try await hd.run("./agents.sh", bin: bin).utf8)).view)
        #expect(list.items.map(\.title) == ["Answer All 3", "old", "new", "unseen", "busy", "Mute All for 1 Hour"])
        #expect(list.items[1].subtitle == "needs you (40 min)")
        _ = try await hd.run("./focus.sh next", bin: bin)
        let calls = try String(contentsOf: bin.appendingPathComponent("calls"), encoding: .utf8)
        #expect(calls.contains("agent focus w1:p2\n")) // the oldest wait
    }

    /// Answer All: every waiting agent's choices in one live list; the badge opens it when several wait.
    @Test func herdrAnswerAll() async throws {
        let hd = try install("herdr", settings: ["app": "", "notify": "false"])
        defer { try? FileManager.default.removeItem(at: hd.dir) }
        let bin = hd.dir.appendingPathComponent("bin")
        try script(bin, "herdr", """
            #!/bin/sh
            d=$(dirname "$0")
            echo "$*" >> "$d/calls"
            case "$1 $2" in
              "agent list") cat "$d/agents.json" ;;
              "agent read") cat "$d/screen-$3" 2>/dev/null ;;
            esac
            """)
        func agents(_ list: [(String, String, String)]) throws {
            let rows = list.map { #"{"pane_id":"\#($0.0)","name":"\#($0.1)","agent_status":"\#($0.2)"}"# }
            try #"{"result":{"agents":[\#(rows.joined(separator: ","))]}}"#
                .write(to: bin.appendingPathComponent("agents.json"), atomically: true, encoding: .utf8)
        }
        try "Edit app.ts?\n❯ 1. Yes\n  2. No\n".write(to: bin.appendingPathComponent("screen-w1:p1"), atomically: true, encoding: .utf8)
        try "Run the migration? [y/n]\n".write(to: bin.appendingPathComponent("screen-w1:p2"), atomically: true, encoding: .utf8)
        func open(_ command: String) async throws -> PluginResult { PluginResult.parse(Data(try await hd.run(command, bin: bin).utf8)) }

        try agents([("w1:p1", "claude", "blocked"), ("w1:p2", "codex", "blocked"), ("w1:p3", "pi", "working")])
        let list = try #require(try await open("./agents.sh").view)
        #expect(list.items.first?.title == "Answer All 2")
        #expect(list.items.first?.run == "./answers.sh all")

        let all = try #require(try await open("./answers.sh next").view) // several wait: all of them
        #expect(all.title == "Answer All" && all.reload == "./answers.sh all" && all.refreshSeconds == 2)
        #expect(all.items.map(\.title) == ["claude: Yes", "claude: No", "claude: Type a reply…",
                                           "codex: Yes", "codex: No", "codex: Type a reply…"])
        #expect(Set(all.items.compactMap(\.id)).count == 6) // ids differ per agent
        _ = try await hd.activate(all.items[3], bin: bin)
        _ = try await hd.activate(all.items[0], bin: bin)
        _ = try await hd.activate(all.items[2], arguments: ["later; $(touch /tmp/pwned)"], bin: bin)
        let calls = try String(contentsOf: bin.appendingPathComponent("calls"), encoding: .utf8)
        #expect(calls.contains("agent prompt w1:p2 y\n"))
        #expect(calls.contains("agent prompt w1:p1 1\n"))
        #expect(calls.contains("agent prompt w1:p1 later; $(touch /tmp/pwned)\n"))
        #expect(!FileManager.default.fileExists(atPath: "/tmp/pwned"))

        try agents([("w1:p2", "codex", "blocked")]) // one waits: its own answers
        #expect(try await open("./answers.sh next").view?.title == "Answer w1:p2")
        #expect(try await open("./agents.sh").view?.items.first?.title == "codex")
        try agents([])
        #expect(try await open("./answers.sh all").view?.items.map(\.title) == ["No agent needs you"])
    }

    /// nudge = "10": one more notification when an agent is still waiting after 10 minutes, once per wait.
    @Test func herdrNudgesWhenAnAgentKeepsWaiting() async throws {
        let hd = try install("herdr", settings: ["app": "", "nudge": "10"])
        defer { try? FileManager.default.removeItem(at: hd.dir) }
        let bin = hd.dir.appendingPathComponent("bin")
        try script(bin, "herdr", """
            #!/bin/sh
            d=$(dirname "$0")
            if [ "$2" = read ]; then printf 'Edit app.ts?\\n  1. Yes\\n'; else cat "$d/agents.json"; fi
            """)
        try script(bin, "terminal-notifier", "#!/bin/sh\necho \"$4\" >> \"$(dirname \"$0\")/notified\"\n")
        func waiting(seq: Int) throws {
            try #"{"result":{"agents":[{"pane_id":"w1:p1","name":"claude","agent_status":"blocked","state_change_seq":\#(seq)}]}}"#
                .write(to: bin.appendingPathComponent("agents.json"), atomically: true, encoding: .utf8)
        }
        func notified() -> [String] {
            ((try? String(contentsOf: bin.appendingPathComponent("notified"), encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
        }
        func path(_ kind: String) async throws -> String {
            try await hd.run(#"printf %s "${TMPDIR:-/tmp}/euclid-herdr-\#(kind)-$(printf %s "$PWD" | cksum | cut -d ' ' -f 1)""#, bin: bin)
        }
        let since = try await path("since"), nudged = try await path("nudged"), seen = try await path("notified")
        defer { for f in [since, nudged, seen] { try? FileManager.default.removeItem(atPath: f) } }
        func waitedSince(_ seq: Int, minutes: Int) throws {
            try "w1:p1\t\(seq)\t\(Int(Date().timeIntervalSince1970) - minutes * 60 - 5)\n".write(toFile: since, atomically: true, encoding: .utf8)
        }

        try waiting(seq: 5)
        _ = try await hd.run("./badge.sh", bin: bin)      // takes note
        _ = try await hd.run("./badge.sh", bin: bin)      // starts its clock: nothing yet
        #expect(notified().isEmpty)
        try waitedSince(5, minutes: 11)
        _ = try await hd.run("./badge.sh", bin: bin)
        #expect(notified() == ["claude still needs you (11 min): Edit app.ts?"])
        _ = try await hd.run("./badge.sh", bin: bin)
        #expect(notified().count == 1)                     // once per wait

        try waiting(seq: 7)                                // it moved on and waits anew
        _ = try await hd.run("./badge.sh", bin: bin)
        #expect(notified().count == 1)                     // a fresh wait: its clock restarts
        try waitedSince(7, minutes: 25)
        _ = try await hd.run("./badge.sh", bin: bin)
        #expect(notified().last == "claude still needs you (25 min): Edit app.ts?")

        for setting in ["", "soon", "0"] {                 // off, and never a broken notification
            let off = try install("herdr", settings: ["app": "", "nudge": setting])
            defer { try? FileManager.default.removeItem(at: off.dir) }
            let offSince = try await off.run(#"printf %s "${TMPDIR:-/tmp}/euclid-herdr-since-$(printf %s "$PWD" | cksum | cut -d ' ' -f 1)""#, bin: bin)
            defer { try? FileManager.default.removeItem(atPath: offSince) }
            try "w1:p1\t7\t\(Int(Date().timeIntervalSince1970) - 25 * 60)\n".write(toFile: offSince, atomically: true, encoding: .utf8)
            _ = try await off.run("./badge.sh", bin: bin)
            _ = try await off.run("./badge.sh", bin: bin)  // 25 min waiting, but no nudge
            #expect(notified().count == 2, "nudge = \(setting)")
        }
    }

    /// Mute for 30 Min silences one agent's banners; it stays listed and counted, and Unmute brings them back.
    @Test func herdrMuteSilencesOneAgent() async throws {
        let hd = try install("herdr", settings: ["app": ""])
        defer { try? FileManager.default.removeItem(at: hd.dir) }
        let bin = hd.dir.appendingPathComponent("bin")
        try script(bin, "herdr", """
            #!/bin/sh
            d=$(dirname "$0")
            if [ "$2" = read ]; then printf 'Run tests?\\n  1. Yes\\n'; else cat "$d/agents.json"; fi
            """)
        try script(bin, "terminal-notifier", "#!/bin/sh\necho \"$4\" >> \"$(dirname \"$0\")/notified\"\n")
        func waiting(_ panes: [String], seq: Int) throws {
            let agents = panes.map { #"{"pane_id":"\#($0)","name":"\#($0 == "w1:p1" ? "claude" : "codex")","agent_status":"blocked","state_change_seq":\#(seq)}"# }
            try #"{"result":{"agents":[\#(agents.joined(separator: ","))]}}"#
                .write(to: bin.appendingPathComponent("agents.json"), atomically: true, encoding: .utf8)
        }
        func notified() -> [String] {
            ((try? String(contentsOf: bin.appendingPathComponent("notified"), encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
        }
        var files: [String] = []
        for kind in ["since", "notified", "muted", "asked"] {
            files.append(try await hd.run(#"printf %s "${TMPDIR:-/tmp}/euclid-herdr-\#(kind)-$(printf %s "$PWD" | cksum | cut -d ' ' -f 1)""#, bin: bin))
        }
        defer { for f in files { try? FileManager.default.removeItem(atPath: f) } }

        try waiting([], seq: 1)
        _ = try await hd.run("./badge.sh", bin: bin)                    // takes note
        #expect(try await hd.run("./mute.sh w1:p1", bin: bin).contains("Muted for 30 min"))
        try waiting(["w1:p1", "w1:p2"], seq: 2)
        #expect(try await hd.run("./badge.sh", bin: bin).contains("2 need"))  // still counted
        #expect(notified() == ["codex needs you: Run tests?"])           // only the one not muted

        let rows = try await hd.run("./items.sh", bin: bin).split(separator: "\n").map(String.init)
        let muted = try #require(rows.first { $0.contains(#""id":"herdr:w1:p1""#) })
        #expect(muted.contains("· muted") && muted.contains(#""title":"Unmute""#) && !muted.contains("Mute for 30 Min"))
        let clock = DateFormatter(); clock.dateFormat = "HH:mm"
        let ends = [29, 30].map { clock.string(from: Date().addingTimeInterval(Double($0 * 60))) } // either side of a minute
        #expect(ends.contains { muted.contains("· muted until \($0)") }, "\(muted)")
        let other = try #require(rows.first { $0.contains(#""id":"herdr:w1:p2""#) })
        #expect(other.contains(#""title":"Mute for 30 Min""#) && !other.contains("muted"))

        #expect(try await hd.run("./mute.sh w1:p1 off", bin: bin).contains("back on"))
        try waiting([], seq: 3)
        _ = try await hd.run("./badge.sh", bin: bin)
        try waiting(["w1:p1"], seq: 4)
        _ = try await hd.run("./badge.sh", bin: bin)
        #expect(notified().last == "claude needs you: Run tests?")        // banners again

        // A mute ends when that agent finishes: its next question gets a banner, well inside the 30 min.
        _ = try await hd.run("./mute.sh w1:p1", bin: bin)
        try #"{"result":{"agents":[{"pane_id":"w1:p1","name":"claude","agent_status":"done","state_change_seq":5}]}}"#
            .write(to: bin.appendingPathComponent("agents.json"), atomically: true, encoding: .utf8)
        _ = try await hd.run("./badge.sh", bin: bin)
        let banners = notified().count
        try waiting(["w1:p1"], seq: 6)
        _ = try await hd.run("./badge.sh", bin: bin)
        #expect(notified().count == banners + 1 && notified().last == "claude needs you: Run tests?")

        _ = try await hd.run("./mute.sh w1:p1 1", bin: bin)               // expired mutes don't count
        let f = files[2]
        try "w1:p1\t\(Int(Date().timeIntervalSince1970) - 5)\n".write(toFile: f, atomically: true, encoding: .utf8)
        #expect(!(try await hd.run("./items.sh", bin: bin).contains("· muted")))
        await #expect(throws: (any Error).self) { try await hd.run("./mute.sh 'w1;rm' 5", bin: bin) }
        await #expect(throws: (any Error).self) { try await hd.run("./mute.sh w1:p1 soon", bin: bin) }

        // The mute setting sets how long, and the ⌘K title says so; nonsense falls back to 30.
        for (setting, title, minutes) in [("10", "Mute for 10 Min", 10), ("soon", "Mute for 30 Min", 30)] {
            let custom = try install("herdr", settings: ["app": "", "mute": setting])
            defer { try? FileManager.default.removeItem(at: custom.dir) }
            let mutedPath = try await custom.run(#"printf %s "${TMPDIR:-/tmp}/euclid-herdr-muted-$(printf %s "$PWD" | cksum | cut -d ' ' -f 1)""#, bin: bin)
            defer { try? FileManager.default.removeItem(atPath: mutedPath) }
            try waiting(["w1:p1"], seq: 9)
            #expect(try await custom.run("./items.sh", bin: bin).contains(#""title":"\#(title)""#))
            #expect(try await custom.run("./mute.sh w1:p1", bin: bin).contains("Muted for \(minutes) min"))
            let until = try #require(Int(try String(contentsOfFile: mutedPath, encoding: .utf8).split(separator: "\t")[1]
                .trimmingCharacters(in: .whitespacesAndNewlines)))
            #expect(abs(until - Int(Date().timeIntervalSince1970) - minutes * 60) < 30)
        }

        // Mute All for 1 Hour: the live list offers it, and then no agent sends a banner.
        try FileManager.default.removeItem(atPath: f)
        let list = try await hd.run("./agents.sh", bin: bin)
        #expect(list.contains(#""title":"Mute All for 1 Hour""#) && list.contains(#""run":"./mute.sh all""#))
        #expect(try await hd.run("./mute.sh all", bin: bin).contains("All agents muted for 60 min"))
        let mutedList = try await hd.run("./agents.sh", bin: bin)
        #expect(mutedList.contains(#""title":"Unmute All""#) && !mutedList.contains("Mute All for 1 Hour"))
        #expect(mutedList.contains("· all muted") && mutedList.contains(#""run":"./mute.sh all off""#))
        #expect([59, 60].map { clock.string(from: Date().addingTimeInterval(Double($0 * 60))) }
            .contains { mutedList.contains("· all muted until \($0)") }, "\(mutedList)")
        let before = notified().count
        try waiting([], seq: 5)
        _ = try await hd.run("./badge.sh", bin: bin)
        try waiting(["w1:p1", "w1:p2"], seq: 6)
        #expect(try await hd.run("./badge.sh", bin: bin) == "🔕 2 need you\n")  // still counted, and says why it's quiet
        #expect(notified().count == before)                                   // no banners
        #expect(try await hd.run("./mute.sh all off", bin: bin).contains("back on"))
        #expect(try await hd.run("./badge.sh", bin: bin) == "2 need you\n")
        #expect(try await hd.run("./agents.sh", bin: bin).contains("Mute All for 1 Hour"))
    }

    /// quiet = "22-8": no banners in those hours (and no pile of them after), the badge says 🔕.
    @Test func herdrQuietHours() async throws {
        let probe = try install("herdr", settings: ["app": ""])
        defer { try? FileManager.default.removeItem(at: probe.dir) }
        let bin = probe.dir.appendingPathComponent("bin")
        try script(bin, "herdr", """
            #!/bin/sh
            d=$(dirname "$0")
            if [ "$2" = read ]; then printf 'Run tests?\\n  1. Yes\\n'; else cat "$d/agents.json"; fi
            """)
        try script(bin, "terminal-notifier", "#!/bin/sh\necho \"$4\" >> \"$(dirname \"$0\")/notified\"\n")
        func waiting(_ panes: [String]) throws {
            let agents = panes.map { #"{"pane_id":"\#($0)","name":"claude","agent_status":"blocked","state_change_seq":1}"# }
            try #"{"result":{"agents":[\#(agents.joined(separator: ","))]}}"#
                .write(to: bin.appendingPathComponent("agents.json"), atomically: true, encoding: .utf8)
        }
        func notified() -> Int {
            ((try? String(contentsOf: bin.appendingPathComponent("notified"), encoding: .utf8)) ?? "").split(separator: "\n").count
        }
        let hour = try #require(Int(try await probe.run("date +%H", bin: bin).trimmingCharacters(in: .whitespacesAndNewlines)))
        let next = (hour + 1) % 24
        // "now-next" is quiet; "next-now" wraps round the clock and leaves out only this hour; "", "8", "25-3": never quiet.
        for (setting, quiet) in [("\(hour)-\(next == 0 ? 24 : next)", true), ("\(next)-\(hour)", false),
                                 ("", false), ("8", false), ("25-3", false), ("7-7", false)] {
            let hd = try install("herdr", settings: ["app": "", "quiet": setting])
            defer { try? FileManager.default.removeItem(at: hd.dir) }
            let seen = try await hd.run(#"printf %s "${TMPDIR:-/tmp}/euclid-herdr-notified-$(printf %s "$PWD" | cksum | cut -d ' ' -f 1)""#, bin: bin)
            defer { try? FileManager.default.removeItem(atPath: seen) }
            try waiting([])
            _ = try await hd.run("./badge.sh", bin: bin)                     // takes note
            try waiting(["w1:p1"])
            let before = notified()
            let badge = try await hd.run("./badge.sh", bin: bin)
            #expect(badge == (quiet ? "🔕 1 needs you\n" : "1 needs you\n"), "quiet = \(setting)")
            #expect(notified() == before + (quiet ? 0 : 1), "quiet = \(setting)")
            _ = try await hd.run("./badge.sh", bin: bin)
            #expect(notified() == before + (quiet ? 0 : 1), "no catch-up pile: quiet = \(setting)")
        }

        // When quiet hours end: one summary banner for everyone still waiting, then back to normal.
        var night = try install("herdr", settings: ["app": "", "quiet": "\(hour)-\(next == 0 ? 24 : next)"]).plugin
        let dir = URL(fileURLWithPath: night.directory).deletingLastPathComponent().deletingLastPathComponent()
        defer { try? FileManager.default.removeItem(at: dir) }
        let asleep = Installed(dir: dir, plugin: night)
        night.settings["quiet"] = ""
        let awake = Installed(dir: dir, plugin: night)
        var files: [String] = []
        for kind in ["notified", "quiet", "since"] {
            files.append(try await asleep.run(#"printf %s "${TMPDIR:-/tmp}/euclid-herdr-\#(kind)-$(printf %s "$PWD" | cksum | cut -d ' ' -f 1)""#, bin: bin))
        }
        defer { for f in files { try? FileManager.default.removeItem(atPath: f) } }
        try waiting(["w1:p1", "w1:p2"])
        _ = try await asleep.run("./badge.sh", bin: bin)
        _ = try await asleep.run("./badge.sh", bin: bin)
        let before = notified()
        _ = try await awake.run("./badge.sh", bin: bin)
        let lines = ((try? String(contentsOf: bin.appendingPathComponent("notified"), encoding: .utf8)) ?? "").split(separator: "\n")
        #expect(notified() == before + 1 && lines.last == "2 agents waited on you during quiet hours")
        _ = try await awake.run("./badge.sh", bin: bin)
        #expect(notified() == before + 1)                                      // once
    }

    /// Answer… marks the choice you sent last time the agent asked this same question.
    @Test func herdrRemembersYourLastAnswer() async throws {
        let hd = try install("herdr", settings: ["app": "", "notify": "false"])
        defer { try? FileManager.default.removeItem(at: hd.dir) }
        let bin = hd.dir.appendingPathComponent("bin")
        try script(bin, "herdr", """
            #!/bin/sh
            d=$(dirname "$0")
            case "$1 $2" in
              "agent read") cat "$d/screen" ;;
              "agent prompt") echo "$4" >> "$d/sent" ;;
            esac
            exit 0
            """)
        let answers = try await hd.run(#"printf %s "${TMPDIR:-/tmp}/euclid-herdr-answers-$(printf %s "$PWD" | cksum | cut -d ' ' -f 1)""#, bin: bin)
        defer { try? FileManager.default.removeItem(atPath: answers) }
        func screen(_ question: String) throws {
            try "│ \(question) │\n❯ 1. Yes\n  2. Yes, and don't ask again\n  3. No\n".write(to: bin.appendingPathComponent("screen"), atomically: true, encoding: .utf8)
        }
        func subtitles() async throws -> [String?] {
            try #require(PluginResult.parse(Data(try await hd.run("./answers.sh w1:p1", bin: bin).utf8)).view).items.prefix(3).map(\.subtitle)
        }

        try screen("Do you want to make this edit to app.ts?")
        var rows = try #require(PluginResult.parse(Data(try await hd.run("./answers.sh w1:p1", bin: bin).utf8)).view).items
        #expect(try await subtitles() == ["Sends 1", "Sends 2", "Sends 3"])      // never answered: no mark
        _ = try await hd.activate(rows[1], bin: bin)                          // "2. Yes, and don't ask again"
        #expect(try await subtitles() == ["Sends 1", "Sends 2 · your last answer", "Sends 3"])

        rows = try #require(PluginResult.parse(Data(try await hd.run("./answers.sh w1:p1", bin: bin).utf8)).view).items
        let typed = try #require(rows.first { $0.title == "Type a reply…" })
        _ = try await hd.activate(typed, arguments: ["use the other file"], bin: bin) // typed text isn't a choice: not kept
        #expect(try await subtitles() == ["Sends 1", "Sends 2 · your last answer", "Sends 3"])

        try screen("Run the migration?")                                      // another question: nothing marked
        #expect(try await subtitles() == ["Sends 1", "Sends 2", "Sends 3"])
        _ = try await hd.activate(rows[0], bin: bin)                          // answers 1 to this one
        #expect(try await subtitles() == ["Sends 1 · your last answer", "Sends 2", "Sends 3"])
        try screen("Do you want to make this edit to app.ts?")                // the first keeps its own
        #expect(try await subtitles() == ["Sends 1", "Sends 2 · your last answer", "Sends 3"])
        #expect(try String(contentsOf: bin.appendingPathComponent("sent"), encoding: .utf8) == "2\nuse the other file\n1\n")
    }

    /// Rex: agents from the status they report (OSC 7501, read with `rex block call … program_status`), the ones
    /// that need you first; blocks that report nothing are plain shells and stay out. Output shapes are from Rex's CLI
    /// reference and community plugins, not yet checked against a real Rex.
    @Test func rexAgentsNeedYouFirst() async throws {
        let rx = try install("rex", settings: ["app": ""])
        defer { try? FileManager.default.removeItem(at: rx.dir) }
        let bin = rx.dir.appendingPathComponent("bin")
        try script(bin, "rex", """
            #!/bin/sh
            d=$(dirname "$0")
            case "$1 $2" in
              "block ls") cat "$d/blocks.json" ;;
              "block call") for a; do b=$p; p=$a; done; [ "$a" = program_status ] && cat "$d/status-$b.json" 2>/dev/null ;;
              focus*) shift; printf '%s\\n' "$@" > "$d/focused" ;;
              *) exit 9 ;;
            esac
            """)
        func put(_ name: String, _ text: String) throws {
            try text.write(to: bin.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
        try put("blocks.json", #"""
            {"blocks":[{"block_id":"a1f3","label":"api","session_id":"work"},{"block_id":"b2c4","label":"","session_id":"work"},
                       {"block_id":"c3d5","label":"zsh","session_id":"work"},{"block_id":"d4e6","label":"docs","session_id":"side"},
                       {"block_id":"$(touch /tmp/rexpwn)","label":"evil"}]}
            """#)
        try put("status-a1f3.json", #"{"records":[{"id":"build/test","state":"working"},{"id":"claude","state":"working","app":"claude","msg":"Editing app.ts"}]}"#)
        try put("status-b2c4.json", #"{"records":[{"state":"blocked","kind":"permission","app":"codex","effective_app":"codex","msg":"Run\tnpm test?"}]}"#)
        try put("status-c3d5.json", #"{"records":[]}"#)
        try put("status-d4e6.json", #"{"records":[{"state":"done","app":"claude"}]}"#)

        let rows = try await rx.run("./items.sh", bin: bin).split(separator: "\n")
            .compactMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
        #expect(rows.map { $0["title"] as? String } == ["codex", "docs", "api"])  // needs you, done, working; no plain shell
        #expect(rows[0]["subtitle"] as? String == "needs you · asks permission · Run npm test?")
        #expect(rows[0]["run"] as? String == "./focus.sh b2c4 work")
        #expect(rows[0]["suggest"] as? Bool == true && rows[2]["suggest"] as? Bool == false)
        #expect(rows[2]["subtitle"] as? String == "working · Editing app.ts")  // the agent's own record, not a sub-task's
        #expect(!FileManager.default.fileExists(atPath: "/tmp/rexpwn"))

        #expect(try await rx.run("./badge.sh", bin: bin) == "1 needs you · 1 working · 1 done\n")
        _ = try await rx.run("./focus.sh next", bin: bin)
        #expect(try String(contentsOf: bin.appendingPathComponent("focused"), encoding: .utf8) == "-s\nwork\nb2c4\n")
        _ = try await rx.run("./focus.sh d4e6 side", bin: bin)
        #expect(try String(contentsOf: bin.appendingPathComponent("focused"), encoding: .utf8) == "-s\nside\nd4e6\n")
        await #expect(throws: PluginRunner.Failure.self) { _ = try await rx.run("./focus.sh '$(id)'", bin: bin) }

        // Rex not running: the badge hides, search shows nothing.
        try script(bin, "rex", "#!/bin/sh\necho 'server unreachable' >&2; exit 4\n")
        #expect(try await rx.run("./badge.sh", bin: bin) == "")
    }

    /// docs/herdr.md stays true: it names every setting and every ⌘K action the plugin has.
    @Test func herdrHowToCoversTheRealPlugin() throws {
        let root = #filePath.components(separatedBy: "/Tests/")[0]
        let doc = try String(contentsOfFile: root + "/docs/herdr.md", encoding: .utf8)
        let files = try #require(PluginGuide.examples["herdr"])
        let manifest = try #require(files.first { $0.name == "plugin.toml" }).text
        let settings = manifest.components(separatedBy: "[settings]")[1].split(separator: "\n")
            .compactMap { $0.split(separator: "=").first.map { $0.trimmingCharacters(in: .whitespaces) } }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
        #expect(settings == ["app", "notify", "nudge", "mute", "quiet", "sound"])
        for key in settings { #expect(doc.contains("\n\(key) "), "docs/herdr.md doesn't show the \(key) setting") }
        let lib = try #require(files.first { $0.name == "lib.sh" }).text
        let actions = lib.matches(of: /title: "([^"]+)", (run|copy):/).map { String($0.1) }
        #expect(actions.count == 7)             // + "Mute for <mute> Min", built from the setting
        for title in actions { #expect(doc.contains("| \(title) |"), "docs/herdr.md doesn't list ⌘K \(title)") }
        let readme = try String(contentsOfFile: root + "/README.md", encoding: .utf8)
        #expect(readme.contains("](docs/herdr.md)"))
    }

    /// The page's config example is real: Euclid loads it without a warning, and the scripts get what it says.
    @Test func herdrHowToConfigExampleLoads() throws {
        let root = #filePath.components(separatedBy: "/Tests/")[0]
        let doc = try String(contentsOfFile: root + "/docs/herdr.md", encoding: .utf8)
        let toml = try #require(doc.components(separatedBy: "```toml\n").dropFirst().first?.components(separatedBy: "```").first)
        let loaded = try ConfigLoader.parse(toml)
        #expect(loaded.issues.isEmpty, "\(loaded.issues)")
        #expect(loaded.config.pluginSettings["herdr"] == ["app": "Ghostty", "notify": "true", "nudge": "10", "mute": "30", "quiet": "22-8",
                                                               "sound": "claude=Glass, codex=Ping, *=Pop"])
        // Every other example on the page loads too, and its actions call herdr-run the way it takes them.
        for block in doc.components(separatedBy: "```toml\n").dropFirst().dropFirst() {
            let example = try ConfigLoader.parse(try #require(block.components(separatedBy: "```").first))
            #expect(example.issues.isEmpty, "\(example.issues)")
            #expect(example.config.actions.count == 2)
            for action in example.config.actions {
                let words = action.run.split(separator: " ")
                #expect(words.first == "herdr-run" && ["tab", "split", "split-down"].contains(String(words[1])), "\(action.run)")
                #expect(DefaultScripts.herdrRun.contains("herdr-run \(words[1])"))
            }
        }
    }

    /// The `handoff` mod: ⇧⌘A hands the selected result to the agent CLI, in its folder, as text only.
    @Test func handoffGivesTheAgentTheResult() async throws {
        let ho = try install("handoff", settings: ["terminal": #"printf %s\n"#]) // the "terminal" prints what it would run
        defer { try? FileManager.default.removeItem(at: ho.dir) }
        let key = try #require(ho.plugin.keys.first)
        #expect(key.name == "Hand off to agent")
        let bin = ho.dir.appendingPathComponent("bin")
        try script(bin, "claude", "#!/bin/sh\nexit 0\n")
        let home = ProcessInfo.processInfo.environment["HOME"] ?? ""
        func handoff(_ item: [String: String], with mod: Installed? = nil) async throws -> [String] {
            try await (mod ?? ho).run(key.run, env: item, bin: bin).components(separatedBy: "\n")
        }

        // A PR: the agent starts in your home folder and is told the title, details, link and text.
        let pr = try await handoff(["EUCLID_ITEM_KIND": "github", "EUCLID_ITEM_TITLE": "Fix login on Safari",
                                    "EUCLID_ITEM_SUBTITLE": "acme/web · #412", "EUCLID_ITEM_URL": "https://github.com/acme/web/pull/412",
                                    "EUCLID_ITEM_TEXT": "Reviewers: $(whoami)"])
        #expect(Array(pr.prefix(2)) == ["sh", "-c"])
        #expect(Array(pr[3...5]) == ["sh", home, "claude"])
        let prompt = pr[6...].joined(separator: "\n")
        #expect(prompt.hasPrefix("Here is something I'm looking at in my launcher."))
        #expect(prompt.contains("\nKind: github\nTitle: Fix login on Safari\nDetails: acme/web · #412\nLink: https://github.com/acme/web/pull/412\n"))
        #expect(prompt.contains("\nReviewers: $(whoami)")) // passed as text, never run

        // A project starts in its own folder; a file in the folder it's in.
        let project = try await handoff(["EUCLID_ITEM_KIND": "project", "EUCLID_ITEM_TITLE": "plugin", "EUCLID_ITEM_PATH": ho.dir.path])
        #expect(project[4] == ho.dir.path)
        let file = try await handoff(["EUCLID_ITEM_KIND": "file", "EUCLID_ITEM_TITLE": "handoff.sh",
                                      "EUCLID_ITEM_PATH": ho.dir.appendingPathComponent("plugins/handoff/handoff.sh").path])
        #expect(file[4] == ho.dir.appendingPathComponent("plugins/handoff").path)

        // gemini wants -i for a chat; anything else is refused rather than run.
        try script(bin, "gemini", "#!/bin/sh\nexit 0\n")
        let gemini = try install("handoff", settings: ["terminal": #"printf %s\n"#, "cli": "gemini"])
        let other = try install("handoff", settings: ["terminal": #"printf %s\n"#, "cli": "rm -rf"])
        defer { for m in [gemini, other] { try? FileManager.default.removeItem(at: m.dir) } }
        let gem = try await handoff(["EUCLID_ITEM_TITLE": "x"], with: gemini)
        #expect(Array(gem[5...6]) == ["gemini", "-i"])
        await #expect(throws: PluginRunner.Failure.self) { _ = try await handoff(["EUCLID_ITEM_TITLE": "x"], with: other) }
        await #expect(throws: PluginRunner.Failure.self) { _ = try await handoff([:]) } // nothing selected
    }

    /// Hand-off and session resume open in a herdr tab while herdr is running, so the herdr plugin
    /// (badge, notifications, "needs you") sees the agent; otherwise the next terminal down.
    @Test func agentsOpenInHerdrWhenItsRunning() async throws {
        let ho = try install("handoff")
        defer { try? FileManager.default.removeItem(at: ho.dir) }
        let key = try #require(ho.plugin.keys.first)
        let bin = ho.dir.appendingPathComponent("bin")
        try script(bin, "claude", "#!/bin/sh\nexit 0\n")
        try script(bin, "herdr-run", "#!/bin/sh\nprintf '%s\\n' \"$@\" > \"$(dirname \"$0\")/herdr-run.args\"\necho \"$HERDR_RUN_LABEL\" > \"$(dirname \"$0\")/herdr-run.label\"\n")
        let args = bin.appendingPathComponent("herdr-run.args")

        try script(bin, "herdr", "#!/bin/sh\n[ \"$1 $2\" = 'workspace list' ] && exit 0\nexit 1\n") // running
        _ = try await ho.run(key.run, env: ["EUCLID_ITEM_TITLE": "Fix login"], bin: bin)
        let sent = try String(contentsOf: args, encoding: .utf8).split(separator: "\n").map(String.init)
        #expect(Array(sent.prefix(3)) == ["tab", "sh", "-c"])
        #expect(sent.contains("claude"))
        #expect(try String(contentsOf: bin.appendingPathComponent("herdr-run.label"), encoding: .utf8) == "Fix login\n") // not "sh"

        try FileManager.default.removeItem(at: args)
        try script(bin, "herdr", "#!/bin/sh\necho 'no herdr server' >&2\nexit 1\n") // installed, not running
        _ = try? await ho.run(key.run, env: ["EUCLID_ITEM_TITLE": "Fix login"], bin: bin) // Ghostty or Terminal, not here
        #expect(!FileManager.default.fileExists(atPath: args.path))

        // A terminal you chose always wins.
        let chosen = try install("handoff", settings: ["terminal": #"printf %s\n"#])
        defer { try? FileManager.default.removeItem(at: chosen.dir) }
        try script(bin, "herdr", "#!/bin/sh\nexit 0\n")
        let out = try await chosen.run(key.run, env: ["EUCLID_ITEM_TITLE": "Fix login"], bin: bin)
        #expect(out.hasPrefix("sh\n-c\n") && !FileManager.default.fileExists(atPath: args.path))
    }

    /// The `claude-sessions` example over a fake ~/.claude: titled rows, newest first, ↵ resumes in its folder.
    @Test(.enabled(if: FileManager.default.isExecutableFile(atPath: "/usr/bin/jq")))
    func claudeSessionsListAndResume() async throws {
        let cs = try install("claude-sessions")
        defer { try? FileManager.default.removeItem(at: cs.dir) }
        let home = cs.dir.appendingPathComponent("claude")
        let project = home.appendingPathComponent("projects/-code-api")
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        let older = "11111111-aaaa-bbbb-cccc-000000000001", newer = "22222222-aaaa-bbbb-cccc-000000000002"
        try """
            {"type":"user","cwd":"\(cs.dir.path)","gitBranch":"main","message":{"role":"user","content":"fix the login bug"}}
            {"type":"ai-title","aiTitle":"Fix login on Safari"}
            {"type":"user","message":{"content":"a line that mentions \\"type\\":\\"ai-title\\" in passing"}}
            """.write(to: project.appendingPathComponent("\(older).jsonl"), atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-7200)],
                                              ofItemAtPath: project.appendingPathComponent("\(older).jsonl").path)
        try """
            {"type":"user","cwd":"/no/such/folder","gitBranch":"HEAD","message":{"content":[]}}
            {"type":"last-prompt","lastPrompt":"why is   CI red"}
            """.write(to: project.appendingPathComponent("\(newer).jsonl"), atomically: true, encoding: .utf8)
        try "not a session".write(to: project.appendingPathComponent("notes.jsonl"), atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(60)], // newest file, not a session
                                              ofItemAtPath: project.appendingPathComponent("notes.jsonl").path)

        let env = ["CLAUDE_CONFIG_DIR": home.path]
        let rows = PluginOutput.parse(Data(try await cs.run("./items.sh", env: env).utf8)).items
        #expect(rows.map(\.title) == ["why is CI red", "Fix login on Safari"]) // newest first; no title → last prompt
        #expect(rows.map(\.id) == ["claude:\(newer)", "claude:\(older)"])
        #expect(rows[0].subtitle == "/no/such/folder · active now")          // HEAD isn't a branch
        #expect(rows.map(\.icon) == ["⚡", "sparkles"])                        // written to just now
        #expect(rows.map(\.suggest) == [true, false])                         // only the newest, on the empty bar
        #expect(rows[1].subtitle?.hasSuffix(" · main · 2 h ago") == true)
        #expect(rows[1].run == "./resume.sh \(older)")
        #expect(rows[1].actions?.map(\.title) == ["Resume in Terminal", "Copy Session ID", "Open Folder"])

        // ↵ hands the terminal the folder and id as arguments.
        let bin = cs.dir.appendingPathComponent("bin")
        try script(bin, "term", "#!/bin/sh\nprintf '%s\\n' \"$@\" > \"$(dirname \"$0\")/args\"\n")
        let resume = try install("claude-sessions", settings: ["terminal": bin.appendingPathComponent("term").path])
        defer { try? FileManager.default.removeItem(at: resume.dir) }
        _ = try await resume.run("./resume.sh \(older)", env: env)
        let args = try String(contentsOf: bin.appendingPathComponent("args"), encoding: .utf8).split(separator: "\n").map(String.init)
        #expect(args.suffix(4) == ["sh", cs.dir.path, "claude", older])
        _ = try await resume.run("./resume.sh \(newer)", env: env)  // its folder is gone: home instead
        let args2 = try String(contentsOf: bin.appendingPathComponent("args"), encoding: .utf8).split(separator: "\n").map(String.init)
        #expect(args2.suffix(3).first == ProcessInfo.processInfo.environment["HOME"])
        // Ids go into commands, so only UUID characters are accepted.
        await #expect(throws: PluginRunner.Failure.self) { _ = try await resume.run("./resume.sh 'a;b'", env: env) }
        await #expect(throws: PluginRunner.Failure.self) { _ = try await resume.run("./resume.sh 0000", env: env) }
    }

    /// An "active now" session already running in a herdr pane: ↵ jumps there instead of a second copy.
    @Test(.enabled(if: FileManager.default.isExecutableFile(atPath: "/usr/bin/jq")))
    func activeSessionJumpsToItsHerdrPane() async throws {
        let cs = try install("claude-sessions")
        defer { try? FileManager.default.removeItem(at: cs.dir) }
        let home = cs.dir.appendingPathComponent("claude")
        let project = home.appendingPathComponent("projects/-code-api")
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        let id = "33333333-aaaa-bbbb-cccc-000000000003"
        let session = project.appendingPathComponent("\(id).jsonl")
        try #"{"type":"user","cwd":"\#(cs.dir.path)"}"#.write(to: session, atomically: true, encoding: .utf8)
        let bin = cs.dir.appendingPathComponent("bin")
        try script(bin, "claude", "#!/bin/sh\nexit 0\n")
        try script(bin, "herdr-run", "#!/bin/sh\necho \"$@\" >> \"$(dirname \"$0\")/herdr-run.calls\"\n")
        func herdr(_ agents: String) throws {
            try script(bin, "herdr", """
                #!/bin/sh
                echo "$*" >> "$(dirname "$0")/herdr.calls"
                case "$1 $2" in
                  "agent list") echo '{"result":{"agents":[\(agents)]}}' ;;
                  *) exit 0 ;;
                esac
                """)
        }
        func calls(_ name: String) -> String {
            (try? String(contentsOf: bin.appendingPathComponent(name), encoding: .utf8)) ?? ""
        }
        let env = ["CLAUDE_CONFIG_DIR": home.path]
        let here = #"{"pane_id":"w1:p3","name":"claude","foreground_cwd":"\#(cs.dir.path)"}"#

        // Running in herdr, in its folder: focus that pane, no new tab.
        try herdr(here + #",{"pane_id":"w1:p4","name":"claude","foreground_cwd":"/elsewhere"}"#)
        let jumped = PluginResult.parse(Data(try await cs.run("./resume.sh \(id)", env: env, bin: bin).utf8))
        #expect(jumped.effects.first?.notice == "Already open in herdr: jumped to it")
        #expect(calls("herdr.calls").contains("agent focus w1:p3"))
        #expect(calls("herdr-run.calls").isEmpty)

        // Two claude agents in that folder: can't tell which, so resume as before.
        try FileManager.default.removeItem(at: bin.appendingPathComponent("herdr.calls"))
        try herdr(here + #",{"pane_id":"w2:p1","name":"claude","foreground_cwd":"\#(cs.dir.path)"}"#)
        _ = try await cs.run("./resume.sh \(id)", env: env, bin: bin)
        #expect(!calls("herdr.calls").contains("agent focus"))
        #expect(calls("herdr-run.calls").hasPrefix("tab sh -c"))

        // herdr knows the session itself (agent_session): exact, so even an old session jumps, in any folder.
        try FileManager.default.removeItem(at: bin.appendingPathComponent("herdr.calls"))
        try herdr(#"{"pane_id":"w9:p9","agent":"claude","foreground_cwd":"/elsewhere","agent_session":{"source":"claude","agent":"claude","kind":"id","value":"\#(id)"}}"#)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-86400)], ofItemAtPath: session.path)
        _ = try await cs.run("./resume.sh \(id)", env: env, bin: bin)
        #expect(calls("herdr.calls").contains("agent focus w9:p9"))

        // Not written to lately: resume, even with a matching pane.
        try FileManager.default.removeItem(at: bin.appendingPathComponent("herdr.calls"))
        try herdr(here)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-600)], ofItemAtPath: session.path)
        _ = try await cs.run("./resume.sh \(id)", env: env, bin: bin)
        #expect(!calls("herdr.calls").contains("agent focus"))
    }

    /// The `github` example against a fake `gh` that answers with canned JSON through the real `jq`.
    @Test(.enabled(if: FileManager.default.isExecutableFile(atPath: "/usr/bin/jq")))
    func githubActionsAndSearch() async throws {
        let gh = try install("github")
        defer { try? FileManager.default.removeItem(at: gh.dir) }
        let bin = gh.dir.appendingPathComponent("bin")
        try script(bin, "gh", #"""
            #!/bin/sh
            echo "$*" >> "$(dirname "$0")/calls"
            [ "$1" = search ] || exit 0
            while [ $# -gt 0 ]; do [ "$1" = --jq ] && filter=$2; [ "$1" = -- ] && words=$2; shift; done
            printf '[{"number":42,"title":"Fix login","url":"https://github.com/acme/web/pull/42","repository":{"nameWithOwner":"acme/web"},"isPullRequest":true,"state":"open"},{"number":7,"title":"Crash","url":"https://github.com/acme/web/issues/7","repository":{"nameWithOwner":"acme/web"},"isPullRequest":false,"state":"open"}]' |
              jq -r "$filter"
            """#)
        
        let rows = PluginOutput.parse(Data(try await gh.run("./items.sh", bin: bin).utf8)).items
        #expect(rows.first?.run == "./search.sh open")
        let pr = try #require(rows.dropFirst().first)
        #expect(pr.actions?.map(\.title) == ["Copy URL", "Approve", "Comment…"])
        #expect(pr.actions?[1].run == "./search.sh approve 'https://github.com/acme/web/pull/42'")
        #expect(pr.actions?[2].fields.count == 1)

        let opened = try await gh.activate(try #require(rows.first), bin: bin)
        let view = try #require(opened.view)
        #expect(view.search == "./search.sh rows")
        #expect(view.items.map(\.title) == ["Fix login", "Crash"])
        #expect(view.items.last?.actions?.map(\.title) == ["Copy URL", "Comment…"]) // no Approve on an issue

        // What the view runs as you type: `./search.sh rows "$@"`, rows only.
        let found = PluginResult.parse(Data(try await gh.run("./search.sh rows", arguments: ["login bug"], bin: bin).utf8), rows: true)
        #expect(found.view?.items.count == 2)
        let calls = try String(contentsOf: bin.appendingPathComponent("calls"), encoding: .utf8)
        #expect(calls.contains("-- login bug"))
        #expect(calls.contains("-- involves:@me is:open")) // before you type

        // An action with an argument: the comment is passed as text.
        let comment = try #require(pr.actions?[2])
        let done = try await gh.activate(comment, arguments: ["LGTM $(whoami)"], bin: bin)
        #expect(done.effects.first?.notice == "Commented")
        let after = try String(contentsOf: bin.appendingPathComponent("calls"), encoding: .utf8)
        #expect(after.contains("issue comment https://github.com/acme/web/pull/42 --body LGTM $(whoami)"))
    }
}
