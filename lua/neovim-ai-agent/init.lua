--- TODO: I would like to clean up this file.  I will probably need to create a
--- task for me to do in the future to make this a bit more clean and only have
--- stuff that makes sense for the api to be in here... but for now.. ia m sorry
local Logger = require("neovim-ai-agent.logger.logger")
local Tracking = require("neovim-ai-agent.state.tracking")
local Level = require("neovim-ai-agent.logger.level")
local ops = require("neovim-ai-agent.ops")
local Window = require("neovim-ai-agent.window")
local select_window = require("neovim-ai-agent.window.select-window")
local StatusWindow = require("neovim-ai-agent.window.status-window")
local Prompt = require("neovim-ai-agent.prompt")
local State = require("neovim-ai-agent.state")
local Extensions = require("neovim-ai-agent.extensions")
local Agents = require("neovim-ai-agent.extensions.agents")
local Providers = require("neovim-ai-agent.providers")
local QFix = require("neovim-ai-agent.ops.qfix")

---@param path_or_rule string | neovim_ai_agent.Agents.Rule
---@return neovim_ai_agent.Agents.Rule | string
local function expand(path_or_rule)
  if type(path_or_rule) == "string" then
    return vim.fn.expand(path_or_rule)
  end
  return {
    name = path_or_rule.name,
    path = vim.fn.expand(path_or_rule.path),
  }
end

--- @param opts neovim_ai_agent.ops.Opts?
--- @return neovim_ai_agent.ops.Opts
local function process_opts(opts)
  opts = opts or {}
  for i, rule in ipairs(opts.additional_rules or {}) do
    local r = expand(rule)
    assert(
      type(r) ~= "string",
      "broken configuration.  additional_rules must never be a string"
    )
    opts.additional_rules[i] = r
  end
  return opts
end

--- @class neovim_ai_agent.Completion
--- @docs included
--- @field source "cmp" | "blink" | nil
--- @field custom_rules string[]
--- @field files neovim_ai_agent.Files.Config?

--- @class neovim_ai_agent.Options
--- @docs base
--- @field logger? neovim_ai_agent.Logger.Options
--- @field model? string
--- @field in_flight_options? neovim_ai_agent.StatusWindow.Opts
--- @field md_files? string[]
--- @field provider? neovim_ai_agent.Providers.BaseProvider
--- @field provider_extra_args? string[]
--- extra arguments appended to the provider command.  Dangerous flags that
--- bypass permission prompts (see provider capabilities) are opt-in here
--- @field provider_timeout? number
--- milliseconds before a provider process is killed; nil means no timeout
--- @field display_errors? boolean
--- @field auto_add_skills? boolean
--- @field completion? neovim_ai_agent.Completion
--- @field tmp_dir? string

--- @type neovim_ai_agent.State
local neovim_ai_agent_state

--- @alias neovim_ai_agent.TraceID number

