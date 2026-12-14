local utils = require("neovim-ai-agent.utils")
local Agents = require("neovim-ai-agent.extensions.agents")
local Extensions = require("neovim-ai-agent.extensions")
local Tracking = require("neovim-ai-agent.state.tracking")
local Schema = require("neovim-ai-agent.state.schema")
local Window = require("neovim-ai-agent.window")

local neovim_ai_agent_STATE_FILE = "state"
local function default_completion()
  return { source = nil, custom_rules = {} }
end

--- @class neovim_ai_agent.StateProps
--- @field model string
--- @field md_files string[]
--- @field prompts neovim_ai_agent.Prompts
--- @field ai_stdout_rows number
--- @field display_errors boolean
--- @field auto_add_skills boolean
--- @field provider_override neovim_ai_agent.Providers.BaseProvider | nil
--- @field provider_timeout number | nil
--- @field __view_log_idx number
--- @field __tmp_dir string | nil

--- unanswered question -- will i need to queue messages one at a time or
--- just send them all...  So to prepare ill be sending around this state object
--- @class neovim_ai_agent.State
--- @field completion neovim_ai_agent.Completion
--- @field model string
--- @field md_files string[]
--- @field prompts neovim_ai_agent.Prompts
--- @field ai_stdout_rows number
--- @field display_errors boolean
--- @field provider_override neovim_ai_agent.Providers.BaseProvider?
--- @field provider_extra_args string[]
--- @field provider_timeout number?
--- @field rules neovim_ai_agent.Agents.Rules
--- @field tracking neovim_ai_agent.State.Tracking
--- @field status_window neovim_ai_agent.StatusWindow?
--- @field __tmp_dir string | nil
local State = {}
State.__index = State

--- @return neovim_ai_agent.StateProps
local function create()
  return {
    model = "opencode/claude-sonnet-4-5",
    md_files = {},
    ai_stdout_rows = 3,
    display_errors = false,
    provider_override = nil,
    tmp_dir = nil,
  }
end

--- @param oos neovim_ai_agent.Options | neovim_ai_agent.State
local function get_tmp_dir(oos)
  local tmp_dir = oos.tmp_dir and type(oos.tmp_dir) == "string" and oos.tmp_dir
    or oos.__tmp_dir and oos.__tmp_dir
    or "./tmp"
  if tmp_dir then
    tmp_dir = vim.fn.expand(tmp_dir)
  end
  return tmp_dir
end

--- @param opts neovim_ai_agent.Options
--- @return { requests: table[] } | nil
local function read_state_from_tmp(opts)
  local state_file =
    utils.named_tmp_file(get_tmp_dir(opts), neovim_ai_agent_STATE_FILE)
  return Schema.read(state_file)
end

--- @param opts neovim_ai_agent.Options
--- @return neovim_ai_agent.State
function State.new(opts)
  local props = create()
  local neovim_ai_agent_state = setmetatable(props, State) --[[@as neovim_ai_agent.State]]

  neovim_ai_agent_state.provider_override = opts.provider
  neovim_ai_agent_state.provider_extra_args = opts.provider_extra_args or {}
  neovim_ai_agent_state.provider_timeout = opts.provider_timeout
  neovim_ai_agent_state.completion = opts.completion or default_completion()
  neovim_ai_agent_state.completion.custom_rules = neovim_ai_agent_state.completion.custom_rules
    or {}
  neovim_ai_agent_state.completion.files = neovim_ai_agent_state.completion.files
    or {}

  --- TODO: Prompt overrides would be a great thing, we just have to get there
  --- for now, i am going to have this as just a hardcoded ... thing
  neovim_ai_agent_state.prompts = require("neovim-ai-agent.prompt-settings")

  local previous = read_state_from_tmp(opts)
  neovim_ai_agent_state.tracking = Tracking.new(neovim_ai_agent_state, previous)

  return neovim_ai_agent_state
end

function State:sync()
  local ok, tracking = pcall(function()
    return self.tracking:serialize()
  end)
  if not ok then
    vim.notify(
      "neovim-ai-agent: failed to serialize state: " .. tostring(tracking),
      vim.log.levels.WARN
    )
    return
  end
  local tmp = self:tmp_dir()
  local file = utils.named_tmp_file(tmp, neovim_ai_agent_STATE_FILE)
  Schema.write(tracking, file)
end

--- @return string
function State:tmp_dir()
  return get_tmp_dir(self)
end

--- @return boolean
function State:active()
  _ = self
  if Window.has_active_window() then
    return true
  end

  local qf = vim.fn.getqflist({ winid = 0 })
  return qf.winid ~= 0
end

--- TODO: This is something to understand.  I bet that this is going to need
--- a lot of performance tuning.  I am just reading every file, and this could
--- take a decent amount of time if there are lots of rules.
---
--- Simple perfs:
--- 1. read 4096 bytes at a tiem instead of whole file and parse out lines
--- 2. don't show the docs
--- 3. do the operation once at setup instead of every time.
---    likely not needed to do this all the time.
function State:refresh_rules()
  self.rules = Agents.rules(self)
  Extensions.refresh(self)
end

return State
