# AGENTS.md

This file provides guidance to AI coding assistants and agents when working with code in this repository.

## Project Overview

Typora Plugin is an extensible plugin system for the Typora Markdown editor. It injects into Typora's Electron-based runtime (via `window.html`) and provides 50+ plugins. The project is pure JavaScript (no TypeScript), requires Typora >= 0.9.98, and supports Windows and Linux.

**Compatibility Target:**

Because this project must support Typora 0.9.98, any code injected into the Typora runtime must be compatible with its underlying legacy Electron version. The minimum supported environment limits are:

- **Chrome**: 83.0.4103.122
- **Node.js**: 12.14.1

## Commands

All commands run from the `develop/` directory. Requires Node.js >= 22.

```bash
cd develop
npm install          # Install dev dependencies

# Testing (uses Node.js built-in test runner: node:test + node:assert)
npm test                                    # Run all tests
node --require ../plugin/global/core/polyfill.js --test test/utils.test.js   # Run single test file

# Building vendored dependencies (esbuild bundles NPM packages into plugin/global/core/lib/)
npm run build:all                           # Build all vendors
npm run build:single                        # Build a single vendor (edit arg in package.json, e.g. "katex")
npm run build:download                      # Build download-type vendors (js-yaml, markdown-it, etc.)

# Development (requires TYPORA_PATH set in develop/.env)
npm run dev                                 # Development mode
npm run sync                                # Watch plugin/ for changes, sync to Typora install dir
npm run serve                               # Sync + auto-restart Typora via JSON-RPC
npm run rpc                                 # JSON-RPC connection to running Typora

# macOS port
npm run build:macos                         # Build plugin/macos/entry.bundle.js
npm run test:macos                          # Run macOS helper/runtime tests
```

## macOS Port Development Notes

The active macOS fork workspace is `/Users/cat/Documents/typora_plugin`. Do not continue feature work in the old nested workspace at `/Users/cat/Documents/typora-plugin/typora_plugin/typora_plugin`; treat it as a read-only reference unless a migration task explicitly asks for it.

Keep upstream plugin sources as close to `obgnail/typora_plugin` as possible. macOS-only behavior should live in the macOS compatibility layer first: `plugin/macos/adapters/`, `plugin/macos/shared-shims.js`, `plugin/macos/helper/server.js`, or `develop/build/macos-bundle.mjs`. Avoid editing ordinary plugin entry files for WebKit/macOS quirks when an adapter or shim can carry the difference.

Migration pitfall: adapter JavaScript is not the whole macOS change. Some adapters only set body classes, CSS variables, or inline hooks, while the actual visual correction lives in companion styles under `plugin/global/styles/` or component stylesheet loading under `plugin/global/core/components/`. If the JS adapter is migrated without those style changes, the logs can still show that the adapter loaded, but UI placement will stay wrong. The observed example was `window_tab` and `markdownlint`: the tab adapter set `body.plugin-window-tab-macos` and CSS variables, and the markdownlint adapter adjusted panel behavior, but the new fork initially missed the macOS-specific rules in `window_tab.css` and `markdownlint.css`, so tabs and syntax hint markers used upstream positioning.

`plugin/macos/entry.bundle.js` is generated output and is intentionally ignored by git. Rebuild it with `cd develop && npm run build:macos`; do not hand-edit it.

After macOS runtime or adapter changes, use the local verification loop:

```bash
cd /Users/cat/Documents/typora_plugin/develop
npm run build:macos
npm run test:macos
npm test
cd ..
./install_macos.sh
```

The installer copies `plugin/` into `~/Library/Application Support/abnerworks.Typora/plugins/typora_plugin/`, writes a random helper port/token to `plugin/macos/helper/connection.json`, loads the user LaunchAgent `io.github.obgnail.typora-plugin-helper`, and injects the macOS loader into Typora's `TypeMark` page. Restart Typora after installing so the WebKit page loads the new bundle.

For runtime checks, prefer concrete system evidence:

```bash
launchctl print gui/$(id -u)/io.github.obgnail.typora-plugin-helper
lsof -nP -iTCP -sTCP:LISTEN | grep typora-plugin-helper
```

## Architecture

### Entry Point Flow

1. `plugin/index.js` -- loaded by modified `window.html`, requires `plugin/global/core/index.js`
2. `plugin/global/core/index.js` -- `entry()` function: checks Typora version, reads TOML settings, sets up globals (`BasePlugin`, `BaseCustomPlugin`), initializes i18n, loads all plugins via mixin chain, publishes `allPluginsHadInjected` event

### Core Framework (`plugin/global/core/`)

- **`plugin.js`** -- Defines `IPlugin` (base interface), `BasePlugin`, `BaseCustomPlugin` classes, and `LoadPlugins()` which drives the plugin lifecycle
- **`serviceContainer.js`** -- Singleton storing all plugin instances and settings; provides lookup APIs (`getBasePlugin()`, `tryGetPlugin()`)
- **`i18n.js`** -- i18n system supporting `en`, `zh-CN`, `zh-TW`; loads JSON locale files from `plugin/global/locales/`
- **`polyfill.js`** -- Polyfills for older Electron/Node (`Object.hasOwn`, `Promise.withResolvers`, etc.)