--- @class neovim_ai_agent
--- neovim-ai-agent is an agentic workflow that is meant to meld the current programmers ability
--- with the amazing powers of LLMs.  Instead of being a replacement, its meant to
--- augment the programmer.
---
--- As of now, the direction of neovim-ai-agent is to progress into agentic programming and surfacing
--- of information.  In the beginning and the original youtube video was about replacing
--- specific pieces of code.  The more i use neovim-ai-agent the more i realize the better use is
--- through `search` and `work`
---
--- ### Basic Setup
--- ```lua
--- {
---   "khulnasoft/neovim-ai-agent",
---   config = function()
---     local neovim_ai_agent = require("neovim-ai-agent")
---
---     -- File logging is useful when reporting bugs
---     local cwd = vim.uv.cwd()
---     local basename = vim.fs.basename(cwd)
---
---     neovim_ai_agent.setup({
---       -- provider = neovim_ai_agent.Providers.ClaudeCodeProvider, -- default: OpenCodeProvider
---       logger = {
---         level = neovim_ai_agent.DEBUG,
---         path = "/tmp/" .. basename .. ".neovim-ai-agent.debug",
---         print_on_error = true,
---       },
---       -- Providers run in the cwd; tools may need permission for outside paths
---       tmp_dir = "./tmp",
---
---       completion = {
---         -- Folders containing <skill_name>/SKILL.md files
---         custom_rules = { "scratch/custom_rules/" },
---         files = {
---           -- enabled = true,
---           -- max_file_size = 102400, -- bytes, skip larger files
---           -- max_files = 5000,
---           -- exclude = { ".env", ".env.*", "node_modules", ".git" },
---         },
---         source = "cmp", -- or "blink"
---       },
---
---       -- Rules are discovered relative to the request's directory
---       md_files = { "AGENT.md" },
---     })
---
---     vim.keymap.set("v", "<leader>9v", function()
---       neovim_ai_agent.visual()
---     end)
---     vim.keymap.set("n", "<leader>9x", function()
---       neovim_ai_agent.stop_all_requests()
---     end)
---     vim.keymap.set("n", "<leader>9s", function()
---       neovim_ai_agent.search()
---     end)
---   end,
--- }
--- ```
---
--- ### Usage
--- I would highly recommend trying out `search` as its the direction the library is going
---
--- ```lua
--- neovim_ai_agent.search()
--- ```
---
--- See search for more details
---
--- @docs base
--- @field setup fun(opts?: neovim_ai_agent.Options): nil
--- Sets up neovim_ai_agent.  Must be called for this library to work.  This is how we setup
--- in flight request spinners, set default values, get completion to work the
--- way you want it to.
--- @field search fun(opts: neovim_ai_agent.ops.SearchOpts): neovim_ai_agent.TraceID
--- Performs a search across your project with the prompt you provide and return out a list of
--- locations with notes that will be put into your quick fix list.
--- @field vibe fun(opts?: neovim_ai_agent.ops.Opts): neovim_ai_agent.TraceID | nil
--- will ask opencode or whatever provider currently being used to perform a vibe
--- session.
--- @field open fun(): nil
--- Opens a selection window for you to select the last interaction to open
--- and display its contents in a way that makes sense for its type.  For
--- search and vibe, it will open the qfix window.  For tutorial, it will open
--- the tutorial window.
--- @field visual fun(opts: neovim_ai_agent.ops.Opts): neovim_ai_agent.TraceID
--- takes your current selection and sends that along with the prompt provided and replaces
--- your visual selection with the results
--- @field view_logs fun(): nil
--- view_logs allows you to select the request you want to see and then you
--- get to see the logs.
--- @field stop_all_requests fun(): nil
--- stops all in flight requests.  this means that the underlying process will
--- be killed (OpenCode) and any result will be discared
--- @field clear_previous_requests fun(): nil
--- clears all previous search and visual operations
--- @field Extensions neovim_ai_agent.Extensions
--- check out Worker for cool abstraction on search and vibe
local neovim_ai_agent = {
  DEBUG = Level.DEBUG,
  INFO = Level.INFO,
  WARN = Level.WARN,
  ERROR = Level.ERROR,
  FATAL = Level.FATAL,
}

--- @param cb fun(context: neovim_ai_agent.Prompt, o: neovim_ai_agent.ops.Opts?): nil
--- @param name string
--- @param context neovim_ai_agent.Prompt
--- @param opts neovim_ai_agent.ops.Opts
--- @param capture_content string[] | nil
local function capture_prompt(cb, name, context, opts, capture_content)
  Window.capture_input(name, {
    keymap = {
      [":w"] = "submit",
    },
    content = capture_content,

    --- @param ok boolean
    --- @param response string
    cb = function(ok, response)
      context.logger:debug(
        "capture_prompt",
        "success",
        ok,
        "response",
        response
      )
      if not ok then
        return
      end
      local rules_and_names =
        Agents.by_name(neovim_ai_agent_state.rules, response)
      opts.additional_rules = opts.additional_rules or {}
      for _, r in ipairs(rules_and_names.rules) do
        table.insert(opts.additional_rules, r)
      end
      opts.additional_prompt = response
      context.user_prompt = response
      cb(context, opts)
    end,
    on_load = function()
      Extensions.setup_buffer(neovim_ai_agent_state)
    end,
    rules = neovim_ai_agent_state.rules,
  })
end

