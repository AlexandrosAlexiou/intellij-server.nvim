--- Server binary discovery and launch configuration.
---@diagnostic disable-next-line: undefined-field
local uv = vim.uv
local M = {}

--- Resolve a JDK home from the current environment.
--- Preference: explicit `JAVA_HOME`, then the `java` executable on PATH.
---@return string?
local function detect_java_home()
  local java_home = vim.env.JAVA_HOME
  if java_home and java_home ~= "" then
    return java_home
  end

  local java_bin = vim.fn.exepath("java")
  if java_bin == "" then
    return nil
  end

  local real_java_bin = uv.fs_realpath(java_bin) or java_bin
  local bin_dir = vim.fn.fnamemodify(real_java_bin, ":h")
  if vim.fn.fnamemodify(bin_dir, ":t") == "bin" then
    return vim.fn.fnamemodify(bin_dir, ":h")
  end

  return nil
end

--- Get the plugin's own root directory.
---@return string
local function plugin_root()
  local source = debug.getinfo(1, "S").source:sub(2)
  return vim.fn.fnamemodify(source, ":h:h:h")
end

--- Locate the intellij-server binary.
--- Priority: installed (data dir) > vendored in plugin repo.
---@return string?
function M.find_binary()
  -- 1. Installed via :IntellijServerInstall
  local installed_bin = require("intellij-server.installer").server_bin()
  if vim.fn.executable(installed_bin) == 1 then
    return installed_bin
  end

  -- 2. Vendored binary shipped with this plugin
  local suffix = vim.fn.has("win32") == 1 and ".exe" or ""
  local vendored = plugin_root() .. "/server/bin/intellij-server" .. suffix
  if vim.fn.executable(vendored) == 1 then
    return vendored
  end

  return nil
end

--- Command and environment of `connection.mode = "router"`: the
--- `lsp-router` shipped next to the server binary (1.0.86+), which is what
--- the VS Code extension launches. It speaks LSP on stdio and routes it to
--- the server of the workspace, starting one (`--unix-socket <path>
--- --multi-client` since 1.0.162, stopped 10 s after its last editor leaves) when none
--- serves it yet, so editors on the same root share one server. Each server
--- gets its own config/system directory under the cache root from the
--- router, so the environment leaves idea.config.path and idea.system.path
--- alone. The native launcher reads bin/intellij-server.vmoptions itself —
--- do NOT pass vmoptions as arguments.
---@param config table The plugin config.
---@return string[]? cmd, table<string, string>? env
function M.router_cmd(config)
  local bin = config.server_path or M.find_binary()
  if not bin then
    vim.notify(
      "[intellij-server] Server binary not found.\n"
        .. "Run :IntellijServerInstall to download it, or set `server_path` in the plugin config.",
      vim.log.levels.ERROR
    )
    return nil
  end
  local router = vim.fn.fnamemodify(bin, ":h") .. "/lsp-router" .. (vim.fn.has("win32") == 1 and ".exe" or "")
  if vim.fn.executable(router) == 0 then
    vim.notify("[intellij-server] No lsp-router next to " .. bin .. " (server 1.0.86+ ships one).", vim.log.levels.ERROR)
    return nil
  end

  local cmd = { router, "--server-launcher", bin, "--" }
  -- The server refuses to start unless the accepted EULA hash is passed.
  local server_dir = vim.fn.fnamemodify(bin, ":h:h")
  local eula = M.eula_hash(server_dir)
  if eula then
    vim.list_extend(cmd, { "--eula", eula })
  end
  local data_dir = require("intellij-server.process").data_dir()
  return cmd, M.build_env(server_dir, data_dir, config.java_home, config.jvm_args, { own_dirs = true })
end

--- Compute the EULA acceptance hash the server requires as its `--eula`
--- command-line option: the first 16 chars of SHA-256 of server/EULA.txt.
---@param server_dir string The server/ directory next to the binary.
---@return string?
function M.eula_hash(server_dir)
  local eula_path = server_dir .. "/EULA.txt"
  if vim.fn.filereadable(eula_path) == 0 then
    return nil
  end
  -- readfile in binary mode + concat reconstructs the exact file bytes
  -- (EULA.txt contains no NUL bytes), matching `shasum -a 256` output.
  local content = table.concat(vim.fn.readfile(eula_path, "b"), "\n")
  return vim.fn.sha256(content):sub(1, 16)
end

