# Configuration

[Installation](installation.md) · [Features](features.md) · [Debugging](debugging.md) · [Troubleshooting](troubleshooting.md) · [README](../README.md)

All fields are optional. The values below are the defaults, with realistic examples
for the fields that default to `nil`/empty:

```lua
require("intellij-server").setup({
  -- Path to the intellij-server binary. Auto-detected if nil:
  -- :IntellijServerInstall download > binary vendored with the plugin
  server_path = "/opt/intellij-server/bin/intellij-server",

  -- File types that trigger the LSP
  filetypes = { "java", "kotlin" },

  -- Extra JVM options for the server process (default: nil).
  -- Appended after bin/intellij-server.vmoptions, so -Xmx wins over the
  -- 2 GB the server ships with — raise it if the server dies with
  -- OutOfMemoryError (see docs/troubleshooting.md)
  jvm_args = { "-Xmx8g" },

  -- JDK that runs the server process itself (default: nil). Resolution:
  -- this value > $JAVA_HOME > `java` on PATH > the bundled JBR.
  -- NOTE: this does NOT choose the JDK your project compiles/resolves
  -- against — that is the project SDK. See "Project JDK" below.
  java_home = "/Library/Java/JavaVirtualMachines/zulu-21.jdk/Contents/Home",

  -- The working directory is the project root; these only matter for files
  -- opened from outside it. See "Project root" below.
  root_markers = {
    "pom.xml", "build.gradle", "build.gradle.kts",
    "settings.gradle", "settings.gradle.kts",
    "WORKSPACE", "WORKSPACE.bazel", "BUILD", ".git",
  },

  -- Pin the root, bypassing cwd and detection (default: nil). Either a path or
  -- a function(bufnr) returning one; returning nil falls back to the default
  -- resolution, so you can pin just the projects that need it.
  root_dir = nil,

  -- Start automatically on matching filetypes (default: true)
  autostart = true,

  -- Callback after the client attaches to a buffer (default: nil)
  on_attach = function(client, bufnr)
    vim.keymap.set("n", "<leader>ca", vim.lsp.buf.code_action, { buffer = bufnr })
    vim.keymap.set("n", "<leader>cl", vim.lsp.codelens.run, { buffer = bufnr })
  end,

  -- Extra LSP capabilities merged into the client's defaults (default: nil).
  -- e.g. from your completion plugin:
  capabilities = require("blink.cmp").get_lsp_capabilities(),

  -- Workspace settings, merged over the plugin defaults. The full list of
  -- supported keys with their defaults (see "Inlay hint settings" below):
  settings = {
    -- Kotlin
    ["jetbrains.kotlin.hints.parameters"] = true,                  -- parameter names
    ["jetbrains.kotlin.hints.parameters.compiled"] = true,         -- parameter names from compiled code
    ["jetbrains.kotlin.hints.parameters.excluded"] = false,        -- parameter names for excluded methods
    ["jetbrains.kotlin.hints.parameters.context"] = false,         -- context parameter hints
    ["jetbrains.kotlin.hints.type.property"] = true,               -- property types
    ["jetbrains.kotlin.hints.type.variable"] = true,               -- local variable types
    ["jetbrains.kotlin.hints.type.function.return"] = true,        -- function return types
    ["jetbrains.kotlin.hints.type.function.parameter"] = true,     -- function parameter types
    ["jetbrains.kotlin.hints.lambda.return"] = true,               -- lambda return types
    ["jetbrains.kotlin.hints.lambda.receivers.parameters"] = true, -- lambda receivers/parameters
    ["jetbrains.kotlin.hints.value.ranges"] = true,                -- value ranges
    ["jetbrains.kotlin.hints.value.kotlin.time"] = true,           -- kotlin.time values
    ["jetbrains.kotlin.hints.call.chains"] = false,                -- call-chain intermediate types
    -- Java
    ["jetbrains.java.hints.settings.method parameter"] = true,     -- parameter names
    ["jetbrains.java.hints.types.local variable"] = true,          -- local variable types
    ["jetbrains.java.hints.collapse complex types"] = true,        -- collapse complex types
    ["jetbrains.java.hints.types.call chain"] = true,              -- call-chain types
  },

  -- Inlay hints: auto-enable vim.lsp.inlay_hint on attach
  inlay_hints = { enabled = true },

  -- LSP-driven folding: sets foldmethod/foldexpr on attach, folds start open
  folding = { enabled = true },

  -- Code lens: auto-refresh on attach and edits; run with vim.lsp.codelens.run()
  code_lens = {
    enabled = true,
    -- The server titles its lenses the VS Code way, with codicon markup:
    -- "$(play) Run". Map a codicon name to the text to show instead; anything
    -- left unmapped is dropped. Defaults to the Nerd Font glyphs below; set
    -- `icons = false` for plain "Run" and "Debug".
    icons = { play = "\u{f04b}", debug = "\u{f188}" },  -- nf-fa-play, nf-fa-bug
    -- Lenses are anchored to the identifier they belong to, which Neovim
    -- indents the virtual line to. Draw them at the indent of the code
    -- instead; false keeps Neovim's placement.
    align = true,
    -- Run Test / Debug Test lenses above every test (the server has none of
    -- its own), discovered alongside each code lens request. Needs nvim-dap.
    tests = true,
  },

  -- Package navigation: open package definitions as a directory listing
  navigation = { enabled = true },

  -- External Libraries (:IntellijServerLibraries and the snacks explorer).
  -- compact_packages folds chains of single-child packages into one entry
  -- ("org.springframework"). explorer adds an "External Libraries" node to the
  -- snacks.nvim explorer.
  libraries = { compact_packages = true, explorer = true },

  -- nvim-dap debugger integration: launching, attaching, tests. Also turns on
  -- the server's Run/Debug code lenses above main methods
  -- (initializationOptions.runMainCodeLens).
  dap = {
    enabled = true,  -- requires nvim-dap; the server builds the module before every launch
  },

  -- Explicit project imports (initializationOptions.projects), equivalent to
  -- the VS Code `intellij.projects` setting. Overrides marker-based
  -- auto-import. Types: gradle, maven, bazel, jps, gomodules,
  -- gomodules-recursive-scan, json. Paths may be file:// URIs or plain paths.
  -- Can also be a function(root_dir) returning the list.
  -- Optional fields per project: javaHome pins the JDK used as the project SDK
  -- for the import (see "Project JDK" below); env and systemProperties pass
  -- extra environment/properties to the import process. Maven: profiles
  -- activates build profiles; skipGenerateSources (server 1.0.86+) leaves out
  -- the code generators the import otherwise runs into target/. Any type:
  -- offline imports from already downloaded artifacts only, and
  -- downloadAdditionalArtifacts = false skips dependency sources and docs.
  -- projects = {
  --   { type = "maven", path = "/path/to/project",
  --     javaHome = "/Library/Java/JavaVirtualMachines/zulu-25.jdk/Contents/Home" },
  -- },
  projects = nil,

  -- Build tool per workspace folder (initializationOptions.buildTools), for a
  -- folder that more than one build system claims — a pom.xml next to a
  -- build.gradle. The server does not import such a folder until told which
  -- tool to use; it reports it as blocked (intellij/workspaceImportStatus) and
  -- the plugin shows the folder and the candidates. Keys are paths or file://
  -- URIs, values "gradle" | "maven" | "bazel" | "jps".
  -- build_tools = { ["~/src/app"] = "gradle" },
  build_tools = nil,

  -- Workspace to copy the index from while this one has none yet, e.g. the
  -- main checkout of a git worktree (initializationOptions.fromWorkspace;
  -- VS Code: intellij.forkFromWorkspace; server 1.0.86+). The copy is
  -- re-anchored to this root, so a new worktree starts warm instead of
  -- reindexing. A function(root_dir) decides per project, e.g. the main
  -- checkout of a git worktree:
  -- fork_from_workspace = function(root)
  --   local common = vim.fn.systemlist({ "git", "-C", root, "rev-parse", "--path-format=absolute", "--git-common-dir" })[1]
  --   local main = common and vim.fs.dirname(common)
  --   return main ~= root and main or nil
  -- end,
  fork_from_workspace = nil,

  -- Settings of test runs (VS Code: java.test.config). vm_args and env go to
  -- the test process, cwd replaces the module's directory, and tags filters
  -- JUnit Platform tests: "fast" runs only tests tagged fast, "!slow" skips
  -- the slow ones. env_file adds the KEY=VALUE lines of a file (env wins),
  -- java_exec runs the tests on another JDK's java, and class_paths /
  -- module_paths add entries to the module's test runtime.
  -- tests = { vm_args = { "-Xmx1g" }, env = { SPRING_PROFILES_ACTIVE = "test" }, tags = { "!slow" } },
  tests = nil,

  -- Completion settings, sent to the server as they are
  -- (initializationOptions.completion; VS Code: intellij.completion.*; server
  -- 1.0.162+). caseSensitivity is IntelliJ's "Match case": "firstLetter" (the
  -- server's default) offers String for `S` but not for `s`, "none" ignores
  -- case, "all" matches every letter. Read at server start.
  -- completion = { caseSensitivity = "none" },
  completion = nil,

  -- JDK home used for symbol resolution when a project pins none
  -- (initializationOptions.defaultSdk; VS Code: intellij.jdkForSymbolResolution).
  default_sdk = nil,

  -- Disable the RocksDB write-ahead log for the server's index storage
  -- (initializationOptions.disableRocksDBWriteAheadLog).
  disable_rocksdb_wal = nil,

  -- Streamed import/build log (Maven downloads, compilation output, …)
  -- The same detail the VS Code extension shows in its "Build" panel.
  -- View with :IntellijServerBuildLog
  build_log = {
    enabled = true,
    open_on_start = false,   -- auto-open the log window when an import/build starts
    open_on_failure = true,  -- auto-open the log window on failure
    notify = true,           -- vim.notify on start/success/failure
  },

  -- How the client talks to the server. See "Shared server (socket mode)"
  -- and "Per-project servers (router mode)" below.
  connection = {
    -- "socket" (default): one shared server over TCP serves every project and
    -- every Neovim instance. "router": the server's lsp-router starts one
    -- server per project root, shared by the editors on that root.
    mode = "socket",
    host = "127.0.0.1",         -- where the shared server listens
    port = 9999,                -- the server's own default port
    autostart_server = true,    -- spawn the shared server if nothing is listening
    connect_timeout_ms = 60000, -- how long to wait for a spawned server to accept
  },
})
```

