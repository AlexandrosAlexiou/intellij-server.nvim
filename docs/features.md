# Features

[Installation](installation.md) · [Configuration](configuration.md) · [Debugging](debugging.md) · [Troubleshooting](troubleshooting.md) · [README](../README.md)

## Commands

| Command | Description |
|---|---|
| `:IntellijServerInstall` | Download the server from JetBrains CDN |
| `:IntellijServerUpdate` | Force re-download the server |
| `:IntellijServerStart` | Start/attach the server for the current buffer |
| `:IntellijServerStop` | Stop all running server instances (socket mode: `:IntellijServerStop!` also kills the shared server) |
| `:IntellijServerRestart` | Restart the server (socket mode: `:IntellijServerRestart!` also restarts the shared server) |
| `:IntellijServerClean` | Clean the current project's caches and restart |
| `:IntellijServerVersion` | Show installed version info |
| `:IntellijServerLogs` | Open the server log and Neovim's LSP log |
| `:IntellijServerBuildLog` | Open the streamed import/build log (Maven downloads, compilation, …) |
| `:IntellijServerBuild [workspace]` | Build the current file's module on the server with its build tool, or every module; output in the build log (server 1.0.86+) |
| `:IntellijServerLibraries` | Browse dependency and JDK sources as an External Libraries tree in oil.nvim (`!` re-reads the workspace) |
| `:IntellijServerNewFile [template]` | Create a new file from an IntelliJ template |
| `:IntellijServerFormat` | Format the buffer with IntelliJ's code-style engine (`:IntellijServerFormat!` runs async) |
| `:IntellijServerRun [main.Class] [args...]` | Run a main class with program arguments (`:IntellijServerRun!` debugs it) |
| `:IntellijServerTest [cursor\|file\|module]` | Run the test at the cursor, or every test of the file or module (`:IntellijServerTest!` debugs them) |
| `:IntellijServerCoverage [cursor\|file\|module\|clear]` | Run the test at the cursor, or every test of the file or module, and mark the lines it covered; `clear` removes the marks (server 1.0.245+) |
| `:IntellijServerGoToTest` | Go to the tests of the class at the cursor, or from a test to the class it tests; several targets land in the quickfix list (server 1.0.162+) |
| `:IntellijServerAttach [port]` | Attach the debugger to a JVM over JDWP (default 5005) |
| `:IntellijServerHotSwap` | Build and reload the changed classes into the debugged program, without restarting it (server 1.0.245+) |
| `:IntellijServerThreadDump` | Show the threads of the debug session and their stacks in a scratch buffer (server 1.0.245+) |
| `:IntellijServerLicense [subcommand]` | Show the license (`status`, the default) or activate one: `login` (JetBrains Account, in the browser), `subscription`, `trial`, `code [activation code]`, `server [url]`, `authorize [address]` (finish a license server sign-in over SSH), `logout` |

## Standard LSP

Everything the server (v0.0.13) advertises is supported. Features marked *automatic* work through
Neovim's built-in LSP client with no configuration.

