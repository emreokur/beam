<p align="center">
  <img src=".github/icon.svg" width="128" height="128" alt="Beam Icon" />
</p>

<h1 align="center">Beam</h1>

<p align="center">
  A fast, open-source Spotlight replacement for macOS built with Rust and SwiftUI.
</p>

---

Beam is a native macOS command palette and alternative to Spotlight, Alfred, and Raycast. Built with a static Rust engine (`beam-core`) and a SwiftUI/AppKit interface, it brings macOS 26 Liquid Glass styling, unified application and file search, live indexing status, clipboard history, window tiling, and inline calculations into a lightweight menu bar utility with no Dock icon.

<p align="center">
  <img src=".github/demo.gif" width="800" alt="Beam Liquid Glass Spotlight Replacement Demo" />
</p>

## Performance

Measured on Apple Silicon across 3 cold runs:

| Metric | Beam (Rust + Swift) |
| --- | --- |
| Cold launch to first window | 453 ms |
| Physical memory footprint | 55.1 MB |
| App bundle size | 6.8 MB |
| Unified search (5,000 files + 200 apps) | 0.097 ms avg (Rust SQLite WAL) |
| Inline math and unit evaluation | 1.1 us avg (Rust parser) |

## Install

Requirements: macOS 14+ (macOS 26+ for native Liquid Glass), Xcode Command Line Tools (`xcode-select --install`), and Rust (`brew install rust` or [rustup.rs](https://rustup.rs)).

One-command install into `/Applications/Beam.app`:

```bash
curl -fsSL https://raw.githubusercontent.com/emreokur/beam/main/scripts/install.sh | bash
```

Or build from a local clone:

```bash
git clone https://github.com/emreokur/beam.git
cd beam
./scripts/build-app.sh --install
```

## Architecture

- **Rust static library (`core/`)**: Handles FTS/fuzzy search, SQLite WAL file indexing, config/state persistence, math/unit/timezone evaluation, browser bookmark parsing, clipboard filtering, and emoji lookup over a C FFI bridge (`beam_core.h`).
- **SwiftUI + AppKit shell (`app/`)**: Uses `NSGlassEffectView` and `GlassEffectContainer` on macOS 26+, Accessibility APIs for window management, FSEvents for live app and folder watching, and runs as an accessory app (`LSUIElement`) from the macOS menu bar search icon.

## Features

- **Unified search**: Applications, System Settings panes, actions, custom scripts, browser bookmarks, and indexed local files in one list, with apps and settings ranked ahead of file matches.
- **Live folder indexing**: Watches configured folders with FSEvents and displays real-time indexing progress in Settings while building the SQLite index.
- **Built-in utilities**: Inline math calculator, unit and timezone converter, encrypted clipboard history (`⌘4`), emoji picker, persistent scratchpad, running process manager, Google Translate integration, 14-action window manager, and custom `.sh`/AppleScript scripts in `~/.config/beam/scripts`.

## Shortcuts

| Shortcut | Action |
| --- | --- |
| `⌥ Space` | Toggle Beam (configurable in Settings) |
| `⌘ 1` / `⌘ 2` / `⌘ 3` | Filter by Apps, Files, or Actions |
| `⌘ 4` | Open Clipboard History |
| `⇧ ⏎` | Reveal selected app or file in Finder |
| `⌘ ,` | Open Settings |
| `Esc` | Clear filter or close Beam |

## License

MIT License. See [LICENSE](LICENSE) for details.
