local M = {}

--- @alias neovim_ai_agent.Providers.on_complete fun(status: neovim_ai_agent.Prompt.EndingState, response: string): nil
--- @class neovim_ai_agent.Providers.PartialObserver
--- @field on_complete neovim_ai_agent.Providers.on_complete
--- @field on_stdout? fun(line: string): nil
--- @field on_stderr? fun(line: string): nil
--- @field on_start? fun(): nil

--- @param context neovim_ai_agent.Prompt
--- @param obs_or_fn neovim_ai_agent.Providers.PartialObserver | neovim_ai_agent.Providers.on_complete
--- @return neovim_ai_agent.Providers.Observer
M.make_observer = function(context, obs_or_fn)
  --- @type neovim_ai_agent.Providers.PartialObserver
  local obs = type(obs_or_fn) == "table" and obs_or_fn
    or {
      on_complete = obs_or_fn,
    }
  return {
    on_start = function()
      if obs.on_start then
        obs.on_start()
      end
    end,
    on_complete = function(status, res)
      pcall(obs.on_complete, status, res)
      vim.schedule(function()
        context:stop()
        context.neovim_ai_agent:sync()
      end)
    end,
    on_stderr = function(line)
      if obs.on_stderr then
        obs.on_stderr(line)
      end
    end,
    on_stdout = function(line)
      if obs.on_stdout then
        obs.on_stdout(line)
      end
    end,
  } --[[@as neovim_ai_agent.Providers.Observer ]]
end

---@param clean_up_fn fun(): nil
---@return fun(): nil
M.make_clean_up = function(clean_up_fn)
  local called = false
  local function clean_up()
    if called then
      return
    end
    called = true
    clean_up_fn()
  end
  return clean_up
end

return M
