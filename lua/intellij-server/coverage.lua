--- Test coverage (server 1.0.245+), the VS Code extension's "Run with
--- Coverage":
---
---   intellij.jvm.resolveTestLaunch { …, profile = "coverage" }
---     -> launches that also carry `coverageData`, the file the run writes
---   intellij.jvm.loadTestCoverage { dataFiles, file }
---     -> { uri, lines: { range, covered, branches, coveredBranches }[], methods }[]
---        for the module of `file` and the modules it depends on
---
--- intellij-server.tests runs the launches; this module loads what they
--- measured and shows it: a sign on every line the server counted, a total in
--- a notification and a line per file in the build log. The server counts no
--- executions, only whether a line ran.
local M = {}

local NS = vim.api.nvim_create_namespace("intellij-server.coverage")

---@type table<string, table[]> file path -> its lines, of the last run
local files = {}

--- Put the signs of a buffer's file, if the last run measured it.
---@param bufnr integer
local function place(bufnr)
  vim.api.nvim_buf_clear_namespace(bufnr, NS, 0, -1)
  local count = vim.api.nvim_buf_line_count(bufnr)
  for _, line in ipairs(files[vim.api.nvim_buf_get_name(bufnr)] or {}) do
    local hl = not line.covered and "IntellijServerUncovered"
      or (line.coveredBranches or 0) < (line.branches or 0) and "IntellijServerPartlyCovered"
      or "IntellijServerCovered"
    -- A file edited since the run can be shorter than its report.
    if line.range.start.line < count then
      vim.api.nvim_buf_set_extmark(bufnr, NS, line.range.start.line, 0, { sign_text = "▎", sign_hl_group = hl, priority = 5 })
    end
  end
end

local function place_all()
  for _, bufnr in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(bufnr) then
      place(bufnr)
    end
  end
end

--- Remove the signs.
function M.clear()
  files = {}
  place_all()
end

--- Show the coverage of a run, replacing the one before.
---@param result table[] the answer of intellij.jvm.loadTestCoverage
---@param label string the run's
function M.show(result, label)
  -- Set here rather than at setup: a colorscheme loaded since would have cleared them.
  for name, link in pairs({ IntellijServerCovered = "Added", IntellijServerPartlyCovered = "Changed", IntellijServerUncovered = "Removed" }) do
    vim.api.nvim_set_hl(0, name, { default = true, link = link })
  end
  files = {}
  local covered, total, report = 0, 0, {}
  for _, file in ipairs(result) do
    local path = vim.uri_to_fname(file.uri)
    local lines = type(file.lines) == "table" and file.lines or {}
    files[path] = lines
    local hit = #vim.tbl_filter(function(line)
      return line.covered
    end, lines)
    covered, total = covered + hit, total + #lines
    if #lines > 0 then
      table.insert(report, ("%4d%%  %d/%d  %s"):format(math.floor(100 * hit / #lines), hit, #lines, vim.fn.fnamemodify(path, ":.")))
    end
  end
  place_all()
  vim.api.nvim_create_autocmd("BufReadPost", {
    group = vim.api.nvim_create_augroup("IntellijServerCoverage", { clear = true }),
    callback = function(args)
      place(args.buf)
    end,
  })

  if total == 0 then
    vim.notify(("[intellij-server] %s: the run measured no line"):format(label), vim.log.levels.WARN)
    return
  end
  table.sort(report) -- the percentage leads each line: the least covered file first
  local summary = ("%s: %d%% of lines covered (%d/%d in %d files)"):format(label, math.floor(100 * covered / total), covered, total, #report)
  local build_log = require("intellij-server.build-log")
  build_log.append({ ("── %s ──"):format(summary) })
  build_log.append(report)
  vim.notify("[intellij-server] " .. summary, vim.log.levels.INFO)
end

--- Load what a finished run measured, show it, and delete the run's data
--- files, as the VS Code client does.
---@param client vim.lsp.Client
---@param data_files string[] the `coverageData` of the run's launches
---@param uri string a file of the module to report
---@param label string the run's
function M.load(client, data_files, uri, label)
  local request = { dataFiles = data_files, file = uri }
  require("intellij-server.dap").execute_command(client, "intellij.jvm.loadTestCoverage", { request }, function(err, result)
    for _, file in ipairs(data_files) do
      vim.fn.delete(file)
    end
    if err or type(result) ~= "table" then
      vim.notify(("[intellij-server] %s: the coverage could not load: %s"):format(label, err or vim.inspect(result)), vim.log.levels.ERROR)
      return
    end
    M.show(result, label)
  end)
end

return M
