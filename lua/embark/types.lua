---@meta
-- Type definitions only; never required at runtime. See README "Adapter contract".

---@alias embark.Add fun(key: string, label: string, fn: fun())

---@class embark.Action
---@field key string
---@field label string
---@field fn fun()

--- A group of actions. Groups run in ascending `order` (default 50; built-ins
--- start at 100). The first action registered for a key wins.
---@class embark.Provider
---@field name string registering the same name again replaces the provider
---@field order? integer
---@field match? fun(ctx: table): any truthy when the provider applies (default: always)
---@field acts fun(add: embark.Add, ctx: table)

---@class embark.Target
---@field name string
---@field order? integer
---@field detect fun(found: table<string, embark.Found>): embark.Found? `found`: targets detected so far
---@field open? fun(found: embark.Found) default action, used by dwim

---@class embark.Found
---@field label string shown in the menu prompt

---@class embark.Become
---@field key string
---@field source string picker source name, as understood by the adapter
---@field live? boolean the query is the live search, not the fuzzy pattern

---@class embark.Extension
---@field targets? embark.Target[]
---@field selection? embark.Provider[] ctx: embark.SelectionCtx
---@field point? embark.Provider[] ctx: embark.PointCtx
---@field picker? embark.Provider[] ctx: embark.PickerCtx
---@field files? embark.Provider[] ctx: embark.FilesCtx
---@field become? embark.Become[]

---@class embark.Opts: embark.Extension
---@field adapter? string|embark.Adapter name under embark.adapters, or a table (default "vim_select")
---@field explorer? string|embark.Explorer
---@field extensions? embark.Extension[]
---@field collect? { max: integer } number of collections to keep (default 20)
---@field prompter? embark.Prompter default "keys"

---@class embark.SelectionCtx
---@field text string
---@field first_line string

---@class embark.PointCtx
---@field word string word under the cursor, "" if none
---@field lnum integer 1-based cursor line
---@field buf integer
---@field is_file boolean the buffer is a normal file buffer
---@field targets table<string, embark.Found> detected targets by name
---@field on_target boolean `targets` is not empty: symbol/word actions don't apply

---@class embark.PickerCtx
---@field picker embark.PickerHandle
---@field source? string
---@field item embark.Item current item
---@field sel embark.Item[] marked items, or just the current one
---@field multi boolean more than one item in `sel`
---@field run fun(name: string): fun() run a picker action on the still open picker
---@field after_close fun(fn: fun()): fun() close the picker, then call `fn`

---@class embark.FilesCtx
---@field session embark.ExplorerSession
---@field sel embark.Entry[]
---@field files embark.Entry[] entries of `sel` that are not directories
---@field entry embark.Entry first entry of `sel`
---@field multi boolean
---@field dir string directory of `entry` (itself if it is a directory)
---@field after_close fun(fn: fun()): fun() leave the explorer, then call `fn`

---@class embark.Hooks
---@field before fun(cancel: boolean) after the menu closed, before the action runs
---@field after fun() after the action ran, or on cancel

--- How a menu starts: "keys" runs an action by its key, "search" filters by name.
---@alias embark.Prompter "keys"|"search"

---@class embark.MenuRequest
---@field prompt string
---@field actions embark.Action[]
---@field prompter embark.Prompter
---@field select? function vim.ui.select to use; set by explorers that must track it

---@class embark.Adapter
---@field menu? fun(req: embark.MenuRequest, on_choice: fun(action?: embark.Action))
---@field select? fun(items: any[], opts: { prompt: string, format_item: fun(item: any): string }, on_choice: fun(item?: any))
---@field notify? fun(msg: string, level: integer)
---@field copy? fun(text: string)
---@field confirm? fun(msg: string): boolean
---@field delete_buffer? fun(buf: integer) drop a buffer whose file is gone
---@field rename_file? fun(from: string, to: string, on_done: fun(ok: boolean))
---@field finder? embark.Finder
---@field picker? embark.PickerAdapter
---@field extension? embark.Extension actions shipped with the adapter
---@field action? any calls act(), in the form the picker's key config takes

---@class embark.Finder
---@field grep? fun(opts: { search?: string, regex?: boolean, cwd?: string, dirs?: string[] })
---@field grep_word? fun(word: string)
---@field files? fun(opts: { cwd?: string })
---@field lines? fun(pattern: string)
---@field lsp? fun(kind: "definitions"|"references"|"implementations"|"type_definitions")

---@class embark.PickerAdapter
---@field wrap fun(raw: any): embark.PickerHandle
---@field open fun(source: string, opts: { query: string, cwd?: string, live?: boolean })
---@field open_collection fun(c: embark.Collection) must re-read `c.items` on refresh

---@class embark.PickerHandle
---@field raw any the UI's own picker object
---@field source? string
---@field query string
---@field cwd string
---@field lists_files boolean items stand for files, so deleting them makes sense
---@field collection? embark.Collection collection being shown
---@field normalize fun(raw_item: any): embark.Item
---@field selected fun(): embark.Item[] marked items, falling back to the current one
---@field items fun(): any[] all raw items
---@field run fun(name: string) "open" "split" "vsplit" "tab" "qflist" "qflist_all" "bufdelete" "git_checkout" "git_branch_del" "git_stage" "git_restore", or a UI-specific name
---@field close fun()
---@field refresh fun() clear marks and re-run the finder
---@field hold fun(): embark.Hooks keep the picker usable while the menu is up
---@field snapshot fun(): any opaque data `open_collection` needs to look like this picker

--- What an item stands for, when it is more than a file. Actions for these kinds
--- are in adapters/sources.lua.
---@alias embark.ItemKind
---| "buffer" has `buf`
---| "commit" `name` is the hash
---| "branch"
---| "git_change" a file in `git status`
---| "diagnostic" `name` is the message
---| "symbol"
---| "help" `name` is the tag
---| "keymap" `name` is the lhs
---| "match" a line found by grep

---@class embark.Item
---@field kind? embark.ItemKind
---@field name? string see embark.ItemKind; may be missing for "diagnostic" and "symbol"
---@field text string
---@field path? string absolute path
---@field buf? integer
---@field pos? integer[] (1,0)-indexed position
---@field index? integer position in the list
---@field raw any the UI's own item

---@class embark.Collection
---@field title string
---@field items any[] raw items
---@field snapshot any
---@field time integer epoch seconds

---@class embark.Explorer
---@field open fun(dir: string)
---@field session fun(): embark.ExplorerSession

---@class embark.ExplorerSession
---@field entries embark.Entry[]
---@field enter fun() open the entry under the cursor
---@field leave fun() close the explorer and focus the window it was opened from
---@field refresh fun()
---@field hooks embark.Hooks
---@field select? function see embark.MenuRequest

---@class embark.Entry
---@field path string
---@field name string
---@field is_dir boolean
