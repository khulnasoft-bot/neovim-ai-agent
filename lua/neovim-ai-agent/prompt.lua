local BaseProvider = require("neovim-ai-agent.providers")
local Logger = require("neovim-ai-agent.logger.logger")
local utils = require("neovim-ai-agent.utils")
local random_file = utils.random_file
local copy = utils.copy
local get_id = require("neovim-ai-agent.id")
local Range = require("neovim-ai-agent.geo").Range
local Time = require("neovim-ai-agent.time")
local QFix = require("neovim-ai-agent.ops.qfix")

--- you can only set those marks after the visual selection is removed
local function set_selection_marks()
  vim.api.nvim_feedkeys(
    vim.api.nvim_replace_termcodes("<Esc>", true, false, true),
    "x",
    false
  )
end

local filetype_map = {
  typescriptreact = "typescript",
}

-- luacheck: ignore
--- @alias neovim_ai_agent.Prompt.Data neovim_ai_agent.Prompt.Data.Search | neovim_ai_agent.Prompt.Data.Tutorial | neovim_ai_agent.Prompt.Data.Visual | neovim_ai_agent.Prompt.Data.Vibe
--- @alias neovim_ai_agent.Prompt.Operation "visual" | "tutorial" | "search" | "vibe"
--- @alias neovim_ai_agent.Prompt.QFixOperation "search" | "vibe"
--- @alias neovim_ai_agent.Prompt.EndingState "failed" | "success" | "cancelled"
--- @alias neovim_ai_agent.Prompt.State "ready" | "requesting" | neovim_ai_agent.Prompt.EndingState
--- @alias neovim_ai_agent.Prompt.Cleanup fun(): nil

--- @class neovim_ai_agent.Prompt.Serialized
--- @field data neovim_ai_agent.Prompt.Data
--- @field user_prompt string
--- @field state neovim_ai_agent.Prompt.EndingState?
--- @field operation neovim_ai_agent.Prompt.Operation?
--- @field started_at number?
--- @field provider string?
--- @field session_id string?
--- @class neovim_ai_agent.Prompt.Data.Search
--- @field type "search"
--- @field qfix_items neovim_ai_agent.Search.Result[]
--- @field response string

--- @class neovim_ai_agent.Prompt.Data.Vibe
--- @field type "vibe"
--- @field response string
--- @field qfix_items neovim_ai_agent.Search.Result[]

--- @class neovim_ai_agent.Prompt.Data.Visual
--- @field type "visual"
--- @field buffer number
--- @field file_type string
--- @field range neovim_ai_agent.Range

--- @class neovim_ai_agent.Prompt.Data.Tutorial
--- @field type "tutorial"
--- @field buffer number
--- @field window number
--- @field xid number TODO: we should probably get rid of this.  The request pattern is not quite correct
--- @field tutorial string[]

--- @class neovim_ai_agent.Prompt
--- @field md_file_names string[]
--- @field model string
--- @field user_prompt string
--- @field operation neovim_ai_agent.Prompt.Operation
--- @field state neovim_ai_agent.Prompt.State
--- @field full_path string
--- @field started_at number
--- @field data neovim_ai_agent.Prompt.Data
--- @field agent_context string[]
--- @field tmp_file string
--- @field marks table<string, neovim_ai_agent.Mark>
--- @field qfix_marks table<number, neovim_ai_agent.Mark>?
--- @field logger neovim_ai_agent.Logger
--- @field xid number
--- @field clean_ups (fun(): nil)[]
--- @field neovim_ai_agent neovim_ai_agent.State
--- @field session_id string?
--- provider session this request belongs to; captured from provider output
--- and used by follow-up requests to continue the same session
--- @field resume_session boolean?
--- when true the provider is asked to continue session_id instead of
--- starting a new session
--- @field provider_name string?
--- @field provider_override neovim_ai_agent.Providers.BaseProvider?
--- per-request provider, used by follow-ups to keep the original provider
---@diagnostic disable-next-line: undefined-doc-name
--- @field _proc vim.SystemObj?
local Prompt = {}
Prompt.__index = Prompt

