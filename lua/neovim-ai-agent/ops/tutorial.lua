local CleanUp = require("neovim-ai-agent.ops.clean-up")
local Window = require("neovim-ai-agent.window")
local make_prompt = require("neovim-ai-agent.ops.make-prompt")

local make_observer = CleanUp.make_observer

--- @param context neovim_ai_agent.Prompt
---@param response string
---@return neovim_ai_agent.Prompt.Data.Tutorial
local function open_tutorial(context, response)
  local content = vim.split(response, "\n")

  --- @type neovim_ai_agent.Prompt.Data.Tutorial
  local data = {
    type = "tutorial",
    buffer = 0,
    window = 0,
    xid = context.xid,
    tutorial = content,
  }
  context.data = data

  -- the split is a result window: defer it while interactive popups are open
  Window.queue_action(function()
    local win = Window.create_split(content)
    data.buffer = win.buffer
    data.window = win.win
  end)
  return data
end

--- @param context neovim_ai_agent.Prompt
---@param opts neovim_ai_agent.ops.Opts
local function tutorial(context, opts)
  opts = opts or {}

  local logger = context.logger:set_area("tutorial")
  logger:debug("starting", "with opts", opts)

  local prompt, refs = make_prompt(
    context,
    context.neovim_ai_agent.prompts.prompts.tutorial(),
    opts
  )

  context:add_references(refs)
  context:add_prompt_content(prompt)

  context:start_request(make_observer(function(status, response)
    if status == "cancelled" then
      logger:debug("cancelled")
    elseif status == "failed" then
      logger:error(
        "failed",
        "error response",
        response or "no response provided"
      )
    elseif status == "success" then
      open_tutorial(context, response)
    end
  end))
end
return tutorial
