import Foundation
import EuclidCore

/// `euclid-bar --beta [on|off]`: see `BetaCommand`. The running app notices the save and switches feeds.
enum BetaCLI {
    static func run(_ args: [String]) -> Int32 {
        let paths = EuclidPaths()
        guard let text = try? String(contentsOf: paths.configFile, encoding: .utf8) else {
            FileHandle.standardError.write(Data("error: no \(paths.configFile.path) yet: open Euclid once first\n".utf8))
            return 1
        }
        let current = (try? ConfigLoader.parse(text, directory: paths.configDirectory))?.config.updates ?? UpdateSettings()
        let r = BetaCommand.run(args, configText: text, current: current)
        if let newText = r.newText {
            do { try newText.write(to: paths.configFile, atomically: false, encoding: .utf8) } catch {
                FileHandle.standardError.write(Data("error: couldn't write \(paths.configFile.path): \(error.localizedDescription)\n".utf8))
                return 1
            }
        }
        if r.status == 0 { print(r.output) } else { FileHandle.standardError.write(Data((r.output + "\n").utf8)) }
        return r.status
    }
}