--- @type neovim_ai_agent.Prompt[]
Prompt.__previous_contexts = {}

--- @type table<number, neovim_ai_agent.Prompt>
Prompt.__context_by_id = {}

--- Reconciles the in-flight status window with the current request state.
--- Called synchronously on every request lifecycle transition so window
--- creation and removal never depend on polling timing.
--- @param context neovim_ai_agent.Prompt
local function sync_status_window(context)
  local state = context.neovim_ai_agent
  local status_window = state and state.status_window
  if status_window then
    status_window:sync()
  end
end

--- @param context  neovim_ai_agent.Prompt
--- @param neovim_ai_agent neovim_ai_agent.State
local function set_defaults(context, neovim_ai_agent)
  local xid = get_id()
  local full_path = vim.api.nvim_buf_get_name(0)

  context.state = "ready"
  context.neovim_ai_agent = neovim_ai_agent
  context.user_prompt = ""
  context.clean_ups = {}
  context.md_file_names = copy(neovim_ai_agent.md_files)
  context.model = neovim_ai_agent.model
  context.agent_context = {}
  context.tmp_file = random_file(neovim_ai_agent:tmp_dir())
  context.logger = Logger:set_id(xid)
  context.xid = xid
  context.full_path = full_path
  context.marks = {}
  context.qfix_marks = {}
  context.started_at = Time.now()
end

--- TODO: Work item for "TODO implementation"
function Prompt.todo(neovim_ai_agent)
  _ = neovim_ai_agent
  assert(false, "not implemented")
end

--- @param neovim_ai_agent neovim_ai_agent.State
--- @param data neovim_ai_agent.Prompt.Serialized
--- @return neovim_ai_agent.Prompt
function Prompt.deserialize(neovim_ai_agent, data)
  local xid = get_id()
  local state = data.state
  if state ~= "failed" and state ~= "cancelled" then
    state = "success"
  end
  local prompt = setmetatable({
    neovim_ai_agent = neovim_ai_agent,
    data = data.data,
    operation = data.data.type,
    user_prompt = data.user_prompt,
    started_at = type(data.started_at) == "number" and data.started_at
      or Time.now(),

    --- we should only sync completed requests
    state = state,

    xid = xid,
    clean_ups = {},
    marks = {},
    qfix_marks = {},
    logger = Logger:set_id(xid),
    session_id = type(data.session_id) == "string" and data.session_id or nil,
    provider_name = type(data.provider) == "string" and data.provider or nil,
  }, Prompt)
  assert(prompt:valid(), "prompt is not valid from data")
  return prompt
end

--- @return neovim_ai_agent.Prompt.Serialized
function Prompt:serialize()
  assert(
    self.state == "success"
      or self.state == "failed"
      or self.state == "cancelled",
    "you can only serialize completed prompts"
  )
  local provider = self.provider_override
    or self.neovim_ai_agent.provider_override
    or BaseProvider.OpenCodeProvider
  local provider_name = self.provider_name
    or (
      provider
        and provider._get_provider_name
        and provider:_get_provider_name()
      or nil
    )
  return {
    data = self.data,
    user_prompt = self.user_prompt,
    state = self.state,
    operation = self.operation,
    started_at = self.started_at,
    provider = provider_name,
    session_id = self.session_id,
  }
end

--- @param neovim_ai_agent neovim_ai_agent.State
--- @return neovim_ai_agent.Prompt
function Prompt.vibe(neovim_ai_agent)
  neovim_ai_agent:refresh_rules()

  --- @type neovim_ai_agent.Prompt
  local context = setmetatable({}, Prompt)
  set_defaults(context, neovim_ai_agent)
  context.operation = "vibe"
  context.data = {
    type = "vibe",
    response = "",
    qfix_items = {},
  }
  context.logger:debug("neovim-ai-agent Request", "method", "vibe")

  return context
end

