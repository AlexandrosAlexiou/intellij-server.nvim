--- IntelliJ LSP server plugin for Neovim.
local M = {}

---@class IntellijProjectSpec
---@field type "gradle"|"maven"|"bazel"|"jps"|"gomodules"|"gomodules-recursive-scan"|"json" Build system used to import the project.
---@field path string Workspace root or build file — a file:// URI or a filesystem path.
---@field javaHome string? JDK home to use as the project SDK for this import. Without it the
---   server binds the first JDK its own scan finds, which may not match the project.
---@field env table<string, string>? Extra environment for the import process.
---@field systemProperties table<string, string>? Extra system properties for the import process.
---@field profiles string[]? Maven only: profiles to activate during the import.
---@field downloadAdditionalArtifacts boolean? Download dependency sources and docs (server default: true).
---@field offline boolean? Use only artifacts already downloaded (server default: false).
---@field skipGenerateSources boolean? Maven only: skip the code generators the import otherwise runs
---   into the project's target/ directories (server default: false).

---@class IntellijServerConfig
---@field server_path string? Path to the intellij-server binary. Auto-detected if nil.
---@field java_home string? Path to the JDK used by the server process. Defaults to the bundled JBR.
---@field jvm_args string[]? Extra JVM options for the server, e.g. { "-Xmx8g" } to raise the heap.
---@field filetypes string[]? File types to attach to.
---@field root_markers string[]? Files/dirs used for the nearest-root fallback.
---@field root_dir (string|fun(bufnr: integer): string?)? Pin the project root, bypassing cwd and marker detection.
---@field autostart boolean? Start the LSP automatically when opening a matching file.
---@field on_attach fun(client: vim.lsp.Client, bufnr: integer)? Callback after attaching.
---@field capabilities table? Additional LSP capabilities to merge.
---@field settings table? LSP workspace settings.
---@field inlay_hints { enabled?: boolean }? Enable inlay hints on attach (default: on).
---@field folding { enabled?: boolean }? Use LSP folding ranges for folds (default: on).
---@field code_lens { enabled?: boolean, icons?: table<string, string>|false, align?: boolean, tests?: boolean }?
---   Refresh and display code lenses (default: on). The server's titles carry VS Code
---   codicon markup ("$(play) Run"): `icons` maps a codicon name to the text to show
---   instead, anything unmapped is dropped. `align = false` keeps Neovim's placement,
---   which indents each lens to the identifier it belongs to instead of the code.
---   `tests = false` drops the Run Test / Debug Test lenses the plugin adds above tests.
---@field navigation { enabled?: boolean }? Open package definitions in oil.nvim and collapse duplicate locations (default: on).
---@field dap { enabled?: boolean }? nvim-dap integration. The server builds the module before every launch.
---@field build_log { enabled?: boolean, open_on_start?: boolean, open_on_failure?: boolean, notify?: boolean }? Streamed import/build output (intellij/importLog).
---@field projects (IntellijProjectSpec[]|fun(root_dir: string): IntellijProjectSpec[])? Explicit project imports (initializationOptions.projects). Overrides marker-based auto-import.
---@field disable_rocksdb_wal boolean? Disable the RocksDB write-ahead log for the server's index storage.
---@field build_tools table<string, string>? Build tool per workspace folder (initializationOptions.buildTools),
---   for folders more than one build system claims: `{ ["~/src/app"] = "gradle" }`. Keys are paths
---   or file:// URIs, values "gradle" | "maven" | "bazel" | "jps". Without it the server reports the
---   folder as blocked (intellij/workspaceImportStatus) and does not import it.
---@field fork_from_workspace (string|fun(root_dir: string): string?)? Path of a workspace to copy the index from when this one has none
---   yet, e.g. the main checkout of a git worktree (initializationOptions.fromWorkspace, the VS Code
---   `intellij.forkFromWorkspace` setting). The index is re-anchored to this root, so it starts warm.
---@field tests IntellijTestConfig? Settings of test runs (the VS Code `java.test.config` setting).
---@field default_sdk string? JDK home the server uses for symbol resolution when a project pins none
---   (initializationOptions.defaultSdk, the VS Code `intellij.jdkForSymbolResolution` setting).
---@field completion table? Completion settings, sent as they are (initializationOptions.completion, the
---   VS Code `intellij.completion.*` settings; server 1.0.162+): `{ caseSensitivity = "none" }` ignores
---   the case of the typed prefix, "firstLetter" (the server's default) matches the first letter, "all" every letter.
---@field connection IntellijServerConnection? How the client talks to the server (default: stdio).
---@field libraries IntellijLibraryOpts? External Libraries tree (:IntellijServerLibraries).

---@class IntellijTestConfig
---@field vm_args string[]? JVM arguments of the test process.
---@field env table<string, string>? Extra environment of the test process.
---@field cwd string? Working directory of the test process (default: the module's).
---@field tags string[]? JUnit Platform tag filter: a tag runs only tests carrying it, "!tag" excludes.
---@field env_file string? File of `KEY=VALUE` lines with more environment; `env` wins.
---@field java_exec string? The java executable that runs the tests (default: the module's JDK).
---@field class_paths string[]? Entries added to the class path of the module's test runtime.
---@field module_paths string[]? Entries added to its module path.

---@class IntellijServerConnection
---@field mode "socket"|"router"? "socket" (default) connects to a single shared server over TCP
---   (`--socket --multi-client`) that serves every project and every Neovim instance at once.
---   "router" (server 1.0.86+) runs the server's lsp-router on stdio, as the VS Code extension does:
---   one server per project root, shared by every editor on that root and stopped once none is left.
---@field host string? Address of the shared server (default: "127.0.0.1"). A non-loopback host is
---   connect-only: the plugin will never spawn a server there.
---@field port integer? TCP port of the shared server (default: 9999, the server's own default).
---@field autostart_server boolean? Spawn the shared server if nothing is listening (default: true).
---@field connect_timeout_ms integer? How long to wait for a spawned server to accept connections
---   (default: 60000). Cold JVM starts routinely take tens of seconds.
M.defaults = {
  server_path = nil,
  java_home = nil,
  jvm_args = nil,
  filetypes = { "java", "kotlin" },
  root_dir = nil,
  projects = nil,
  disable_rocksdb_wal = nil,
  build_tools = nil,
  default_sdk = nil,
  root_markers = {
    "pom.xml",
    "build.gradle",
    "build.gradle.kts",
    "settings.gradle",
    "settings.gradle.kts",
    "WORKSPACE",
    "WORKSPACE.bazel",
    "BUILD",
    ".git",
  },
  autostart = true,
  on_attach = nil,
  capabilities = nil,
  -- Server-side hint categories default to OFF unless the client answers
  -- workspace/configuration. The server string-matches the flattened keys
  -- against IntelliJ's declarative inlay hint optionIds — note four of these
  -- deliberately differ from the VS Code extension's package.json, which
  -- contributes bundle nameKeys (hints.settings.types.property, ...) the
  -- server never matches.
  -- stylua: ignore
  settings = {
    -- Kotlin inlay hint categories
    ["jetbrains.kotlin.hints.parameters"] = true,                  -- parameter names
    ["jetbrains.kotlin.hints.parameters.compiled"] = true,         -- parameter names from compiled code
    ["jetbrains.kotlin.hints.parameters.excluded"] = false,        -- parameter names for excluded methods
    ["jetbrains.kotlin.hints.parameters.context"] = false,         -- context/receiver parameter names
    ["jetbrains.kotlin.hints.type.property"] = true,               -- property types
    ["jetbrains.kotlin.hints.type.variable"] = true,               -- local variable types
    ["jetbrains.kotlin.hints.type.function.return"] = true,        -- function return types
    ["jetbrains.kotlin.hints.type.function.parameter"] = true,     -- function parameter types
    ["jetbrains.kotlin.hints.lambda.return"] = true,               -- lambda return types
    ["jetbrains.kotlin.hints.lambda.receivers.parameters"] = true, -- lambda receivers/parameters
    ["jetbrains.kotlin.hints.value.ranges"] = true,                -- value ranges
    ["jetbrains.kotlin.hints.value.kotlin.time"] = true,           -- kotlin.time values
    ["jetbrains.kotlin.hints.call.chains"] = false,                -- call-chain intermediate types
    -- Java inlay hint categories
    ["jetbrains.java.hints.settings.method parameter"] = true,     -- parameter names
    ["jetbrains.java.hints.types.local variable"] = true,          -- local variable types
    ["jetbrains.java.hints.collapse complex types"] = true,        -- collapse complex types
    ["jetbrains.java.hints.types.call chain"] = true,              -- call-chain types
  },
  inlay_hints = { enabled = true },
  folding = { enabled = true },
  code_lens = { enabled = true, tests = true },
  navigation = { enabled = true },
  dap = { enabled = true },
  libraries = { compact_packages = true, explorer = true },
  build_log = { enabled = true, open_on_start = false, open_on_failure = true, notify = true },
  connection = {
    mode = "socket",
    host = "127.0.0.1",
    port = 9999,
    autostart_server = true,
    connect_timeout_ms = 60000,
  },
}

---@type IntellijServerConfig
M.config = {}

--- Setup the plugin.
--- Point 'foldexpr' at the server's folding ranges. These are window options,
--- so they can only be set for the windows a buffer is currently displayed in —
--- a buffer attached by attach_open_buffers below has none yet, and is covered
--- by the BufWinEnter autocmd in M.setup instead.
---@param bufnr integer
local function enable_lsp_folding(bufnr)
  for _, win in ipairs(vim.fn.win_findbuf(bufnr)) do
    vim.api.nvim_set_option_value("foldmethod", "expr", { win = win })
    vim.api.nvim_set_option_value("foldexpr", "v:lua.vim.lsp.foldexpr()", { win = win })
    vim.api.nvim_set_option_value("foldlevel", 99, { win = win }) -- start with folds open
  end
end

--- Attach a client to the matching buffers that were already open when it
--- started. vim.lsp.start only attaches the buffer it was called for, and the
--- FileType autocmd that would have attached the rest fired long ago — back
--- when there was no server to attach to. Without this, restarting the server
--- (or starting it from one of several open files) leaves the other buffers
--- unattached until they are reloaded with :e.
---@param client vim.lsp.Client
local function attach_open_buffers(client)
  local filetypes = {}
  for _, filetype in ipairs(M.config.filetypes or {}) do
    filetypes[filetype] = true
  end

  local root_dir = client.root_dir or (client.config or {}).root_dir
  for _, bufnr in ipairs(vim.api.nvim_list_bufs()) do
    if
      vim.api.nvim_buf_is_loaded(bufnr)
      and vim.bo[bufnr].buftype == ""
      and filetypes[vim.bo[bufnr].filetype]
      and not vim.lsp.buf_is_attached(bufnr, client.id)
      and require("intellij-server.server").is_under(vim.api.nvim_buf_get_name(bufnr), root_dir)
    then
      vim.lsp.buf_attach_client(bufnr, client.id)
    end
  end
end

---@param client vim.lsp.Client
local function attach_all_buffers(client)
  attach_open_buffers(client)
  require("intellij-server.content-provider").attach_open_buffers(client.id)
end

--- Running anything — main classes, tests — goes through nvim-dap.
---@return boolean
local function dap_enabled()
  return (M.config.dap or {}).enabled ~= false and pcall(require, "dap")
end

function M.setup(opts)
  M.config = vim.tbl_deep_extend("force", {}, M.defaults, opts or {})

  vim.api.nvim_create_autocmd("FileType", {
    pattern = M.config.filetypes,
    group = vim.api.nvim_create_augroup("IntellijServer", { clear = true }),
    callback = function(ev)
      if not M.config.autostart then
        return
      end
      -- Skip virtual/readonly buffers (decompiled sources attach separately)
      if vim.bo[ev.buf].buftype ~= "" then
        return
      end
      M.start(ev.buf)
    end,
    desc = "Start IntelliJ LSP server",
  })

  -- Folding is window-local, so a buffer attached while it was not displayed
  -- (attach_open_buffers) only gets it once it reaches a window.
  vim.api.nvim_create_autocmd("BufWinEnter", {
    group = vim.api.nvim_create_augroup("IntellijServerFolding", { clear = true }),
    callback = function(ev)
      if (M.config.folding or {}).enabled == false then
        return
      end
      for _, client in ipairs(vim.lsp.get_clients({ bufnr = ev.buf, name = "intellij-server" })) do
        if client.server_capabilities.foldingRangeProvider then
          enable_lsp_folding(ev.buf)
          return
        end
      end
    end,
    desc = "Use LSP folding for intellij-server buffers entering a window",
  })

  -- On exit, disconnect; and when this was the last editor using a server the
  -- plugin spawned, stop it — the server never shuts itself down on its last
  -- disconnect (see process.kill_if_idle).
  vim.api.nvim_create_autocmd("VimLeavePre", {
    group = vim.api.nvim_create_augroup("IntellijServerCleanup", { clear = true }),
    callback = function()
      local process = require("intellij-server.process")
      process.kill_all_clients()
      process.kill_if_idle()
    end,
    desc = "Kill IntelliJ server process tree on exit",
  })

  -- Inlay hints, LSP folding, and code lens need client-side opt-in.
  vim.api.nvim_create_autocmd("LspAttach", {
    group = vim.api.nvim_create_augroup("IntellijServerAttach", { clear = true }),
    callback = function(args)
      local client = vim.lsp.get_client_by_id(args.data.client_id)
      if not client or client.name ~= "intellij-server" then
        return
      end

      local hints = M.config.inlay_hints or {}
      if hints.enabled ~= false and client.server_capabilities.inlayHintProvider then
        vim.lsp.inlay_hint.enable(true, { bufnr = args.buf })
      end

      local folding = M.config.folding or {}
      if folding.enabled ~= false and client.server_capabilities.foldingRangeProvider then
        enable_lsp_folding(args.buf)
      end

      local lens = M.config.code_lens or {}
      if lens.enabled ~= false and client.server_capabilities.codeLensProvider then
        -- enable() auto-refreshes on buffer changes.
        vim.lsp.codelens.enable(true, { bufnr = args.buf })
      end
    end,
    desc = "Enable inlay hints and LSP folding for intellij-server buffers",
  })

  -- Virtual document handling (jar:/jrt: URIs -> decompiled sources)
  require("intellij-server.content-provider").setup()

  -- Package definitions resolve to directories; show them as a file listing.
  if (M.config.navigation or {}).enabled ~= false then
    require("intellij-server.navigation").setup()
  end

  local lens = M.config.code_lens or {}
  require("intellij-server.code-lens").setup(vim.tbl_extend("force", lens, { tests = lens.tests ~= false and dap_enabled() }))

  -- External Libraries tree (oil-intellij:// directories).
  require("intellij-server.libraries").setup(M.config.libraries)

  if dap_enabled() then
    require("intellij-server.dap").setup()
    require("intellij-server.tests").setup()
  end
end

--- Check for an absolute path on any platform (Unix, drive letter, UNC).
---@param path string
---@return boolean
local function is_abs_path(path)
  if vim.startswith(path, "/") then
    return true
  end
  if vim.fn.has("win32") == 1 then
    return path:match("^%a:[/\\]") ~= nil or path:match("^\\\\") ~= nil
  end
  return false
end

local build_reported = false

--- Warn when the shared server is not the build this plugin pins — one
--- started by hand or by another tool, which the plugin does not replace on
--- its own (process.kill_outdated_server only replaces servers it spawned).
---@param client vim.lsp.Client
local function check_server_build(client)
  local build = require("intellij-server.version").build
  local running = client.server_info and client.server_info.version
  if build_reported or not running or running:find(build, 1, true) then
    return
  end
  build_reported = true
  vim.notify(
    ("[intellij-server] Connected to server %s, but the plugin expects build %s.\n"):format(running, build)
      .. "Restart it with :IntellijServerRestart.",
    vim.log.levels.WARN
  )
end

local stale_reported = false

--- Point out caches older server versions left behind, once per session.
local function report_stale_caches()
  if stale_reported then
    return
  end
  stale_reported = true
  local stale = require("intellij-server.process").stale_caches()
  if #stale > 0 then
    vim.notify(
      "[intellij-server] Caches of other server versions can be deleted once no editor uses them:\n  "
        .. table.concat(vim.tbl_map(function(dir)
          return vim.fn.fnamemodify(dir, ":~")
        end, stale), "\n  "),
      vim.log.levels.INFO
    )
  end
end

--- Start or attach the LSP client to a buffer.
---@param bufnr integer?
function M.start(bufnr)
  bufnr = bufnr or vim.api.nvim_get_current_buf()

  -- Only start for real, named files — unnamed/scratch buffers would produce
  -- a relative or empty root and an invalid rootUri (crashes the server).
  local buf_path = vim.api.nvim_buf_get_name(bufnr)
  if buf_path == "" or not is_abs_path(buf_path) or vim.bo[bufnr].buftype ~= "" then
    return
  end

  local server = require("intellij-server.server")
  local process = require("intellij-server.process")
  local connection = require("intellij-server.connection")

  -- In socket mode the shared server is spawned (if needed) by
  -- connection.ensure_server below; no per-project command is built and the
  -- binary does not even need to exist locally when the host is remote.
  local root_dir = server.resolve_root(bufnr, M.config)

  local data_dir = process.data_dir()
  vim.fn.mkdir(data_dir .. "/config", "p")
  vim.fn.mkdir(data_dir .. "/system", "p")

  local build_log = require("intellij-server.build-log")
  build_log.opts = vim.tbl_extend("force", build_log.opts, M.config.build_log or {})

  local capabilities = vim.lsp.protocol.make_client_capabilities()
  -- License state and activation are ours to show (intellij-server.licensing),
  -- and so are the server's own `intellij/*` messages
  -- (intellij-server.extensions), as the VS Code client declares. Since
  -- server 1.0.162 these capabilities are what turns each message on; without
  -- one the server goes ahead silently (nothing reaches the clipboard, an
  -- extracted variable is not renamed, a form's defaults are taken).
  capabilities.experimental = vim.tbl_extend("force", capabilities.experimental or {}, {
    licensingUi = true,
    conflictView = true,
    actionChooser = true,
    copyToClipboard = true,
    runEditorCommand = true,
    editOptions = true,
  })
  if M.config.capabilities then
    capabilities = vim.tbl_deep_extend("force", capabilities, M.config.capabilities)
  end

  -- The server uses flat dotted setting keys (VS Code style, e.g.
  -- "jetbrains.kotlin.hints.parameters") and may request a prefix section.
  -- Neovim's default workspace/configuration handler nests by dots, so it
  -- would never find them — answer from the flat settings table instead.
  local function configuration_handler(_, params, ctx)
    local client = vim.lsp.get_client_by_id(ctx.client_id)
    local settings = client and client.settings or {}
    local response = {}
    for _, item in ipairs(params.items or {}) do
      local section = item.section
      if not section or section == "" then
        table.insert(response, settings)
      elseif settings[section] ~= nil then
        table.insert(response, settings[section])
      else
        -- Collect flat keys under "<section>." into an object
        local nested, found = {}, false
        local prefix = section .. "."
        for k, v in pairs(settings) do
          if type(k) == "string" and vim.startswith(k, prefix) then
            nested[k:sub(#prefix + 1)] = v
            found = true
          end
        end
        table.insert(response, found and nested or vim.NIL)
      end
    end
    return response
  end

  local init_options = {
    -- Actions are resolved only when run, which is when a choice between their
    -- variants arrives as intellij/chooseAction — the VS Code client's setting.
    lazyIntentions = true,
    -- Inspections follow the project's .idea/inspectionProfiles, as in the
    -- IDE (and the VS Code client since 1.0.162), which is what makes the
    -- "Disable inspection" action count (see extensions.apply_edit).
    importInspectionProfile = true,
    completion = M.config.completion,
  }

  -- Explicit project imports, mirroring the VS Code `intellij.projects`
  -- setting. Without an explicit entry, per-project resolution applies:
  -- .intellij-server.lua in the root, then a $JAVA_HOME pin (see
  -- intellij-server.project). Paths are normalized to file:// URIs as the
  -- server expects. The server's ConfiguredProject schema uses kebab-case
  -- wire names (java-home, system-properties, project-path); the Lua spec
  -- accepts camelCase and translates.
  local projects = M.config.projects
  if type(projects) == "function" then
    projects = projects(root_dir)
  end
  if type(projects) ~= "table" or vim.tbl_isempty(projects) then
    projects = require("intellij-server.project").projects(root_dir)
  end
  if type(projects) == "table" and not vim.tbl_isempty(projects) then
    init_options.projects = vim.tbl_map(function(project)
      local path = project.path
      if type(path) == "string" and not path:match("^%a[%w+.-]*://") then
        path = vim.uri_from_fname(vim.fn.fnamemodify(path, ":p"))
      end
      local java_home = project.javaHome or project["java-home"]
      if type(java_home) == "string" then
        java_home = vim.fn.fnamemodify(vim.fn.expand(java_home), ":p"):gsub("/$", "")
      end
      return {
        type = project.type,
        path = path,
        env = project.env,
        ["system-properties"] = project.systemProperties or project["system-properties"],
        ["java-home"] = java_home,
        ["project-path"] = project.projectPath or project["project-path"],
        profiles = project.profiles,
        downloadAdditionalArtifacts = project.downloadAdditionalArtifacts,
        offline = project.offline,
        skipGenerateSources = project.skipGenerateSources,
      }
    end, projects)
  end

  if M.config.disable_rocksdb_wal ~= nil then
    init_options.disableRocksDBWriteAheadLog = M.config.disable_rocksdb_wal
  end

  -- Per-folder build tool for folders claimed by several build systems, keyed
  -- by folder URI as the server expects.
  if type(M.config.build_tools) == "table" and not vim.tbl_isempty(M.config.build_tools) then
    init_options.buildTools = {}
    for folder, tool in pairs(M.config.build_tools) do
      local uri = folder
      if not folder:match("^%a[%w+.-]*://") then
        uri = vim.uri_from_fname(vim.fn.fnamemodify(vim.fn.expand(folder), ":p"):gsub("/$", ""))
      end
      init_options.buildTools[uri] = tool
    end
  end

  local fork = M.config.fork_from_workspace
  if type(fork) == "function" then
    fork = fork(root_dir)
  end
  if type(fork) == "string" and fork ~= "" then
    -- The server matches it against the source workspace's root URI.
    init_options.fromWorkspace = vim.uri_from_fname((vim.fn.fnamemodify(vim.fn.expand(fork), ":p"):gsub("/$", "")))
  end

  if type(M.config.default_sdk) == "string" and M.config.default_sdk ~= "" then
    init_options.defaultSdk = vim.fn.fnamemodify(vim.fn.expand(M.config.default_sdk), ":p"):gsub("/$", "")
  end

  -- Ask the server for the Run/Debug code lenses above every main entry point.
  -- They carry an `intellij.jvm.runMain` command, which we dispatch to
  -- nvim-dap through the client-side `commands` table below, next to the
  -- plugin's own Run Test / Debug Test lenses.
  local lsp_commands = nil
  if dap_enabled() then
    init_options.runMainCodeLens = true
    lsp_commands = vim.tbl_extend(
      "error",
      require("intellij-server.dap").lsp_commands(),
      require("intellij-server.tests").lsp_commands()
    )
  end

  -- The server's own notifications and requests (intellij-server.extensions).
  local handlers = vim.tbl_extend(
    "error",
    require("intellij-server.extensions").handlers(),
    require("intellij-server.licensing").handlers()
  )
  handlers["workspace/configuration"] = configuration_handler
  -- The completion apply command positions the caret via showDocument;
  -- place it in the current buffer instead of switching windows/scrolling.
  handlers["window/showDocument"] = function(_, params, ctx)
    return require("intellij-server.completion").show_document(params, ctx)
  end
  -- Streamed import/build output (Maven downloads, compilation, …),
  -- same channel the VS Code extension shows as its "Build" panel.
  if (M.config.build_log or {}).enabled ~= false then
    handlers["intellij/importLog"] = function(_, params, ctx)
      build_log.handler(_, params, ctx)
    end
    handlers["intellij/buildOutput"] = build_log.output_handler
  end

  local lsp_config = {
    name = "intellij-server",
    cmd = connection.lsp_cmd(),
    commands = lsp_commands,
    root_dir = root_dir,
    capabilities = capabilities,
    settings = M.config.settings,
    handlers = handlers,
    -- Make command-driven completion behave like the VS Code client (client
    -- inserts nothing, server applies text/imports/caret). Completion is
    -- otherwise broken in Neovim. See lua/intellij-server/completion.lua.
    on_init = function(client)
      check_server_build(client)
      require("intellij-server.completion").attach(client)
      require("intellij-server.semantic-tokens").attach(client)
      require("intellij-server.semantic-tokens").setup()
      if (M.config.code_lens or {}).enabled ~= false then
        require("intellij-server.code-lens").attach(client)
      end
      if (M.config.navigation or {}).enabled ~= false then
        require("intellij-server.navigation").attach(client)
      end
      -- Buffers attached here are not in Neovim's own post-init reattach set
      -- (it is snapshotted before on_init runs), so each gets exactly one
      -- didOpen, and LspAttach fires for them outside any autocmd nesting.
      attach_all_buffers(client)
    end,
    on_attach = M.config.on_attach,
    -- An empty Lua table encodes as `[]`, which the server rejects ("expected
    -- a JSON object") along with every option in it.
    init_options = next(init_options) ~= nil and init_options or vim.empty_dict(),
    on_exit = function(_, _, client_id)
      connection.on_client_exit(root_dir, client_id)
    end,
  }

  local start_opts = {
    bufnr = bufnr,
    reuse_client = function(client, config)
      return client.name == config.name and client.config.root_dir == config.root_dir
    end,
  }

  -- The router starts and shares the workspace's server itself.
  if connection.opts().mode == "router" then
    lsp_config.cmd, lsp_config.cmd_env = server.router_cmd(M.config)
    report_stale_caches()
    if lsp_config.cmd then
      vim.lsp.start(lsp_config, start_opts)
    end
    return
  end

  connection.ensure_server(function(ok)
    if not ok or not vim.api.nvim_buf_is_valid(bufnr) then
      return
    end

    -- Tell other editors this one uses the server, so none of them stops it
    -- on exit while we are still here.
    connection.acquire_lease()
    report_stale_caches()

    if lsp_config.cmd then
      vim.lsp.start(lsp_config, start_opts)
    end
  end)
end

--- Clean all IntelliJ server indexes/caches and restart.
function M.clean_and_restart()
  require("intellij-server.process").clean_and_restart()
end

--- Format a buffer with IntelliJ's code-style engine (whole document only —
--- the server does not advertise range formatting). Style is controlled by the
--- project's .editorconfig (ij_java_* / ij_kotlin_* properties), like the IDE.
---@param opts table? Options forwarded to vim.lsp.buf.format (bufnr, async, timeout_ms, …).
function M.format(opts)
  opts = opts or {}
  local bufnr = opts.bufnr or vim.api.nvim_get_current_buf()

  local clients = vim.lsp.get_clients({ bufnr = bufnr, name = "intellij-server" })
  if vim.tbl_isempty(clients) then
    vim.notify("intellij-server is not attached to this buffer", vim.log.levels.WARN)
    return
  end

  -- Whole-document formatting on large files can exceed the 1s default.
  vim.lsp.buf.format(vim.tbl_extend("force", { timeout_ms = 5000 }, opts, { name = "intellij-server" }))
end

return M
