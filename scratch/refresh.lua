---@diagnostic disable-next-line: undefined-global
R("neovim-ai-agent")
local neovim_ai_agent = require("neovim-ai-agent")
local Window = require("neovim-ai-agent.window")
neovim_ai_agent.setup({
  completion = {
    custom_rules = {
      "~/personal/skills/skills",
    },
    source = "cmp",
  },
})

Window.capture_input("test", {
  cb = function(_, _)
    print("results")
  end,
  on_load = function()
    print("on_load")
    require("neovim-ai-agent.extensions").setup_buffer(require("neovim-ai-agent").__get_state())
  end,
  rules = neovim_ai_agent.__get_state().rules,
})