--- @param neovim_ai_agent neovim_ai_agent.State
--- @return neovim_ai_agent.Prompt
function Prompt.visual(neovim_ai_agent)
  neovim_ai_agent:refresh_rules()

  set_selection_marks()
  local range = Range.from_visual_selection()

  local file_type = vim.bo[0].ft
  local buffer = vim.api.nvim_get_current_buf()
  file_type = filetype_map[file_type] or file_type

  local mds = {}
  for _, md in ipairs(neovim_ai_agent.md_files) do
    table.insert(mds, md)
  end

  --- @type neovim_ai_agent.Prompt
  local context = setmetatable({}, Prompt)
  set_defaults(context, neovim_ai_agent)
  context.operation = "visual"
  context.data = {
    type = "visual",
    buffer = buffer,
    file_type = file_type,
    range = range,
  }
  context.logger:debug("neovim-ai-agent Request", "method", "visual")

  return context
end

--- Canonical one-line summary. Non-success terminal states are prefixed so
--- history lists stay unambiguous (e.g. "failed search: find bugs").
--- @return string
function Prompt:summary()
  local prompt_str = utils.split_with_count(self.user_prompt, 8)
  local prefix = self.state ~= "success" and (self.state .. " ") or ""
  return string.format(
    "%s%s: %s",
    prefix,
    self.operation,
    table.concat(prompt_str, " ")
  )
end

--- @param neovim_ai_agent neovim_ai_agent.State
--- @return neovim_ai_agent.Prompt
function Prompt.tutorial(neovim_ai_agent)
  neovim_ai_agent:refresh_rules()

  --- @type neovim_ai_agent.Prompt
  local context = setmetatable({}, Prompt)
  set_defaults(context, neovim_ai_agent)
  context.operation = "tutorial"
  context.data = {
    type = "tutorial",
    xid = context.xid, -- TODO: i want to get rid of this when i implement rehydration of the data.
    buffer = 0,
    window = 0,
    tutorial = {},
  }
  context.logger:debug("neovim-ai-agent Request", "method", "tutorial")

  return context
end

--- @param neovim_ai_agent neovim_ai_agent.State
--- @return neovim_ai_agent.Prompt
function Prompt.search(neovim_ai_agent)
  neovim_ai_agent:refresh_rules()

  --- @type neovim_ai_agent.Prompt
  local context = setmetatable({}, Prompt)
  set_defaults(context, neovim_ai_agent)
  context.operation = "search"
  context.data = {
    type = "search",
    qfix_items = {},
    response = "",
  }
  context.logger:debug("neovim-ai-agent Request", "method", "search")

  return context
end

--- @type table<string, table<string, boolean>>
local valid_transitions = {
  ready = { requesting = true, cancelled = true, failed = true },
  requesting = { success = true, failed = true, cancelled = true },
  success = {},
  failed = {},
  cancelled = {},
}

--- Validates and applies a request state transition. Invalid transitions
--- (duplicates, completions after cancel, etc.) are rejected and logged.
--- @param state neovim_ai_agent.Prompt.State
--- @return boolean
function Prompt:_transition(state)
  local from = self.state
  local allowed = valid_transitions[from]
  if not (allowed and allowed[state]) then
    self.logger:warn(
      "invalid request state transition",
      "from",
      from,
      "to",
      state
    )
    return false
  end
  self.state = state
  return true
end

--- @param obs neovim_ai_agent.Providers.Observer | nil
function Prompt:_observer(obs)
  return {
    on_start = function()
      if not self:_transition("requesting") then
        return
      end
      self.neovim_ai_agent.tracking:track(self)
      sync_status_window(self)

      if obs then
        obs.on_start()
      end
    end,
    on_complete = function(status, res)
      if self:_transition(status) then
        sync_status_window(self)
        if obs then
          local ok, err = pcall(obs.on_complete, status, res)
          if not ok then
            self.logger:error(
              "observer on_complete callback failed",
              "operation",
              self.operation,
              "status",
              status,
              "error",
              err
            )
            if self.state == "success" then
              -- an internal callback failure means the request failed even
              -- though the provider reported success
              self.state = "failed"
            end
          end
        end
      else
        self.logger:debug(
          "ignoring completion for request in terminal state",
          "state",
          self.state,
          "status",
          status
        )
      end
      vim.schedule(function()
        self:_terminate()
      end)
    end,
    on_stderr = function(line)
      if obs then
        obs.on_stderr(line)
      end
    end,
    on_stdout = function(line)
      if obs then
        obs.on_stdout(line)
      end
    end,
  }