| Feature | How to use |
|---|---|
| Code completion | *automatic* — `<C-x><C-o>` or your completion plugin (nvim-cmp, blink.cmp) |
| Hover documentation | `K` / `vim.lsp.buf.hover()` |
| Go to definition | `gd` / `vim.lsp.buf.definition()` (works into decompiled JDK/library sources) |
| Go to implementation | `gri` / `vim.lsp.buf.implementation()` |
| Go to type definition | `vim.lsp.buf.type_definition()` |
| Find references | `grr` / `vim.lsp.buf.references()` |
| Document symbols | `gO` / `vim.lsp.buf.document_symbol()` |
| Workspace symbols | `vim.lsp.buf.workspace_symbol()` |
| Code actions & quick fixes | `gra` / `vim.lsp.buf.code_action()` |
| Rename | `grn` / `vim.lsp.buf.rename()` |
| Formatting (document) | `vim.lsp.buf.format()` |
| Diagnostics (pull) | *automatic* — `vim.diagnostic.*` |
| Signature help | `<C-s>` (insert mode) / `vim.lsp.buf.signature_help()` |
| Semantic tokens | *automatic* — IntelliJ-quality highlighting layered over treesitter; the server's overlapping tokens are flattened by the plugin, see below |
| Inlay hints | enabled on attach by the plugin — `inlay_hints = { enabled = false }` to opt out, or toggle with `vim.lsp.inlay_hint.enable()` |
| Folding range | wired on attach: `foldexpr = v:lua.vim.lsp.foldexpr()`, folds start open — `folding = { enabled = false }` to opt out; use `zc`/`zo`/`za` |
| Code lens | refreshed on attach and on edits by the plugin — run with `vim.lsp.codelens.run()`; includes the Run/Debug lenses above `main` methods and the Run Test / Debug Test lenses above tests when nvim-dap is available. VS Code codicon markup in titles is swapped for Nerd Font glyphs and lenses are aligned with the code they sit above (`icons`, `align`); `code_lens = { enabled = false }` to opt out |
| Tests | Java and Kotlin. `:IntellijServerTest` runs the test at the cursor, `:IntellijServerTest!` debugs it; `file` and `module` scopes, lenses above every test — see [Debugging](debugging.md#tests) |
| Refactoring prompts | choices a refactoring offers (where to initialize an extracted field, whether inlining removes the method) come as `vim.ui.select`; conflicts it finds as a confirm prompt plus the quickfix list — see below |
| Call hierarchy | `vim.lsp.buf.incoming_calls()` / `vim.lsp.buf.outgoing_calls()` |
| Type hierarchy | `vim.lsp.buf.typehierarchy("subtypes")` / `("supertypes")` |

Not provided by the server: go to declaration, range/on-type formatting, selection range.

## Refactoring prompts (the server's own protocol)

IntelliJ's refactorings and intentions ask questions mid-way that LSP has no
message for, so the server defines its own. The plugin opts in to them (one
experimental client capability each since server 1.0.162, as the VS Code
extension declares) and answers each with the Neovim equivalent:

| Server message | What it is | Neovim |
|---|---|---|
| `intellij/chooseAction` | a code action with several outcomes — *Extract to field* asks where to initialize it, *Inline method* whether to inline all usages and remove the method | `vim.ui.select` (kind `intellij_action`); the pick continues the action, cancelling drops it |
| `intellij/showConflicts` | a refactoring found problems (a private member becoming inaccessible) and asks whether to go ahead | a confirm prompt with the conflicts, which also land in the quickfix list for `:copen` afterwards |
| `intellij/runEditorCommand` | an edit that wants the editor to follow up: start a rename on the new name, open completion, show parameter hints | `vim.lsp.buf.rename()`, LSP completion, `vim.lsp.buf.signature_help()` |
| `intellij/copyToClipboard` | an action that produces text instead of an edit | the `+` and `"` registers |
| `intellij/editOptions` | an action that needs options first — *Bind method parameters to fields* asks which parameters | a numbered menu of the options: a number changes that option, the last entry submits, anything else cancels the action |

The inspection actions (*Inspection '…'…* → *Disable inspection*, server
1.0.162+) change the project's inspection profile,
`.idea/inspectionProfiles/Project_Default.xml`. The plugin saves that file as
soon as the server has edited it, which is when the server applies it; the
profile is the one the IDE uses for the project.

Actions are also requested lazily (`lazyIntentions`), so a code action list
is cheap to compute and the choice above is only asked for the action you run.

## Package navigation (go to definition on a package)

Asking for the definition of a package name — the `org.pkl.core` in a `package`
or `import` statement — makes the server answer with the directories that make
up that package: one per source root, repeated once per package fragment.
Neovim has nothing to show for a directory, so plain `vim.lsp.buf.definition()`
either opens an empty buffer named after the path, or, once there is more than
one location, fills the quickfix list with dozens of entries that all read
`pkl-core/src/test/kotlin/org/pkl/core|1 col 1|`.

The plugin takes those answers out of Neovim's hands, so `gd` can stay mapped to
plain `vim.lsp.buf.definition()` and nothing has to change in your LSP config:

- duplicate locations are collapsed, so a package comes down to one entry per
  source root instead of one per fragment;
- an answer that is nothing but directories is opened as a listing directly, in
  [oil.nvim](https://github.com/stevearc/oil.nvim) (or with `:edit`, i.e. netrw,
  when oil is not installed), leaving a jumplist entry so `<C-o>` comes back;
- when more than one source root is left (`src/main` and `src/test` of the same
  package), `vim.ui.select` asks which one first. Cancelling does nothing, in
  silence.

The prompt is drawn by whatever `vim.ui.select` you already use — snacks,
dressing, telescope, fzf-lua — so it matches the rest of your editor, and falls
back to Neovim's built-in numbered list when there is none. It is tagged
`kind = "intellij_package"`, for a layout or formatter of its own.

No location for a directory is ever handed back to Neovim, which is what keeps it
from opening a buffer for the path — an empty buffer that oil, being lazy-loaded
in most configurations, then adopts halfway through the jump and reports as an
unsaved listing.

This only touches directories the server answered with; browsing directories any
other way is left to your file explorer. Set `navigation = { enabled = false }`
to opt out.

A mixed answer — directories plus real declarations — is left to Neovim's usual
behaviour: jump when there is one location, quickfix list when there are more.

`vim.lsp.buf.definition()` hands the client its own callback, so this cannot live
in a `textDocument/definition` entry in `handlers` — the plugin wraps the request
on its own client instead, which leaves every other LSP client alone. It covers
`textDocument/definition`, `typeDefinition`, `declaration` and `implementation`.

## External Libraries

`:IntellijServerLibraries` opens the IDE's External Libraries node in
[oil.nvim](https://github.com/stevearc/oil.nvim): one directory per library of
the imported project, plus the project JDK as `< 25.0.4 >`. Browse it like any
oil listing and open a file with `<CR>`. Files open as the same `jar://` buffers
go to definition produces, so highlighting, hover and navigation work inside
them.

From a library file, the command opens on that file's directory with the
cursor on it. `-` walks up to the library list, and from there to the project
directory. `:IntellijServerLibraries!` re-reads the workspace, and listing the
top level again does the same, so a re-import shows up.

### In the snacks explorer

With [snacks.nvim](https://github.com/folke/snacks.nvim)'s explorer, the
project root gets an **External Libraries** node below its files, as in the
IDE's Project view. Expand it with `l` or `<CR>` to see the libraries and the
JDK, then their packages and files. `h` collapses, `<CR>` on a file opens it in
the main window, and the preview shows it. Opening a library file any other
way, such as with go to definition, reveals it under the node when the
explorer follows the current file. Add, delete, rename, move, copy and paste
refuse on library rows. Set `libraries = { explorer = false }` to hide the
node.

The node appears when the explorer's directory is inside a project the server
has open. Searching in the explorer covers project files only.

### How the tree is shown

Each library's classes and sources archives are shown as one tree:

- a class with a matching source file is shown as the source only, because the
  server decompiles classes to signature stubs without method bodies;
- inner classes (`Outer$Inner.class`) are hidden;
- chains of single-child packages are folded into one entry, as in the IDE
  (`org.springframework`). Set `libraries = { compact_packages = false }` to
  keep one directory per segment;
- the JDK shows `lib/src.zip` when it is installed, and the class list of
  `lib/modules` otherwise.

### How it works

The server has no request that lists libraries or archive contents. Its `exportWorkspace` command writes the imported workspace model,
with each library's class and source roots, to a `workspace.json` in Neovim's
cache directory. The plugin reads that and lists archive entries locally with
`unzip` (or `tar`), and with the JDK's `jimage`. The server's `decompile`
command then serves any entry of those archives.

Limits:

- the tree needs a local server, since the server writes `workspace.json` on
  its own machine;
- the server returns no file content until indexing finishes;
- only archives in the workspace model can be opened, so a jar outside the
  project's dependencies cannot be;
- the server rejects breakpoints in library files.

## Completion insertion fix

Some completion items do not carry the inserted text. They come with an empty
`textEdit` plus a `jetbrains.java.completion.apply` /
`jetbrains.kotlin.completion.apply` command, and the server applies the real
text + caret afterwards via `workspace/applyEdit` and `window/showDocument`.
VS Code's client inserts nothing on accept and lets the command do the work, so
it just works there. Neovim frontends (builtin completion, nvim-cmp, blink.cmp)
insert the item text *and* run the command, so the server's edit lands on top
and the caret ends up mid-identifier (accepting `App` produces `Ap|p`).

Since server 0.0.12, ordinary Java items (classes with their import, members,
…) instead carry a real snippet `textEdit` and no command, and
`completionItem/resolve` echoes the item unchanged. Those are passed through
as they are.

The plugin fixes this automatically by making Neovim behave like the VS Code
client: it turns the client's own insertion into a no-op and keeps the apply
command, so the server performs the real insertion. You get the full
behaviour (text, **auto-import**, parentheses and caret) in every completion
engine (builtin completion, nvim-cmp, blink.cmp). No configuration required.

> [!NOTE]
> This relies on the frontend executing the completion item's `command` (builtin,
> nvim-cmp and blink.cmp all do). The proper fix is still upstream returning a
> real `textEdit`.

> [!TIP]
> Since the server inserts brackets itself (e.g. `firstOrNull { }`), disable your
> frontend's client-side auto-brackets for these filetypes or you'll get an extra
> trailing `()`. For blink.cmp:
>
> ```lua
> completion = {
>   accept = { auto_brackets = { blocked_filetypes = { "java", "kotlin" } } },
> }
> ```
>
> For nvim-cmp + nvim-autopairs, don't wire `cmp.event:on("confirm_done", ...)`
> for these filetypes (use its `filetypes` blocklist).

## Live template indentation fix

Live template completions (`sout`, `fori`, `psvm`, …) are the one case where
the server sends a real snippet `textEdit` — but pre-formatted with *absolute*
indentation in the server's own code style (4 spaces, spaces only, ignoring
even the project's `.editorconfig`). Applied verbatim, a `sout` in a 2-space or
tab-indented buffer gains extra leading spaces or has its tabs replaced.

The plugin rewrites these edits into the standard relative snippet form: the
buffer's existing leading whitespace is kept, and inner lines use `\t` per
indent level, which `vim.snippet` (used by builtin completion, nvim-cmp and
blink.cmp) materializes according to `'shiftwidth'`/`'expandtab'`. Template
expansions follow your buffer's indentation. No configuration required.

The rewritten edits are remembered per item by the edit the server sent, so
`completionItem/resolve` can hand the same rewrite back. Keying them by label,
as an earlier version did, mixed up same-named items: on a fresh indented line
every `List` the server offers (`java.util.List`, `RequiresNonNull.List`,
`NotNull.List`, …) shares the label `List`, and accepting any of them inserted
the text of the last one.

## Semantic token overlap fix

The server reports every prefix of a qualified name as its own token, nested
rather than side by side. `import org.pkl.parser.syntax.Expr.AmendsExpr;` comes
back as six tokens that all start at the same column: the whole name as a
`class`, the enclosing `org.pkl.parser.syntax.Expr` as a `class`, then
`org.pkl.parser.syntax`, `org.pkl.parser`, `org.pkl` and `org` as `namespace`.

Neovim sets one extmark per token and gives them all the same priority, so
where several start at the same column the winner comes down to extmark
ordering, which is not stable. Imports of nested classes are the case with two
overlapping `class` tokens, and those lines flip between a namespace-coloured
package with a typed tail and the whole name in the class colour as unrelated
edits land. On `ParserImpl.java` in the pkl repo, 16 of 71 import lines
alternated between the two renderings.

The plugin rewrites each response as the non-overlapping cover the nesting
describes: the innermost token owns every column it spans, and an enclosing
token keeps only the columns no inner token claims. Highlighting then matches
the resolved symbols and stays put. No configuration required.

## Formatting

The server formats with IntelliJ's code-style engine (whole document only):

```vim
:IntellijServerFormat   " synchronous
:IntellijServerFormat!  " async
```

or from Lua, `require("intellij-server").format({ async = true })`, which wraps:

```lua
vim.lsp.buf.format()
-- or, to be explicit when multiple LSP clients are attached:
vim.lsp.buf.format({ name = "intellij-server" })
```

A keymap example for `on_attach`:

```lua
on_attach = function(client, bufnr)
  vim.keymap.set({ "n", "v" }, "<leader>fi", function()
    require("intellij-server").format({ async = true })
  end, { buffer = bufnr, desc = "Format buffer with IntelliJ" })
end,
```

If you use [conform.nvim](https://github.com/stevearc/conform.nvim), the LSP formatter is used
whenever no CLI formatter is configured for the filetype (`lsp_format = "fallback"`), or you can
select it explicitly:

```lua
require("conform").setup({
  formatters_by_ft = {
    java = { lsp_format = "prefer" },
    kotlin = { lsp_format = "prefer" },
  },
})
```

There are no formatting-related LSP settings. Customize the style per project via
`.editorconfig` using IntelliJ's `ij_java_*` / `ij_kotlin_*` properties, exactly like the IDE. See
[Code style](code-style.md) for the full property list and common recipes (for example, stopping `import java.util.*;`).

## File Templates

`:IntellijServerNewFile` creates new files using IntelliJ's template engine. Available templates:

**Kotlin:** Class, File, Interface, Data Class, Enum, Annotation, Object
**Java:** Class, Interface, Record, Enum, Annotation, Exception

Templates are interpolated server-side via `workspace/executeCommand("interpolateFileTemplate")` with fallback to local variable substitution.
