# Multaitask

A macOS app for running several AI-driven terminal sessions side by side, each
one paired with its own browser window, so you can juggle multiple agents
without losing track of which terminal goes with which tab.

## What it does

- **Multi-column terminal workspace.** Open any number of terminal columns in
  one window, resize them by dragging the dividers between them, and add or
  close columns on the fly.
- **Focus-aware layout.** The active column is highlighted; the rest are
  dimmed. A column that rings the bell while unfocused is flagged (amber tint
  + bell icon in its footer) so you notice it needs attention without it
  stealing focus.
- **Real browser docking, not an embedded webview.** Right-click a column to
  pair it with an actual Chrome or Edge window. When that column is focused,
  the app window shrinks and the real browser window is positioned and raised
  directly above it — no embedded browser, no z-order tricks.
- **Session persistence.** Each terminal's working directory and scrollback
  are saved and restored automatically across launches.
- **Shell integration out of the box.** Tracks each terminal's current
  directory (via OSC 7) without requiring any changes to your `~/.zshrc`.

## Requirements

- macOS 13+
- Xcode / Swift 5.9 toolchain (Swift Package Manager)

## Building and running

```sh
swift build
swift run
```

For a clean build:

```sh
swift package clean
swift build
```

## Dependencies

- [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm) — terminal
  emulation and rendering.
