local Providers = require("neovim-ai-agent.providers")
local Shared = require("neovim-ai-agent.api.shared")

local M = {}

--- @param md string
--- @return neovim_ai_agent
function M.add_md_file(md)
  table.insert(Shared.get().md_files, md)
  return require("neovim-ai-agent")
end

--- @param md string
--- @return neovim_ai_agent
function M.rm_md_file(md)
  local md_files = Shared.get().md_files
  for i, name in ipairs(md_files) do
    if name == md then
      table.remove(md_files, i)
      break
    end
  end
  return require("neovim-ai-agent")
end

--- @param model string
--- @return neovim_ai_agent
function M.set_model(model)
  Shared.get().model = model
  return require("neovim-ai-agent")
end

--- @return string
function M.get_model()
  return Shared.get().model
end

--- @return neovim_ai_agent.Providers.BaseProvider
function M.get_provider()
  return Shared.get().provider_override or Providers.OpenCodeProvider
end

--- @param provider neovim_ai_agent.Providers.BaseProvider
--- @return neovim_ai_agent
function M.set_provider(provider)
  local state = Shared.get()
  state.provider_override = provider
  if provider._get_default_model then
    state.model = provider._get_default_model()
  end
  return require("neovim-ai-agent")
end

return M
