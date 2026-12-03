import Foundation
import Testing
@testable import EuclidCore

/// The README's ```toml examples are real: people paste them, so each one loads without a warning.
struct ReadmeExamplesTests {
    static let readme: String = {
        let root = #filePath.components(separatedBy: "/Tests/")[0]
        return (try? String(contentsOfFile: root + "/README.md", encoding: .utf8)) ?? ""
    }()

    static var blocks: [String] {
        readme.components(separatedBy: "```toml\n").dropFirst().compactMap { $0.components(separatedBy: "```").first }
    }

    @Test func everyConfigExampleLoadsCleanly() throws {
        #expect(Self.blocks.count >= 10)
        var checked = 0
        for (i, raw) in Self.blocks.enumerated() {
            // Indented under a numbered step: the TOML is the same without the indent.
            let block = raw.split(separator: "\n", omittingEmptySubsequences: false)
                .map { $0.hasPrefix("   ") ? String($0.dropFirst(3)) : String($0) }.joined(separator: "\n")
            let first = block.split(separator: "\n").first.map(String.init) ?? ""
            if first.contains("/plugin.toml") {                      // a plugin's own manifest
                var issues: [ConfigIssue] = []
                #expect(PluginLoader.parse(block, id: "example", directory: "/x", &issues) != nil, "README toml #\(i)")
                #expect(issues.isEmpty, "README toml #\(i): \(issues)")
            } else if first.contains("/themes/") || first.contains("Codex") {
                continue                                             // a theme file; another app's config
            } else {
                // include = [...] points at files that only exist on the reader's Mac.
                do {
                    let loaded = try ConfigLoader.parse(block, fileExists: { _ in true }, readFile: { _ in "" })
                    #expect(loaded.issues.isEmpty, "README toml #\(i) (\(first)): \(loaded.issues)")
                } catch {
                    Issue.record("README toml #\(i) (\(first)) doesn't load: \(error)")
                }
            }
            checked += 1
        }
        #expect(checked >= 8)
    }
}