## Project root

One server runs per root, and a buffer joins an existing server only when its
root resolves to the same directory — so a wrong root shows up as a second
server importing part of your project on its own.

The root is the **working directory** whenever the file is inside it. You `cd`
into a project to work on it, so this states intent rather than guessing at it,
and every buffer in the session agrees on it. It is the window's cwd, so `:lcd`
and `:tcd` scope it per split or per tab.

For files opened from outside the cwd — a grep hit in another project, a
dependency's source — the root is the topmost directory containing a build or
project marker (`pom.xml`, `settings.gradle`, `.idea`, `*.iml`, …), searching up
to the top of the enclosing checkout and no further. Topmost, so a module in a
multimodule build resolves to the build root; bounded by the checkout, so one
stray marker above it cannot capture everything beneath. Failing that, the
nearest `root_markers` directory, then the file's own directory.

`root_dir` overrides all of it.

## Shared server (socket mode)

The server is a headless IntelliJ IDEA and weighs accordingly. Socket mode, the
default, runs **one** server process (`--socket --multi-client`) that serves
every project and every Neovim instance at once — each project root still gets
its own LSP connection, but they all land in the same JVM. host and port
default to 127.0.0.1:9999.

**Startup.** When nothing is listening on `host:port`, the first Neovim to need
the server spawns it (detached, so it is not tied to that Neovim's lifetime)
and connects once it accepts connections — a cold JVM start takes tens of
seconds, bounded by `connect_timeout_ms`. Every later Neovim, and every later
project, just connects. If two instances race to spawn, the loser fails to
bind the port and exits while its connection attempt succeeds against the
winner. Set `autostart_server = false` to manage the server yourself:

```sh
# The --eula hash is the first 16 characters of the SHA-256 of server/EULA.txt:
#   shasum -a 256 server/EULA.txt | cut -c1-16
~/.local/share/nvim/intellij-server/server/bin/intellij-server \
  --socket=127.0.0.1:9999 --multi-client --eula <hash>
```

When the plugin spawns the server it applies `java_home`, `jvm_args` and the
persistent data/log directories. A manually
started server uses whatever environment you give it, so `:IntellijServerLogs`
only finds the server log if you point `-Didea.log.path` at
`stdpath("data")/intellij-server/data/log` yourself.

A non-loopback `host` is connect-only: the plugin never spawns a server on a
remote machine, and the debugger (nvim-dap) connects its DAP session to that
host too.

**Lifecycle.** The server itself never exits when its last client
disconnects (server 0.0.12), so the plugin ends it: each Neovim that connects
leaves a lease, a file named after its pid in
`stdpath("data")/intellij-server/data/socket-clients/`, and the last one to
quit — no other live Neovim holding a lease on the same port — stops the
server it spawned. This works the same on Windows, macOS and Linux; where
`lsof` is installed, connections from clients without a lease keep the server
alive too. A server started by hand (`autostart_server = false`, or not in the
pidfile) is never stopped by the plugin. Quitting Neovim while others are
still connected, `:IntellijServerStop` and `:IntellijServerRestart` only
disconnect the local clients; other editors are unaffected.

**Updates.** The pidfile also records the server build. When the plugin pins a
new server version, the first Neovim to start stops the shared server an
older version spawned and starts the new one; editors still attached to the
old server reconnect to it. A server of another build that the plugin did not
spawn is left running, with a warning to restart it.

A Neovim that dies without a clean exit (SIGKILL, a crash) cannot stop the
server: it keeps running until the next Neovim using it quits. Its lease is
discarded as soon as another editor notices the pid is gone. When two editors
start at the same moment, a spawn lock lets only one of them launch the
server; the other waits for it.

**Cleaning.** `:IntellijServerClean` stays project-scoped in socket mode: the
server flushes and closes a workspace as soon as its client disconnects, so
stopping the project's own connection is enough to free its cache files. They
are deleted, the project reconnects and reimports — other projects and editors
never notice. If another editor still has the *same* project open, its caches
remain in use and the clean aborts (verified with `lsof` where available)
instead of deleting files out from under a live server; close that editor
first, or force the server down with `:IntellijServerStop!`.

**Reconnect.** When a connection drops without the plugin having stopped it —
the shared server was killed or crashed, typically `:IntellijServerRestart!`
in another editor — each disconnected Neovim polls the port for up to five
minutes and reattaches its buffers automatically once a server is listening
again. The loop only probes, it never spawns: after a `:IntellijServerStop!`
nothing resurrects the server behind your back.

**Per-project settings.** `settings`, `projects`, `.intellij-server.lua` and
`initializationOptions` travel with each LSP connection and keep working
per-project. Options that configure the server *process* (`jvm_args`,
`java_home`, `server_path`) only take effect for the instance that spawns it.

## Per-project servers (router mode)

```lua
require("intellij-server").setup({ connection = { mode = "router" } })
```

Router mode (server 1.0.86+) launches what the VS Code extension launches: the
`lsp-router` shipped next to the server binary, talking LSP over stdio. The
router connects to the server of the project root, and starts one when none
serves it yet. Every Neovim on the same root shares that server, so two
editors on one project both work (socket mode cannot do this: a second
connection to the same root fails on the index lock). Each project gets its
own JVM, which the server stops 10 seconds after its last editor leaves.
The plugin keeps no pidfile, lease or port for it.

Each such server keeps its config, system directory and log under the cache
root (`~/Library/Caches/JetBrains/IntelliJServer/instances/<id>/` on macOS);
`:IntellijServerLogs` opens the log of the current buffer's server. `java_home`
and `jvm_args` apply as in socket mode. `:IntellijServerClean` waits up to 15
seconds for the server to stop before it deletes the index.

## Project JDK

Three separate JDKs are involved, and they are chosen by different mechanisms:

1. **The JVM that runs the server itself.** Chosen by the `java_home` option, then `$JAVA_HOME`, then `java` on
   PATH, then the bundled JBR. It has no influence on what your code resolves against.
2. **The project SDK.** The JDK your code is compiled and resolved against: JDK classes, language level, `jar://`
   and `jrt://` sources you land in with go-to-definition. How it is picked depends on the importer, see below.
3. **The JVM that runs Maven or Gradle during import.** Resolved from the `JB_MAVEN_JAVA_HOME` system property
   (settable through `jvm_args`), then the server process `$JAVA_HOME`, then the server's own JVM.

How the project SDK is picked per importer:

**Maven and Gradle.** The import is pinned to a JDK by the first of these that applies:

1. An explicit `projects` entry in the setup config with a `javaHome` field.
2. `.intellij-server.lua` in the project root. The file goes through Neovim's standard trust prompt (like `exrc`)
   and returns a project spec, or a list of them; `type` and `path` default to the detected build system and the
   root:

   ```lua
   return {
     javaHome = "/Library/Java/JavaVirtualMachines/zulu-25.jdk/Contents/Home",
   }
   ```

3. `$JAVA_HOME`, when it points at a real JDK. Per-project env managers (direnv, mise, sdkman) therefore pick the
   SDK without any configuration.

Without a pin the server picks the first JDK its filesystem scan finds, with no regard for what the project needs.
The scan prefers the newest version, so a Homebrew OpenJDK pulled in as a dependency of another formula routinely
wins over the JDK your project targets. The pom or build.gradle only controls the language level of the modules,
not which installed JDK becomes the SDK.

**JPS (`.idea` projects).** The SDK name in `.idea/misc.xml` (`project-jdk-name="zulu-21"`) is matched against the
installed JDKs by IntelliJ's vendor-major naming convention (`zulu-21`, `temurin-19`, `jbr-21`, `graalvm-22`). When
the name matches nothing, the same first-detected fallback applies. The JPS importer does not accept a java home,
so `.intellij-server.lua` and `$JAVA_HOME` cannot pin it; fix the name in `misc.xml` instead. See "JPS projects:
the wrong JDK is picked" in [Troubleshooting](troubleshooting.md) for the symptoms and the fix.

Notes that apply to all importers:

- The server does not read `jdk.table.xml` from its config directory, so IDE-style SDK tables have no effect.
- The SDK binding is persisted in the workspace model cache. After changing `javaHome`, `misc.xml`, or the installed
  JDKs, run `:IntellijServerClean` so a stale cached binding cannot survive the reimport.
- JDKs are only found in standard locations (`/Library/Java/JavaVirtualMachines`, `~/.jdks`, SDKMAN, Homebrew,
  `/usr/lib/jvm`, ...). A JDK outside of them must be pinned explicitly with `javaHome` or symlinked into one.

## Inlay hint settings

The server pulls hint categories from the client via `workspace/configuration`; the plugin
answers with the flat keys below (defaults shown). Override any of them through `settings`
Your values are merged over the defaults:

```lua
require("intellij-server").setup({
  settings = {
    ["jetbrains.kotlin.hints.parameters"] = false, -- e.g. turn off parameter name hints
  },
})
```

This is the complete set the server supports, verified against the server's
declarative inlay hint optionIds. Note that four Kotlin keys deliberately differ
from the JetBrains VS Code extension's manifest. The extension contributes
bundle nameKeys (`hints.settings.types.property`, ...) that the server never
matches, so copying them disables those hint types:

| Key | Default | Hint |
|---|---|---|
| `jetbrains.kotlin.hints.parameters` | `true` | Parameter names |
| `jetbrains.kotlin.hints.parameters.compiled` | `true` | Parameter names from compiled code |
| `jetbrains.kotlin.hints.parameters.excluded` | `false` | Parameter names for excluded methods |
| `jetbrains.kotlin.hints.parameters.context` | `false` | Context parameter hints |
| `jetbrains.kotlin.hints.type.property` | `true` | Property types |
| `jetbrains.kotlin.hints.type.variable` | `true` | Local variable types |
| `jetbrains.kotlin.hints.type.function.return` | `true` | Function return types |
| `jetbrains.kotlin.hints.type.function.parameter` | `true` | Function parameter types |
| `jetbrains.kotlin.hints.lambda.return` | `true` | Lambda return types |
| `jetbrains.kotlin.hints.lambda.receivers.parameters` | `true` | Lambda receivers/parameters |
| `jetbrains.kotlin.hints.value.ranges` | `true` | Value ranges |
| `jetbrains.kotlin.hints.value.kotlin.time` | `true` | `kotlin.time` values |
| `jetbrains.kotlin.hints.call.chains` | `false` | Call-chain intermediate types |
| `jetbrains.java.hints.settings.method parameter` | `true` | Parameter names (Java) |
| `jetbrains.java.hints.types.local variable` | `true` | Local variable types (Java) |
| `jetbrains.java.hints.collapse complex types` | `true` | Collapse complex types (Java) |
| `jetbrains.java.hints.types.call chain` | `true` | Call-chain types (Java) |

The inconsistent `settings.`/spaces in the Java key names are server-side quirks so use them verbatim.
