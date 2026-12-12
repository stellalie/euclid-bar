# euclid-bar

AppKit macOS launcher. Building the app needs macOS; on Linux run `scripts/test-core-linux.sh`
(EuclidCore tests only). The real build gate is the Xcode Cloud check `EuclidCI | CI | Build - macOS`
(`XcodeCloud/`, see its README); the GitHub Actions macOS checks are the same tests when Actions runs.

## Shipping

- Merge your own pull request once its CI checks are green (Stella's standing approval, 2026-10-24).
  Each merge to `main` becomes a signed dev build, published by Xcode Cloud (`[updates] channel = "dev"`); see `docs/RELEASING.md`.
- Push a `v*` tag only when Stella asks for a release: it publishes a stable version to everyone.
  Cloud sessions can't push tags (the proxy refuses it), so when she asks, reply with a one-tap link she can open on her phone:
  `https://github.com/stellalie/euclid-bar/releases/new?tag=vX.Y.Z&target=<full sha of main>&title=Euclid%20X.Y.Z`.
  Don't ask her to run git commands.
