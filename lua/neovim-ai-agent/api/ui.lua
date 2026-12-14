local Window = require("neovim-ai-agent.window")
local QFix = require("neovim-ai-agent.ops.qfix")
local Shared = require("neovim-ai-agent.api.shared")

local M = {}

--- @param request neovim_ai_agent.Prompt
function M.open_qfix_for_request(request)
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

--- @param context neovim_ai_agent.Prompt
function M.open_tutorial(context)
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

function M.info()
  local state = Shared.get()
  local info = {}
  state:refresh_rules()
  table.insert(
    info,
    string.format("Previous Requests: %d", state.tracking:completed())
  )
  table.insert(
    info,
    string.format("custom rules(%d):", #(state.rules.custom or {}))
  )
  for _, rule in ipairs(state.rules.custom or {}) do
    table.insert(info, string.format("* %s", rule.name))
  end
  Window.display_centered_message(info)
end

return M
