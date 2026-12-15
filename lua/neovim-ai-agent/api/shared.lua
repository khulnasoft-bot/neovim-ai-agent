--- Shared runtime state for the public API modules. Holding the state in a
--- dedicated module avoids require cycles between the api/* modules and the
--- neovim-ai-agent facade.

--- @class neovim_ai_agent.api.Shared
local M = {}

--- @type neovim_ai_agent.State | nil
local state

--- @return neovim_ai_agent.State
function M.get()
  assert(state ~= nil, "neovim-ai-agent.setup() must be called first")
  return state
end

--- @return neovim_ai_agent.State | nil
function M.get_state_or_nil()
  return state
end

--- @param new_state neovim_ai_agent.State
function M.set(new_state)
  state = new_state
end

--- @param path_or_rule string | neovim_ai_agent.Agents.Rule
--- @return neovim_ai_agent.Agents.Rule | string
function M.expand(path_or_rule)
  if type(path_or_rule) == "string" then
    return vim.fn.expand(path_or_rule)
  end
  return {
    name = path_or_rule.name,
    path = vim.fn.expand(path_or_rule.path),
  }
end

return M
