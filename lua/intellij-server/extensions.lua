--- The server's own additions to LSP: the `intellij/*` notifications and
--- requests it sends to a client that declared the experimental capability of
--- each (see intellij-server.start; the VS Code extension always does), plus
--- the import status it reports to every client.
---
--- Each one is something an IDE would do for the server mid-feature: run an
--- editor action after an edit, let the user choose between the ways a
--- refactoring can go, confirm it despite conflicts, put text on the
--- clipboard, fill in the options of an action.
---
---   intellij/runEditorCommand      editor action to run after an edit (notification)
---   intellij/chooseAction          pick one of several continuations (notification)
---   intellij/showConflicts         go ahead despite conflicts? (request)
---   intellij/copyToClipboard       text for the clipboard (notification)
---   intellij/editOptions           the options an action asks for first (request)
---   intellij/workspaceImportStatus folders the server will not import (notification)
---   intellij/workspaceImportState  import phase per folder (notification)
local M = {}

local function notify(msg, level)
  vim.notify("[intellij-server] " .. msg, level or vim.log.levels.WARN)
end

-- intellij/runEditorCommand -------------------------------------------------

--- Some ModCommands drive the editor instead of changing the document — an
--- "introduce variable" quick fix applies its edit, then asks the editor to
--- start an inline rename on the new name. LSP cannot express that (a server
--- cannot send workspace/executeCommand to a client), so the server sends a
--- VS Code command id and the client runs the equivalent. The server emits
--- exactly these ids (language-server.api.features.impl.common).
---@type table<string, fun(arguments: any[])>
M.editor_commands = {
  ["editor.action.rename"] = function()
    vim.lsp.buf.rename()
  end,
  ["editor.action.triggerParameterHints"] = function()
    vim.lsp.buf.signature_help()
  end,
  -- Start LSP completion at the cursor. The edit leaves normal mode behind
  -- the inserted text: enter insert mode there first, then complete.
  ["editor.action.triggerSuggest"] = function()
    if vim.fn.mode() ~= "i" then
      vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("a", true, false, true), "n", false)
    end
    vim.schedule(function()
      local completion = vim.lsp.completion
      if completion and completion.get then
        completion.get()
      else
        vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("<C-x><C-o>", true, false, true), "n", false)
      end
    end)
  end,
}

local reported_commands = {}

---@param params { command: string, arguments?: any[] }
local function run_editor_command(params)
  if type(params) ~= "table" or type(params.command) ~= "string" then
    return
  end
  local run = M.editor_commands[params.command]
  if not run then
    if not reported_commands[params.command] then
      reported_commands[params.command] = true
      notify(("server asked for editor command %q, which has no Neovim equivalent yet"):format(params.command))
    end
    return
  end
  -- The notification follows the workspace/applyEdit it belongs to; run after
  -- that edit has landed in the buffer.
  vim.schedule(function()
    local ok, err = pcall(run, params.arguments or {})
    if not ok then
      notify(("editor command %s failed: %s"):format(params.command, tostring(err)), vim.log.levels.ERROR)
    end
  end)
end

-- intellij/chooseAction -----------------------------------------------------

--- A ModCommand or refactoring that can go several ways — where to initialize
--- an extracted field, whether inlining a method removes it — stops and sends
--- its options; running the chosen one's command continues it. With
--- `lazyIntentions` on, the server resolves the action only once it is run,
--- so the choice arrives here instead of inside the code action.
---@param params { title: string, entries: { name: string, command: lsp.Command }[] }
---@param ctx lsp.HandlerContext
local function choose_action(params, ctx)
  local client = vim.lsp.get_client_by_id(ctx.client_id)
  if not client or type(params) ~= "table" or type(params.entries) ~= "table" then
    return
  end
  vim.ui.select(params.entries, {
    prompt = params.title,
    kind = "intellij_action",
    format_item = function(entry)
      return entry.name
    end,
  }, function(entry)
    if entry and entry.command then
      client:exec_cmd(entry.command)
    end
  end)
end

-- intellij/showConflicts ----------------------------------------------------

