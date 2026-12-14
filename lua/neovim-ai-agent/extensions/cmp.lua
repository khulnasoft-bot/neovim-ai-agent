local Agents = require("neovim-ai-agent.extensions.agents")
local Files = require("neovim-ai-agent.extensions.files")
local Completions = require("neovim-ai-agent.extensions.completions")
local SOURCE = "neovim-ai-agent"

--- @class CmpSource
--- @field neovim_ai_agent neovim_ai_agent.State
local CmpSource = {}
CmpSource.__index = CmpSource

--- @param neovim_ai_agent neovim_ai_agent.State
function CmpSource.new(neovim_ai_agent)
  return setmetatable({
    neovim_ai_agent = neovim_ai_agent,
  }, CmpSource)
end

function CmpSource.is_available()
  return true
end

function CmpSource.get_debug_name()
  return SOURCE
end

function CmpSource.get_keyword_pattern()
  return Completions.get_keyword_pattern()
end

function CmpSource.get_trigger_characters()
  return Completions.get_trigger_characters()
end

function CmpSource.complete(_, params, callback)
  local before = params.context.cursor_before_line or ""

  -- Find which trigger is active
  local trigger = nil
  for _, char in ipairs(Completions.get_trigger_characters()) do
    local pattern = Completions.escape_pattern(char) .. "%S*$"
    if before:match(pattern) then
      trigger = char
      break
    end
  end

  if not trigger then
    callback({ items = {}, isIncomplete = false })
    return
  end

  local items = Completions.get_completions(trigger)
  callback({ items = items, isIncomplete = false })
end

function CmpSource.resolve(_, completion_item, callback)
  callback(completion_item)
end

function CmpSource.execute(_, completion_item, callback)
  callback(completion_item)
end

--- @type CmpSource | nil
local source = nil

--- @param _ neovim_ai_agent.State
local function init_for_buffer(_)
  local buf = vim.api.nvim_get_current_buf()

  -- Set filetype for syntax highlighting
  vim.bo[buf].filetype = "neovim_ai_agent_prompt"

  local cmp = require("cmp")
  cmp.setup.buffer({
    sources = { { name = SOURCE } },
    window = {
      completion = { zindex = 1001 },
      documentation = { zindex = 1001 },
    },
  })
end

--- @param neovim_ai_agent neovim_ai_agent.State
local function register_providers(neovim_ai_agent)
  Completions.register(Agents.completion_provider(neovim_ai_agent))
  Completions.register(Files.completion_provider())
end

--- @param neovim_ai_agent neovim_ai_agent.State
local function init(neovim_ai_agent)
  assert(
    source == nil,
    "the source must be nil when calling init on an completer"
  )

  -- Collect rule directories to exclude from file search
  local rule_dirs = {}
  if neovim_ai_agent.completion then
    if neovim_ai_agent.completion.custom_rules then
      for _, dir in ipairs(neovim_ai_agent.completion.custom_rules) do
        table.insert(rule_dirs, dir)
      end
    end
  end

  if neovim_ai_agent.completion and neovim_ai_agent.completion.files then
    Files.setup(neovim_ai_agent.completion.files, rule_dirs)
  else
    Files.setup({ enabled = true }, rule_dirs)
  end

  register_providers(neovim_ai_agent)

  local cmp = require("cmp")
  source = CmpSource.new(neovim_ai_agent)
  cmp.register_source(SOURCE, source)
end

--- @param neovim_ai_agent neovim_ai_agent.State
local function refresh_state(neovim_ai_agent)
  if not source then
    return
  end
  register_providers(neovim_ai_agent)
end

--- @type neovim_ai_agent.Extensions.Source
local source_wrapper = {
  init_for_buffer = init_for_buffer,
  init = init,
  refresh_state = refresh_state,
}
return source_wrapper
