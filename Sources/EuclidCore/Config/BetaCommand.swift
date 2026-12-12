import Foundation

/// `euclid-bar --beta [on|off]` and the bar's "Join the Euclid Beta": the dev channel, a build of every change
/// merged to main, about daily. Joining edits `[updates] channel` in config.toml (and turns `check` on, since a
/// beta you never hear from isn't one); leaving keeps the build you have until the next stable release passes it.
public enum BetaCommand {
    public static let pitch = "Every change as it lands, about daily, before everyone else"

    public static func run(_ args: [String], configText: String, current: UpdateSettings) -> ThemeCommand.Result {
        let on = current.channel == .dev
        guard let arg = args.first else {
            let state = on ? "on: you get every build of main (the dev channel)" : "off: you get stable releases"
            return .init(output: "beta: \(state)\n\neuclid-bar --beta on|off switches; \(pitch.lowercased()).",
                         newText: nil, status: 0)
        }
        let join: Bool
        switch arg.lowercased() {
        case "on", "join", "yes", "true": join = true
        case "off", "leave", "no", "false": join = false
        default: return .init(output: "error: euclid-bar --beta on|off (got '\(arg)')", newText: nil, status: 64)
        }
        guard join != on || (join && !current.check) else {
            return .init(output: "beta: \(on ? "on" : "off") (already)", newText: nil, status: 0)
        }
        let channel: UpdateSettings.Channel = join ? .dev : .stable
        var text: String? = configText
        if join && !current.check { text = text.flatMap { ConfigEditor.set("check", to: true, in: "updates", text: $0) } }
        text = text.flatMap { ConfigEditor.set("channel", to: channel.rawValue, in: "updates", text: $0) }
        guard let text else {
            return .init(output: "error: couldn't change config.toml safely; set [updates] channel = \"\(channel.rawValue)\" by hand",
                         newText: nil, status: 1)
        }
        let said = join
            ? "beta: on. The next build arrives within the hour; What's New in Euclid shows what changed."
            : "beta: off. You keep this build until the next stable release passes it."
        return .init(output: said, newText: text, status: 0)
    }
}
