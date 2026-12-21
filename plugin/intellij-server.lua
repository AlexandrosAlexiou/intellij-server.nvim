if vim.g.loaded_intellij_server then
  return
end
vim.g.loaded_intellij_server = true

vim.api.nvim_create_user_command("IntellijServerStart", function()
  require("intellij-server").start()
end, { desc = "Start IntelliJ LSP server for the current buffer" })

vim.api.nvim_create_user_command("IntellijServerStop", function()
  local process = require("intellij-server.process")
  -- A router-started server is not found by its command line (a unix socket
  -- since server 1.0.162): it is asked to stop.
  if require("intellij-server.connection").opts().mode == "router" then
    process.stop_router_servers(function()
      vim.notify("[intellij-server] Server stopped.", vim.log.levels.INFO)
    end)
  elseif process.kill_socket_server() then
    vim.notify("[intellij-server] Shared server stopped.", vim.log.levels.INFO)
  else
    vim.notify("[intellij-server] No shared server process found.", vim.log.levels.WARN)
  end
end, {
  desc = "Stop IntelliJ LSP client",
})

vim.api.nvim_create_user_command("IntellijServerRestart", function()
  local process = require("intellij-server.process")
  if require("intellij-server.connection").opts().mode == "router" then
    process.stop_router_servers(function()
      require("intellij-server").start()
    end)
    return
  end
  process.kill_socket_server()

  -- Restart once the old clients have actually stopped, not after a guess.
  process.await_clients_stopped(3000, function()
    require("intellij-server").start()
  end)
end, {
  desc = "Restart IntelliJ LSP client",
})

vim.api.nvim_create_user_command("IntellijServerInstall", function()
  require("intellij-server.installer").install()
end, { desc = "Download and install the IntelliJ LSP server" })

vim.api.nvim_create_user_command("IntellijServerUpdate", function()
  local installer = require("intellij-server.installer")
  -- Force reinstall
  vim.fn.delete(installer.install_dir() .. "/.version")
  installer.install()
end, { desc = "Force re-download the IntelliJ LSP server" })

vim.api.nvim_create_user_command("IntellijServerVersion", function()
  local v = require("intellij-server.version")
  local installer = require("intellij-server.installer")
  local status = installer.is_installed() and "installed" or "not installed"
  vim.notify(("intellij-server v%s (build %s) [%s]"):format(v.version, v.build, status))
end, { desc = "Show IntelliJ LSP server version info" })

vim.api.nvim_create_user_command("IntellijServerNewFile", function(cmd_opts)
  local template = cmd_opts.args ~= "" and cmd_opts.args or nil
  require("intellij-server.templates").create_file({ template = template })
end, { nargs = "?", desc = "Create a new file from IntelliJ template" })

vim.api.nvim_create_user_command("IntellijServerClean", function()
  local server = require("intellij-server")
  server.clean_and_restart()
end, { desc = "Clean the current project's IntelliJ server caches and restart" })

vim.api.nvim_create_user_command("IntellijServerBuildLog", function()
  require("intellij-server.build-log").open()
end, { desc = "Open the streamed IntelliJ import/build log" })

vim.api.nvim_create_user_command("IntellijServerBuild", function(cmd_opts)
  local client = vim.lsp.get_clients({ name = "intellij-server", bufnr = 0 })[1]
    or vim.lsp.get_clients({ name = "intellij-server" })[1]
  if not client then
    vim.notify("[intellij-server] not running", vim.log.levels.WARN)
    return
  end
  local uri = cmd_opts.args ~= "workspace" and vim.api.nvim_buf_get_name(0) ~= "" and vim.uri_from_bufnr(0) or nil
  require("intellij-server.build-log").build(client, uri)
end, {
  nargs = "?",
  complete = function()
    return { "workspace" }
  end,
  desc = "Build the current file's module on the server, or every module with `workspace`",
})