### Core Utilities (`plugin/global/core/utils/`)

- **`index.js`** -- Large utility class (~200+ static methods): DOM manipulation, file ops, path handling, HTML/CSS injection. Instantiates all mixins.
- **`eventHub.js`** -- Event bus with typed events (`fileOpened`, `fileEdited`, `outlineUpdated`, etc.). Uses MutationObserver and decorator hooks.
- **`hotkeyHub.js`** -- Global hotkey registration/dispatch. Normalizes key combos (Ctrl+Shift+Alt+Key).
- **`decorator.js`** -- AOP system. Wraps Typora's internal functions with before/after hooks, argument/result modification, call prevention. Supports decorator chaining with priorities.
- **`settings.js`** -- TOML settings reader (default + user), supports save/import/export, auto-save via Proxy.
- **`styleManager.js`** -- CSS loading with template variable substitution (`${config.value}`).
- **`thirdPartyDiagramParser.js`** -- Extended diagram framework with lazy-loading and export support.

### Plugin System

**Plugin Lifecycle** (in order): `prepare()` -> `style()` -> `html()` -> `hotkey()` -> `init()` -> `process()` -> `finalize()`

**Two plugin types:**

1. **Base Plugins** (in `plugin/`) -- Extend `BasePlugin`, implement `call(action, meta)`. Can be single-file (`plugin/{name}.js`) or directory-based (`plugin/{name}/index.js` with resources).
2. **Custom Plugins** (in `plugin/custom/plugins/`) -- Extend `BaseCustomPlugin`, implement `selector()`, `hint()`, `callback()`. Managed by the `custom` base plugin (`plugin/custom/index.js`). User-populated, empty by default.

### Settings System (`plugin/global/settings/`)

- `settings.default.toml` (~120KB) -- Default config for all base plugins. Each plugin has `[plugin_name]` section with `ENABLE`, `NAME`, and plugin-specific options.
- `settings.user.toml` -- User overrides
- `custom_plugin.default.toml` / `custom_plugin.user.toml` -- Same pattern for custom plugins
- Supports home directory override (`~/.config/typora_plugin/`) for persistence across updates

### Key Patterns

- **Service Container / DI**: `ServiceContainer` singleton holds all plugin instances, accessible via `utils.container`
- **AOP (Aspect-Oriented Programming)**: `decorator.js` wraps Typora internals without modifying source. Used by `eventHub`, `exportHelper`, and many plugins.
- **Mixin Architecture**: Core features (eventHub, hotkeyHub, styleManager, etc.) are mixins on the `utils` class, each with `process()` and optional `postprocess()` lifecycle methods
- **Vendored Dependencies**: All NPM dependencies are pre-bundled via esbuild into `plugin/global/core/lib/` -- no runtime `npm install` needed in `plugin/`
- **Event-Driven**: Rich event system for file operations, code block changes, sidebar toggling, etc.

## Code Style

- Pure JavaScript, no TypeScript
- UTF-8, 2-space indent, LF line endings (see `.editorconfig`)
- All UI strings go through the i18n system (locale files in `plugin/global/locales/`)
- When adding a new plugin: add a `[plugin_name]` section to `settings.default.toml` with at least `ENABLE` and `NAME` keys, add translations to all three locale JSON files, and optionally add a CSS file to `plugin/global/styles/`

## Debugging

- **Open DevTools**: To open Typora's Developer Tools for debugging or inspecting the DOM and console logs, use the following JS command:

  ```javascript
  JSBridge.invoke("window.toggleDevTools")
  ```

## Testing

- Framework: Node.js built-in `node:test` + `node:assert`
- Test files are in `develop/test/`
- Tests use JSDOM for DOM mocking (`develop/test/mocks/dom.mock.js`), proxyquire for module mocking (`utils.mock.js`), and fixture files for integration-style tests
- The polyfill (`plugin/global/core/polyfill.js`) must be loaded via `--require` before tests

## Build System

The build (`develop/build/index.cjs`) uses esbuild to bundle NPM dependencies into standalone files under `plugin/global/core/lib/` and individual plugin directories. Three vendor types:
- **download**: Fetch minified files from CDN/GitHub
- **bundle**: esbuild bundles NPM packages (options: `{ bundle: true, minify: true, platform: "node", target: "node12.14" }`)
- **dist**: Copy NPM package assets directly (e.g., katex fonts + CSS)

## CI/CD

- `TestOnCommit.yaml` -- Runs `npm ci && npm test` on push to `develop/**`, `plugin/**`, `.github/**` (Node 20.x and 24.x matrix)
- `PublishOnTag.yaml` -- On tag `X.Y.Z`, creates version.json, zips `plugin/`, publishes GitHub Release