end

local allowed_context_types = {
  "visual",
  "search",
  "tutorial",
  "vibe",
}
--- @return boolean
function Prompt:valid()
  local t = self.data.type
  for _, allowed in ipairs(allowed_context_types) do
    if t == allowed then
      return true
    end
  end
  return false
end

--- @param observer neovim_ai_agent.Providers.Observer?
function Prompt:start_request(observer)
  local l = self.logger
  l:assert(
    self.state == "ready",
    'state is not "ready" when attempting to start a request'
  )

  local obs = self:_observer(observer)
  local provider = self.provider_override
    or self.neovim_ai_agent.provider_override
    or BaseProvider.OpenCodeProvider
  if provider and provider._get_provider_name then
    self.provider_name = provider:_get_provider_name()
  end

  local ok = self:finalize()
  if not ok then
    l:error("context failed to finalize")
    -- track the failed request so it shows up in history for debugging
    self.neovim_ai_agent.tracking:track(self)
    obs.on_complete("failed", "unable to prepare request files")
    return
  end

  --- TODO: create a prompt context class that can actually organize.
  --- do not do this during the request context refactoring, but next
  local prompt = table.concat(self.agent_context, "\n")

  self:save_prompt(prompt)
  l:debug("start", "prompt", prompt)

  provider:make_request(prompt, self, obs)
end

function Prompt:is_cancelled()
  return self.state == "cancelled"
end

function Prompt:is_completed()
  return self.state == "success" or self.state == "failed"
end

---@diagnostic disable-next-line: undefined-doc-name
--- @param proc vim.SystemObj?
function Prompt:_set_process(proc)
  self._proc = proc
end

function Prompt:cancel()
  if self:is_cancelled() or self:is_completed() then
    return
  end

  if not self:_transition("cancelled") then
    return
  end
  sync_status_window(self)
  local proc = self._proc
  ---@diagnostic disable-next-line: undefined-field
  if proc and proc.pid then
    self._proc = nil
    pcall(function()
      local sigterm = (vim.uv and vim.uv.constants and vim.uv.constants.SIGTERM)
        or 15
      ---@diagnostic disable-next-line: undefined-field
      proc:kill(sigterm)
    end)
  end
end

--- @return neovim_ai_agent.Prompt.Data.Visual
function Prompt:visual_data()
  assert(
    self.data.type == "visual",
    "you cannot get visual data if its not type visual"
  )
  return self.data --[[@as neovim_ai_agent.Prompt.Data.Visual]]
end

--- @return neovim_ai_agent.Prompt.Data.Tutorial
function Prompt:tutorial_data()
  assert(
    self.data.type == "tutorial",
    "you cannot get tutorial data if its not type tutorial"
  )
  return self.data --[[@as neovim_ai_agent.Prompt.Data.Tutorial]]
end

--- @return neovim_ai_agent.Prompt.Data.Search
function Prompt:search_data()
  assert(
    self.data.type == "search",
    "you cannot get search data if its not type search"
  )
  return self.data --[[@as neovim_ai_agent.Prompt.Data.Search]]
end

--- @return neovim_ai_agent.Search.Result[]
function Prompt:qfix_data()
  assert(
    self.data.type == "search" or self.data.type == "vibe",
    "data type is not search or vibe: " .. self.data.type
  )
  return self.data.qfix_items
end

function Prompt:stop()
  if self._stopped then
    return
  end
  self._stopped = true

  self:cancel()
  self:clear_marks()

  for _, cb in ipairs(self.clean_ups or {}) do
    local ok, err = pcall(cb)
    if not ok then
      self.logger:error(
        "clean_up callback failed",
        "operation",
        self.operation,
        "error",
        err
      )
    end
  end

  sync_status_window(self)