vim.api.nvim_create_user_command("IntellijServerLogs", function()
  require("intellij-server.process").show_logs()
end, { desc = "Open the IntelliJ server log and Neovim's LSP log" })

vim.api.nvim_create_user_command("IntellijServerRun", function(cmd_opts)
  local dap = require("intellij-server.dap")
  local main_class, args = dap.parse_run(cmd_opts.args)
  if not main_class then
    main_class = vim.fn.input("Main class: ")
    if main_class == "" then
      return
    end
  end
  dap.run_main({ mainClass = main_class, args = args, noDebug = not cmd_opts.bang })
end, {
  nargs = "*",
  bang = true,
  desc = "Run a main class with optional arguments (! to debug it) — requires nvim-dap",
})

vim.api.nvim_create_user_command("IntellijServerTest", function(cmd_opts)
  require("intellij-server.tests").run({
    scope = cmd_opts.args ~= "" and cmd_opts.args or "cursor",
    debug = cmd_opts.bang,
  })
end, {
  nargs = "?",
  bang = true,
  complete = function()
    return { "cursor", "file", "module" }
  end,
  desc = "Run the test at the cursor, or of the file or module (! to debug it) — requires nvim-dap",
})

vim.api.nvim_create_user_command("IntellijServerCoverage", function(cmd_opts)
  if cmd_opts.args == "clear" then
    require("intellij-server.coverage").clear()
    return
  end
  require("intellij-server.tests").run({ scope = cmd_opts.args ~= "" and cmd_opts.args or "cursor", coverage = true })
end, {
  nargs = "?",
  complete = function()
    return { "cursor", "file", "module", "clear" }
  end,
  desc = "Run the test at the cursor, or of the file or module, and show the lines it covered (clear removes the signs) — requires nvim-dap",
})

vim.api.nvim_create_user_command("IntellijServerGoToTest", function()
  require("intellij-server.tests").go_to_test()
end, { desc = "Go to the tests of the class at the cursor, or from a test to what it tests" })

vim.api.nvim_create_user_command("IntellijServerAttach", function(cmd_opts)
  require("intellij-server.dap").attach(cmd_opts.args)
end, { nargs = "?", desc = "Attach the debugger to a JVM on a JDWP port (default 5005)" })

vim.api.nvim_create_user_command("IntellijServerThreadDump", function()
  require("intellij-server.dap").thread_dump()
end, { desc = "Show the threads of the debug session and their stacks — requires nvim-dap" })

vim.api.nvim_create_user_command("IntellijServerHotSwap", function()
  require("intellij-server.dap").hot_swap()
end, { desc = "Build and reload the changed classes into the debugged program — requires nvim-dap" })

vim.api.nvim_create_user_command("IntellijServerFormat", function(cmd_opts)
  require("intellij-server").format({ async = cmd_opts.bang })
end, { bang = true, desc = "Format the buffer with IntelliJ's code-style engine (! to run async)" })

vim.api.nvim_create_user_command("IntellijServerLibraries", function(cmd_opts)
  require("intellij-server.libraries").open({ refresh = cmd_opts.bang })
end, { bang = true, desc = "Browse the project's External Libraries in oil (! to re-read the workspace)" })

vim.api.nvim_create_user_command("IntellijServerLicense", function(cmd_opts)
  require("intellij-server.licensing").command(cmd_opts.args)
end, {
  nargs = "*",
  complete = function(arg_lead, cmd_line)
    if #vim.split(cmd_line, "%s+", { trimempty = true }) > (arg_lead == "" and 1 or 2) then
      return {}
    end
    local names = vim.tbl_keys(require("intellij-server.licensing").subcommands)
    table.sort(names)
    return vim.tbl_filter(function(name)
      return vim.startswith(name, arg_lead)
    end, names)
  end,
  desc = "Show or activate the server license (status, login, logout, subscription, trial, code, server, authorize)",
})
