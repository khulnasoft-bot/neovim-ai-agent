local Files = require("neovim-ai-agent.extensions.files")

--- @class neovim_ai_agent.Extensions.Source
--- @field init_for_buffer fun(neovim_ai_agent: neovim_ai_agent.State): nil
--- @field init fun(neovim_ai_agent: neovim_ai_agent.State): nil
--- @field refresh_state fun(neovim_ai_agent: neovim_ai_agent.State): nil

--- @param completion neovim_ai_agent.Completion | nil
--- @return neovim_ai_agent.Extensions.Source | nil
local function get_source(completion)
  local source = completion and completion.source or "native"

  if source == "native" then
    local ok, native = pcall(require, "neovim-ai-agent.extensions.native")
    if not ok then
      vim.notify(
        "[neovim-ai-agent] Failed to load native completions",
        vim.log.levels.ERROR
      )
      return
    end
    return native
  end

  if source == "cmp" then
    local ok, cmp = pcall(require, "neovim-ai-agent.extensions.cmp")
    if not ok then
      vim.notify(
        '[neovim-ai-agent] nvim-cmp is not installed. Install hrsh7th/nvim-cmp or use source = "blink" or "native"',
        vim.log.levels.WARN
      )
      return
    end
    return cmp
  end
  if source == "blink" then
    local ok, _ = pcall(require, "blink.compat")
    if not ok then
      vim.notify(
        "[neovim-ai-agent] blink.compat is required for blink source. Install: "
          .. "{ 'saghen/blink.compat', version = '2.*' }",
        vim.log.levels.ERROR
      )
      return
    end
    local cmp_ok, cmp = pcall(require, "neovim-ai-agent.extensions.cmp")
    if not cmp_ok then
      vim.notify(
        "[neovim-ai-agent] neovim-ai-agent completion module failed to load",
        vim.log.levels.ERROR
      )
      return
    end
    return cmp
  end
end

return {
  --- @param neovim_ai_agent neovim_ai_agent.State
  init = function(neovim_ai_agent)
    local source = get_source(neovim_ai_agent.completion)
    if not source then
      return
    end
    source.init(neovim_ai_agent)
  end,

  capture_project_root = function()
    local cwd = vim.fn.getcwd()
    local git_root = vim.fs.root(cwd, ".git")
    Files.set_project_root(git_root or cwd)
  end,

  --- @param neovim_ai_agent neovim_ai_agent.State
  setup_buffer = function(neovim_ai_agent)
    local source = get_source(neovim_ai_agent.completion)
    if not source then
      return
    end
    source.init_for_buffer(neovim_ai_agent)
  end,

  --- @param neovim_ai_agent neovim_ai_agent.State
  refresh = function(neovim_ai_agent)
    local source = get_source(neovim_ai_agent.completion)
    if not source then
      return
    end
    source.refresh_state(neovim_ai_agent)
  end,
}