--- A refactoring found problems — inlining would move a call where a private
--- member is not accessible — and asks whether to go ahead anyway. This is a
--- request the server waits on, and Neovim answers server requests from the
--- handler's return value, so the question is a blocking confirm(). The
--- conflicts go to the quickfix list to be visited afterwards.
---@param params { title: string, conflicts: { messages: string[], location?: lsp.Location }[], continueLabel: string, cancelLabel: string }
---@return { decision: "continue"|"cancel" }
local function show_conflicts(params)
  local items, lines = {}, {}
  for _, conflict in ipairs(params.conflicts or {}) do
    local text = table.concat(vim.tbl_map(vim.trim, conflict.messages or {}), " ")
    local item = { text = text }
    local where = ""
    if conflict.location then
      item.filename = vim.uri_to_fname(conflict.location.uri)
      item.lnum = conflict.location.range.start.line + 1
      item.col = conflict.location.range.start.character + 1
      where = ("%s:%d: "):format(vim.fn.fnamemodify(item.filename, ":t"), item.lnum)
    end
    table.insert(items, item)
    table.insert(lines, where .. text)
  end
  vim.fn.setqflist({}, " ", { title = params.title, items = items })

  local shown = vim.list_slice(lines, 1, 8)
  if #lines > #shown then
    table.insert(shown, ("… and %d more (:copen)"):format(#lines - #shown))
  end
  local choice = vim.fn.confirm(
    params.title .. "\n\n" .. table.concat(shown, "\n"),
    ("&%s\n&%s"):format(params.continueLabel or "Continue", params.cancelLabel or "Cancel"),
    2
  )
  return { decision = choice == 1 and "continue" or "cancel" }
end

-- intellij/copyToClipboard --------------------------------------------------

---@param params { content: string }
local function copy_to_clipboard(params)
  if type(params) ~= "table" or type(params.content) ~= "string" then
    return
  end
  vim.fn.setreg("+", params.content)
  vim.fn.setreg('"', params.content)
end

-- intellij/editOptions ------------------------------------------------------

--- The controls of a form that hold a value, in display order. The server
--- sends the components of an IntelliJ options pane, nested in groups, tabs
--- and under checkboxes; the menu below is flat.
---@param components table[]?
---@param fields table[]
local function collect_fields(components, fields)
  for _, component in ipairs(components or {}) do
    if component.bindId then
      table.insert(fields, component)
    end
    for _, column in ipairs(component.columns or {}) do
      table.insert(fields, { kind = "stringList", bindId = column.bindId, label = vim.trim((component.label or "") .. " " .. (column.name or "")) })
    end
    collect_fields(component.children, fields)
    collect_fields(component.checkboxes, fields)
    for _, tab in ipairs(component.tabs or {}) do
      collect_fields(tab.children, fields)
    end
  end
end

--- An action that needs options first — which parameters become fields, the
--- name and visibility of what it generates — sends a form: its controls and
--- the value of each under its `bindId`. Like showConflicts this is a request
--- the server waits on, so the form is a blocking menu: a number changes that
--- option, the last one submits, anything else cancels the action. The server
--- sends the form again with `errors` when a value is not valid.
---@param params { title: string, components: table[], values: table<string, any>, errors?: table<string, string>, okLabel: string }
---@return { values?: table<string, any> }
local function edit_options(params)
  local values = params.values or vim.empty_dict()
  local fields = {}
  collect_fields(params.components, fields)
  while true do
    local lines, actions = { params.title }, {}
    local function row(text, action)
      table.insert(actions, action)
      table.insert(lines, ("%d. %s"):format(#actions, text))
    end
    for _, field in ipairs(fields) do
      local id, kind = field.bindId, field.kind or "checkbox" -- a checkbox of a panel comes without its kind
      local problem = (params.errors or {})[id]
      local label = (field.label or vim.trim((field.prefix or "") .. " " .. (field.suffix or ""))) .. (problem and ("  ← " .. problem) or "")
      if kind == "checkbox" then
        row(("[%s] %s"):format(values[id] == true and "x" or " ", label), function()
          values[id] = values[id] ~= true
        end)
      elseif kind == "radioButton" then
        -- The buttons of a group share the bindId (server 1.0.245+); the value is the key of the chosen one.
        row(("(%s) %s"):format(values[id] == field.key and "x" or " ", label), function()
          values[id] = field.key
        end)
      elseif kind == "multiSelector" then
        -- The value is the indexes of the selected elements.
        for index, element in ipairs(field.elements or {}) do
          local selected = vim.list_contains(values[id] or {}, index - 1)
          row(("[%s] %s%s"):format(selected and "x" or " ", element.text, index == 1 and problem and ("  ← " .. problem) or ""), function()
            if not field.multiple then
              values[id] = { index - 1 }
            elseif selected then
              values[id] = vim.tbl_filter(function(other)
                return other ~= index - 1
              end, values[id])
            else
              values[id] = vim.list_extend({ index - 1 }, values[id] or {})
              table.sort(values[id])
            end
          end)
        end
      elseif kind == "dropdown" then
        local current = vim.iter(field.options):find(function(option)
          return option.key == values[id]
        end)
        row(("%s: %s"):format(label, current and current.label or ""), function()
          local choices = { label }
          for index, option in ipairs(field.options) do
            table.insert(choices, ("%d. %s"):format(index, option.label))
          end
          local option = field.options[vim.fn.inputlist(choices)]
          values[id] = option and option.key or values[id]
        end)
      else
        -- shortcut: a list is edited as one comma-separated line, so an entry cannot hold a comma; give it its own menu if one has to.
        local list = kind == "stringList"
        local shown = list and table.concat(values[id] or {}, ", ") or tostring(values[id] == nil and "" or values[id])
        row(("%s: %s"):format(label, shown), function()
          local text = vim.fn.input({ prompt = label .. ": ", default = shown, cancelreturn = shown })
          if list then
            values[id] = vim.split(text, "%s*,%s*", { trimempty = true })
          else
            values[id] = kind == "number" and tonumber(text) or text
          end
        end)
      end
    end
    table.insert(lines, ("%d. %s"):format(#actions + 1, params.okLabel or "OK"))

    local choice = vim.fn.inputlist(lines)
    if choice == #actions + 1 then
      return { values = values }
    elseif not actions[choice] then
      return vim.empty_dict()
    end
    actions[choice]()
  end
end

-- workspace/applyEdit -------------------------------------------------------

--- The inspection actions (server 1.0.162+: "Disable inspection", an
--- inspection's options) edit the project's inspection profile,
--- .idea/inspectionProfiles/*.xml, and the server reads that file from disk.
--- Neovim applies an edit to a buffer and leaves it unsaved — for a file
--- nobody has open, a hidden one — so the action would change nothing. Save
--- the profile once the edit is in.
---@param params lsp.ApplyWorkspaceEditParams
---@param ctx lsp.HandlerContext
local function apply_edit(err, params, ctx)
  local response = vim.lsp.handlers["workspace/applyEdit"](err, params, ctx)
  for _, change in ipairs(vim.tbl_get(params, "edit", "documentChanges") or {}) do
    local uri = change.textDocument and change.textDocument.uri
    if uri and uri:find("/%.idea/inspectionProfiles/[^/]+%.xml$") then
      vim.api.nvim_buf_call(vim.uri_to_bufnr(uri), function()
        vim.cmd("silent! write")
      end)
    end
  end
  return response
end

-- intellij/workspaceImportStatus --------------------------------------------

--- Workspace folders whose import the server will not start on its own —
--- because more than one build system claims the folder (`reason =
--- "ambiguousBuildSystem"`, a pom.xml next to a build.gradle) — with the
--- candidate tools. VS Code shows a "Choose Build Tool…" prompt; here the
--- choice is made in the setup config.
---@param folder { folderUri: string, reason: string, candidates: string[], dismissed: boolean }
local function describe_blocked(folder)
  local path = vim.fn.fnamemodify(vim.uri_to_fname(folder.folderUri), ":~")
  local candidates = table.concat(folder.candidates or {}, ", ")
  local msg = ("Project import of %s is blocked (%s)"):format(path, folder.reason)
  if candidates ~= "" then
    msg = msg .. (": %s can import it"):format(candidates)
  end
  if folder.reason == "ambiguousBuildSystem" then
    msg = msg
      .. (".\nPick one in setup(): build_tools = { [%q] = %q } (or an explicit `projects` entry), then :IntellijServerRestart"):format(
        path,
        (folder.candidates or {})[1] or "gradle"
      )
  end
  return msg
end

local reported_folders = {}

---@param params { blockedFolders?: table[] }
local function import_status(params)
  if type(params) ~= "table" or type(params.blockedFolders) ~= "table" then
    return
  end
  local current = {}
  for _, folder in ipairs(params.blockedFolders) do
    if type(folder) == "table" and folder.folderUri then
      current[folder.folderUri] = true
      if not reported_folders[folder.folderUri] then
        reported_folders[folder.folderUri] = true
        notify(describe_blocked(folder))
      end
    end
  end
  -- A folder that is no longer blocked may be reported again if it comes back.
  for uri in pairs(reported_folders) do
    if not current[uri] then
      reported_folders[uri] = nil
    end
  end
end

-- intellij/workspaceImportState ---------------------------------------------

--- `{ phase: "IN_PROGRESS"|"FINISHED", folders: { folderUri, tool, status }[] }`,
--- also available as a request. Test discovery only works once the import is
--- done, so its end is when the test lenses can first be computed: refresh
--- the lenses of every attached buffer, as if the server had asked for it.
---@param params { phase: string }
---@param ctx lsp.HandlerContext
local function import_state(params, ctx)
  if type(params) ~= "table" or params.phase == "IN_PROGRESS" then
    return
  end
  vim.lsp.handlers["workspace/codeLens/refresh"](nil, nil, ctx)
end

--- LSP handlers for the client config.
---@return table<string, lsp.Handler>
function M.handlers()
  return {
    ["intellij/runEditorCommand"] = function(_, params)
      run_editor_command(params)
    end,
    ["intellij/chooseAction"] = function(_, params, ctx)
      choose_action(params, ctx)
    end,
    ["intellij/showConflicts"] = function(_, params)
      return show_conflicts(params)
    end,
    ["intellij/copyToClipboard"] = function(_, params)
      copy_to_clipboard(params)
    end,
    ["intellij/editOptions"] = function(_, params)
      return edit_options(params)
    end,
    ["workspace/applyEdit"] = apply_edit,
    ["intellij/workspaceImportStatus"] = function(_, params)
      import_status(params)
    end,
    ["intellij/workspaceImportState"] = function(_, params, ctx)
      import_state(params, ctx)
    end,
  }
end

return M