function neovim_ai_agent.info()
  local info = {}
  neovim_ai_agent_state:refresh_rules()
  table.insert(
    info,
    string.format(
      "Previous Requests: %d",
      neovim_ai_agent_state.tracking:completed()
    )
  )
  table.insert(
    info,
    string.format(
      "custom rules(%d):",
      #(neovim_ai_agent_state.rules.custom or {})
    )
  )
  for _, rule in ipairs(neovim_ai_agent_state.rules.custom or {}) do
    table.insert(info, string.format("* %s", rule.name))
  end
  Window.display_centered_message(info)
end

--     elseif #tutorials == 1 then
--       local data = tutorials[1]
--       assert(data, "tutorial is malformed")
--       Window.create_split(data.tutorial, data.buffer, opts)
--       return

--- @param context neovim_ai_agent.Prompt
function neovim_ai_agent.open_tutorial(context)
  Window.queue_action(function()
    local tutorial = context:tutorial_data()
    Window.create_split(tutorial.tutorial, tutorial.buffer, {
      split_direction = "vertical",
      window_opts = {
        wrap = true,
      },
    })
  end)
end

local OP_FILTERS = { "all", "search", "vibe", "visual", "tutorial" }
local STATE_FILTERS = { "all", "success", "failed", "cancelled" }