end

--- The single terminal boundary for a request. Cleanup and state
--- synchronization run exactly once no matter how the request ended.
function Prompt:_terminate()
  if self._terminated then
    return
  end
  self._terminated = true
  self:stop()
  if self.neovim_ai_agent then
    self.neovim_ai_agent:sync()
  end
end

--- @param clean_up fun(): nil
function Prompt:add_clean_up(clean_up)
  table.insert(self.clean_ups, clean_up)
end

--- @param md_file_name string
--- @return self
function Prompt:add_md_file_name(md_file_name)
  table.insert(self.md_file_names, md_file_name)
  return self
end

--- @param content string
--- @return self
function Prompt:add_prompt_content(content)
  table.insert(self.agent_context, content)
  return self
end

--- @param refs neovim_ai_agent.Reference[]
function Prompt:add_references(refs)
  for _, ref in ipairs(refs) do
    self.logger:debug("adding reference to context")
    table.insert(self.agent_context, ref.content)
  end
end

function Prompt:_read_md_files()
  local cwd = vim.uv.cwd()
  local dir = vim.fn.fnamemodify(self.full_path, ":h")

  while dir:find(cwd, 1, true) == 1 do
    for _, md_file_name in ipairs(self.md_file_names) do
      local md_path = dir .. "/" .. md_file_name
      local file = io.open(md_path, "r")
      if file then
        local content = file:read("*a")
        file:close()
        self.logger:info(
          "Context#adding md file to the context",
          "md_path",
          md_path
        )
        table.insert(self.agent_context, content)
      end
    end

    if dir == cwd then
      break
    end

    dir = vim.fn.fnamemodify(dir, ":h")
  end
end

--- @return string[]
function Prompt:content()
  return self.agent_context
end

--- @return boolean
function Prompt:_ready_request_files()
  local response_file = self.tmp_file
  local prompt_file = self.tmp_file .. "-prompt"

  local dir = vim.fs.dirname(prompt_file)

  if dir and not vim.uv.fs_stat(dir) then
    vim.fn.mkdir(dir, "p")
  end

  local files = { prompt_file, response_file }
  for _, f in ipairs(files) do
    local file = io.open(f, "w")
    if file then
      file:write("")
      file:close()
    else
      self.logger:error("unable to create prompt file")
      return false
    end
  end
  return true
end

--- @param prompt string
function Prompt:save_prompt(prompt)
  local prompt_file = self.tmp_file .. "-prompt"
  local file = io.open(prompt_file, "w")
  if file then
    file:write(prompt)
    file:close()
    self.logger:debug("saved prompt to file", "path", prompt_file)
  else
    self.logger:error("failed to save prompt", "path", prompt_file)
  end
end

--- @return boolean, self
function Prompt:finalize()
  if self:_ready_request_files() == false then
    return false, self
  end
  self:_read_md_files()

  local ok, visual_data = pcall(self.visual_data, self)
  if ok then
    local f_loc = self.neovim_ai_agent.prompts.get_file_location(
      self.full_path,
      visual_data.range
    )
    table.insert(self.agent_context, f_loc)
    table.insert(
      self.agent_context,
      self.neovim_ai_agent.prompts.get_range_text(visual_data.range)
    )
  end
  table.insert(
    self.agent_context,
    self.neovim_ai_agent.prompts.tmp_file_location(self.tmp_file)
  )

  if
    self.operation == "visual"
    or self.operation == "tutorial"
    or self.operation == "search"
  then
    table.insert(
      self.agent_context,
      self.neovim_ai_agent.prompts.only_tmp_file_change()
    )
  end

  return true, self
end

function Prompt:clear_marks()
  for _, mark in pairs(self.marks) do
    mark:delete()
  end
end

--- Quickfix marks are kept after a successful request so reopened results
--- keep tracking edits; they are released when the request leaves history.
function Prompt:clear_qfix_marks()
  QFix.clear(self)
end

return Prompt