--- Build the environment for the server process.
--- Points indexes/config/logs at a persistent data dir instead of $TMPDIR.
---@param server_dir string
---@param data_dir string
---@param java_home string? Explicit JDK home override.
---@param jvm_args string[]? Extra JVM options, e.g. { "-Xmx8g" }.
---@return table<string, string>
---@param opts { own_dirs?: boolean }? own_dirs: the server keeps its own config and system directories.
function M.build_env(server_dir, data_dir, java_home, jvm_args, opts)
  -- The bundled JBR uses the macOS app-bundle layout on mac, plain jbr/ elsewhere
  local jbr_home = server_dir .. "/jbr/Contents/Home"
  if vim.fn.isdirectory(jbr_home) == 0 then
    jbr_home = server_dir .. "/jbr"
  end

  local java_options = (opts or {}).own_dirs and {} or {
    "-Didea.config.path=" .. data_dir .. "/config",
    "-Didea.system.path=" .. data_dir .. "/system",
    "-Didea.log.path=" .. data_dir .. "/log",
  }
  vim.list_extend(java_options, {
    -- The launcher dumps the heap on OOM to $HOME/java_error_in_intellij-server.hprof,
    -- ~1 GB that is never cleaned up and that blocks the next dump once it
    -- exists ("File exists"). A directory here makes the JVM name each dump.
    "-XX:HeapDumpPath=" .. data_dir .. "/log",
  })
  -- Last wins in the JVM, and IJ_JAVA_OPTIONS is appended after
  -- bin/intellij-server.vmoptions, so -Xmx here overrides the shipped heap cap.
  vim.list_extend(java_options, jvm_args or {})

  return {
    JAVA_HOME = java_home or detect_java_home() or jbr_home,
    IJ_JAVA_OPTIONS = table.concat(java_options, " "),
    -- Skip common Maven validation plugins during project import
    MAVEN_ARGS = "-Dcheckstyle.skip=true -Dpmd.skip=true -Dspotbugs.skip=true -Djacoco.skip=true",
  }
end

--- Is `path` inside `root`?
---@param path string
---@param root string?
---@return boolean
function M.is_under(path, root)
  if not root or root == "" or path == "" then
    return false
  end
  path = vim.fs.normalize(path)
  root = vim.fs.normalize(root):gsub("/$", "")
  return path == root or vim.startswith(path, root .. "/")
end

--- One marker per project type the server can import. ".idea" and "*.iml"
--- cover JPS, whose roots carry no build file.
local project_markers = {
  "pom.xml",
  "build.gradle",
  "build.gradle.kts",
  "settings.gradle",
  "settings.gradle.kts",
  "WORKSPACE",
  "WORKSPACE.bazel",
  ".idea",
  "*.iml",
}

--- Directories marking the top of a checkout. Tested as directories, never as
--- files: a submodule and a linked worktree carry ".git" as a file, and the
--- walk is meant to climb out of those into the repository that owns them.
local boundary_markers = { ".git", ".hg", ".svn", ".jj" }

--- Does `dir` contain `marker`? A marker names a file, a directory or a glob,
--- and each needs its own test.
---@param dir string
---@param marker string
---@return boolean
local function has_marker(dir, marker)
  local path = dir .. "/" .. marker
  if marker:find("[*?%[]") then
    return #vim.fn.glob(path, true, true) > 0
  end
  return vim.fn.filereadable(path) == 1 or vim.fn.isdirectory(path) == 1
end

--- Find the project root for a buffer that is outside the working directory.
--- The TOPMOST project marker wins, so a module inside a multimodule build
--- resolves to the build root; the walk stops at the top of the enclosing
--- checkout, so one stray marker above it cannot capture everything beneath.
---@param bufnr integer
---@param fallback_markers string[] Markers for the nearest-root fallback.
---@return string
function M.find_root(bufnr, fallback_markers)
  local buf_path = vim.api.nvim_buf_get_name(bufnr)
  local root_dir = nil
  local dir = vim.fn.fnamemodify(buf_path, ":h")

  while dir and dir ~= "" do
    for _, marker in ipairs(project_markers) do
      if has_marker(dir, marker) then
        root_dir = dir
        break
      end
    end
    for _, marker in ipairs(boundary_markers) do
      if vim.fn.isdirectory(dir .. "/" .. marker) == 1 then
        return root_dir or vim.fs.root(bufnr, fallback_markers) or dir
      end
    end
    local parent = vim.fn.fnamemodify(dir, ":h")
    if parent == dir then
      break
    end
    dir = parent
  end

  return root_dir or vim.fs.root(bufnr, fallback_markers) or vim.fn.fnamemodify(buf_path, ":h")
end

--- Resolve the project root for a buffer: `root_dir` if set, else the working
--- directory when the file is inside it, else the marker search.
---
--- The cwd wins because you cd into a project to work on it -- it states intent
--- instead of inferring it, and every buffer in the session agrees on it, which
--- is what keeps reuse_client matching one server to the whole project. It is
--- the window's cwd, so :lcd and :tcd scope it per split or per tab.
---@param bufnr integer
---@param config IntellijServerConfig
---@return string
function M.resolve_root(bufnr, config)
  local root_dir = config.root_dir
  if type(root_dir) == "function" then
    root_dir = root_dir(bufnr)
  end
  if type(root_dir) == "string" and root_dir ~= "" then
    -- normalize expands ~ and strips the trailing slash, so the result
    -- compares equal to a detected root in reuse_client.
    return vim.fs.normalize(vim.fn.fnamemodify(root_dir, ":p"))
  end

  -- Only when the file is inside it: a buffer opened from elsewhere would
  -- otherwise be handed a root it has nothing to do with.
  local cwd = vim.fs.normalize(vim.fn.getcwd())
  if M.is_under(vim.api.nvim_buf_get_name(bufnr), cwd) then
    return cwd
  end

  return M.find_root(bufnr, config.root_markers)
end

return M