local function cycle_filter(filter, values)
  local idx = 1
  for i, v in ipairs(values) do
    if v == filter then
      idx = i
      break
    end
  end
  return values[(idx % #values) + 1]
end

--- Re-runs a completed request's operation with its stored prompt text.
--- Only the prompt text and current provider configuration are reused;
--- runtime state from the old request is never rehydrated.
--- @param request neovim_ai_agent.Prompt
function neovim_ai_agent.retry(request)
  local prompt = request.user_prompt ~= "" and request.user_prompt or nil
  if request.operation == "search" then
    neovim_ai_agent.search({ additional_prompt = prompt })
  elseif request.operation == "vibe" then
    neovim_ai_agent.vibe({ additional_prompt = prompt })
  elseif request.operation == "tutorial" then
    neovim_ai_agent.tutorial({ additional_prompt = prompt })
  else
    vim.notify(
      "neovim-ai-agent: cannot retry a " .. request.operation .. " request",
      vim.log.levels.WARN
    )
  end
end

--- History browser. Lists terminal-state requests newest first and supports
--- filtering by operation (o) and state (e), deleting (d), and retrying (r).
function neovim_ai_agent.open()
  local state = neovim_ai_agent_state
  local filter = { operation = "all", state = "all" }
  local current = { requests = {}, lines = {} }

  local function rebuild()
    local operation = filter.operation ~= "all" and filter.operation or nil
    local terminal = filter.state ~= "all" and filter.state or nil
    current.requests = {}
    local filtered = state.tracking:filter(operation, terminal)
    local decorated = {}
    for i, r in ipairs(filtered) do
      if r.state ~= "requesting" and r.state ~= "ready" then
        table.insert(decorated, { request = r, order = i })
      end
    end
    table.sort(decorated, function(a, b)
      local sa = a.request.started_at or 0
      local sb = b.request.started_at or 0
      if sa ~= sb then
        return sa > sb
      end
      return a.order > b.order
    end)
    for _, d in ipairs(decorated) do
      table.insert(current.requests, d.request)
    end
    current.lines = Tracking.to_selectable_list(current.requests)
    return current.lines
  end

  local function open_request(r)
    if r.state ~= "success" then
      Window.display_centered_message({
        string.format("request state: %s", r.state),
        "press r to retry or d to delete it",
      })
      return
    end
    if r.operation == "visual" then
      --- TODO: this is its own work item for being able to have a global mark
      --- section in which i keep track of marks for the lifetime of the
      --- editor and when you close the editor, then it should lose them
      print("visual not supported: i will figure this out... at some point")
    elseif r.operation == "search" or r.operation == "vibe" then
      neovim_ai_agent.open_qfix_for_request(r)
    elseif r.operation == "tutorial" then
      neovim_ai_agent.open_tutorial(r)
    end
  end

  local actions = {
    d = function(ctx)
      local r = ctx.idx and current.requests[ctx.idx]
      if not r then
        return
      end
      state.tracking:delete(r)
      state:sync()
      ctx.refresh(rebuild())
    end,
    r = function(ctx)
      local r = ctx.idx and current.requests[ctx.idx]
      if not r or r.state == "requesting" or r.state == "ready" then
        return
      end
      Window.clear_active_popups()
      neovim_ai_agent.retry(r)
    end,
    o = function(ctx)
      filter.operation = cycle_filter(filter.operation, OP_FILTERS)
      ctx.refresh(rebuild())
    end,
    e = function(ctx)
      filter.state = cycle_filter(filter.state, STATE_FILTERS)
      ctx.refresh(rebuild())
    end,
  }

  select_window(rebuild(), function(idx)
    local r = current.requests[idx]
    if r then
      open_request(r)
    end
  end, actions)
end

--- @param opts? neovim_ai_agent.ops.Opts
--- @return neovim_ai_agent.TraceID
function neovim_ai_agent.vibe(opts)
  local o = process_opts(opts)
  local context = Prompt.vibe(neovim_ai_agent_state)
  if o.additional_prompt then
    context.user_prompt = o.additional_prompt
    ops.vibe(context, o)
  else
    capture_prompt(ops.vibe, "Vibe", context, o)
  end
  return context.xid
end

--- @param opts? neovim_ai_agent.ops.SearchOpts
--- @return neovim_ai_agent.TraceID
function neovim_ai_agent.search(opts)
  local o = process_opts(opts) --[[ @as neovim_ai_agent.ops.SearchOpts ]]
  local context = Prompt.search(neovim_ai_agent_state)
  if o.additional_prompt then
    context.user_prompt = o.additional_prompt
    ops.search(context, o)
  else
    capture_prompt(ops.search, "Search", context, o)
  end
  return context.xid
end

--- @param opts neovim_ai_agent.ops.Opts
function neovim_ai_agent.tutorial(opts)
  opts = process_opts(opts)
  local context = Prompt.tutorial(neovim_ai_agent_state)
  if opts.additional_prompt then
    context.user_prompt = opts.additional_prompt
    ops.tutorial(context, opts)
  else
    capture_prompt(ops.tutorial, "Tutorial", context, opts)
  end
end

--- @param opts neovim_ai_agent.ops.Opts?
--- @return neovim_ai_agent.TraceID
function neovim_ai_agent.visual(opts)
  opts = process_opts(opts)
  local context = Prompt.visual(neovim_ai_agent_state)
  if opts.additional_prompt then
    context.user_prompt = opts.additional_prompt
    ops.over_range(context, opts)
  else
    capture_prompt(ops.over_range, "Visual", context, opts)
  end
  return context.xid
end

function neovim_ai_agent.view_logs()
  local requests = neovim_ai_agent_state.tracking.history
  local str_requests = Tracking.to_selectable_list(requests)
  select_window(str_requests, function(idx)
    local r = requests[idx]
    local logs = Logger.logs_by_id(r.xid)
    if logs == nil then
      logs = { "No logs found for request: " .. r.xid }
    end
    Window.display_full_screen_message(logs)
  end)
end

--- @param request neovim_ai_agent.Prompt
function neovim_ai_agent.open_qfix_for_request(request)
  Window.queue_action(function()
    local items = QFix.to_qflist(request)
    if #items == 0 then
      print("there are no quickfix items to show")
      return
    end

    vim.fn.setqflist(
      {},
      "r",
      { title = "neovim-ai-agent Results", items = items }
    )
    vim.cmd("copen")
  end)
end

function neovim_ai_agent.stop_all_requests()
  neovim_ai_agent_state.tracking:stop_all_requests()
end

function neovim_ai_agent.clear_previous_requests()
  neovim_ai_agent_state.tracking:clear_history()
end

--- if you touch this function you will be fired
--- @return neovim_ai_agent.State
function neovim_ai_agent.__get_state()
  return neovim_ai_agent_state
end

--- @param opts neovim_ai_agent.Options?
function neovim_ai_agent.setup(opts)
  opts = opts or {}

  local previous_state = neovim_ai_agent_state
  if previous_state then
    if previous_state.status_window then
      previous_state.status_window:stop()
    end
    for _, entry in ipairs(previous_state.tracking.history) do
      entry:clear_qfix_marks()
    end
  end

  neovim_ai_agent_state = State.new(opts)

  local crules = neovim_ai_agent_state.completion.custom_rules
  for i, rule in ipairs(crules) do
    local str = expand(rule)
    assert(type(str) == "string", "error parsing rule: path must be a string")
    crules[i] = str
  end

  vim.api.nvim_create_autocmd("VimLeavePre", {
    callback = function()
      neovim_ai_agent.stop_all_requests()
      neovim_ai_agent_state:sync()
    end,
  })

  Logger:configure(opts.logger)

  if opts.model then
    assert(type(opts.model) == "string", "opts.model is not a string")
    neovim_ai_agent_state.model = opts.model
  else
    local provider = opts.provider or Providers.OpenCodeProvider
    if provider._get_default_model then
      neovim_ai_agent_state.model = provider._get_default_model()
    end
  end

  if opts.provider_extra_args then
    assert(
      type(opts.provider_extra_args) == "table",
      "opts.provider_extra_args must be a table"
    )
    for i, arg in ipairs(opts.provider_extra_args) do
      assert(
        type(arg) == "string" and arg ~= "",
        "opts.provider_extra_args[" .. i .. "] must be a non-empty string"
      )
    end
  end

  if opts.provider_timeout ~= nil then
    assert(
      type(opts.provider_timeout) == "number" and opts.provider_timeout > 0,
      "opts.provider_timeout must be a positive number"
    )
  end

  if opts.md_files then
    assert(type(opts.md_files) == "table", "opts.md_files is not a table")
    for _, md in ipairs(opts.md_files) do
      neovim_ai_agent.add_md_file(md)
    end
  end

  if opts.tmp_dir then
    assert(type(opts.tmp_dir) == "string", "opts.tmp_dir must be a string")
  end
  neovim_ai_agent_state.__tmp_dir = opts.tmp_dir

  neovim_ai_agent_state.display_errors = opts.display_errors or false
  neovim_ai_agent_state:refresh_rules()
  Extensions.init(neovim_ai_agent_state)
  Extensions.capture_project_root()

  local sw = StatusWindow.new(neovim_ai_agent_state, opts.in_flight_options)
  sw:start()
  neovim_ai_agent_state.status_window = sw
end

--- @param md string
--- @return neovim_ai_agent
function neovim_ai_agent.add_md_file(md)
  table.insert(neovim_ai_agent_state.md_files, md)
  return neovim_ai_agent
end

--- @param md string
--- @return neovim_ai_agent
function neovim_ai_agent.rm_md_file(md)
  for i, name in ipairs(neovim_ai_agent_state.md_files) do
    if name == md then
      table.remove(neovim_ai_agent_state.md_files, i)
      break
    end
  end
  return neovim_ai_agent
end

--- @param model string
--- @return neovim_ai_agent
function neovim_ai_agent.set_model(model)
  neovim_ai_agent_state.model = model
  return neovim_ai_agent
end

--- @return string
function neovim_ai_agent.get_model()
  return neovim_ai_agent_state.model
end

--- @return neovim_ai_agent.Providers.BaseProvider
function neovim_ai_agent.get_provider()
  return neovim_ai_agent_state.provider_override or Providers.OpenCodeProvider
end

--- @param provider neovim_ai_agent.Providers.BaseProvider
--- @return neovim_ai_agent
function neovim_ai_agent.set_provider(provider)
  neovim_ai_agent_state.provider_override = provider
  if provider._get_default_model then
    neovim_ai_agent_state.model = provider._get_default_model()
  end
  return neovim_ai_agent
end

function neovim_ai_agent.__debug()
  Logger:configure({
    path = nil,
    level = Level.DEBUG,
  })
end

neovim_ai_agent.Providers = Providers

--- @class neovim_ai_agent.Extensions
--- @field Worker neovim_ai_agent.Extensions.Worker
neovim_ai_agent.Extensions = {
  Worker = require("neovim-ai-agent.extensions.work.worker"),
}
return neovim_ai_agent
