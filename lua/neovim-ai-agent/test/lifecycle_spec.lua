-- luacheck: globals describe it assert before_each after_each
local neovim_ai_agent = require("neovim-ai-agent")
local Prompt = require("neovim-ai-agent.prompt")
local Window = require("neovim-ai-agent.window")
local ops = require("neovim-ai-agent.ops")
local Range = require("neovim-ai-agent.geo").Range
local Point = require("neovim-ai-agent.geo").Point
local test_utils = require("neovim-ai-agent.test.test_utils")
local eq = assert.are.same

local content = {
  "local function foo()",
  "  return 1",
  "end",
}

local original_nvim_list_uis = vim.api.nvim_list_uis
local function nvim_list_uis()
  return {
    { width = 120, height = 40 },
  }
end

--- Starts each operation type against the test provider.
--- @param state neovim_ai_agent.State
--- @param operation "search" | "vibe" | "tutorial" | "visual"
--- @return neovim_ai_agent.Prompt
local function start_op(state, operation)
  if operation == "visual" then
    local context = Prompt.visual(state)
    local buffer = vim.api.nvim_get_current_buf()
    context.data.range =
      Range:new(buffer, Point:from_1_based(1, 1), Point:from_1_based(1, 5))
    ops.over_range(context, { additional_prompt = "do the thing" })
    return context
  elseif operation == "tutorial" then
    local context = Prompt.tutorial(state)
    ops.tutorial(context, { additional_prompt = "make a tutorial" })
    return context
  elseif operation == "vibe" then
    local context = Prompt.vibe(state)
    ops.vibe(context, { additional_prompt = "vibe code" })
    return context
  else
    local context = Prompt.search(state)
    ops.search(context, { additional_prompt = "find bugs" })
    return context
  end
end

describe("request lifecycle coverage", function()
  local provider

  before_each(function()
    vim.api.nvim_list_uis = nvim_list_uis
    provider = test_utils.test_setup(content, 2, 4)
  end)

  after_each(function()
    vim.api.nvim_list_uis = original_nvim_list_uis
    local state = neovim_ai_agent.__get_state()
    if state and state.status_window then
      state.status_window:stop()
    end
    Window.clear_active_popups()
  end)

  for _, operation in ipairs({ "search", "vibe", "tutorial", "visual" }) do
    it(operation .. " failure cleans up tracking and windows", function()
      local state = neovim_ai_agent.__get_state()
      local context = start_op(state, operation)

      provider:resolve("failed", "provider exploded")
      test_utils.next_frame()

      eq("failed", context.state)
      eq(0, state.tracking:active_count())
      eq(0, #Window.active_windows)
    end)

    it(operation .. " cancellation cleans up tracking and windows", function()
      local state = neovim_ai_agent.__get_state()
      local context = start_op(state, operation)

      neovim_ai_agent.stop_all_requests()
      test_utils.next_frame()

      eq("cancelled", context.state)
      eq(0, state.tracking:active_count())
      eq(0, #Window.active_windows)
    end)
  end

  it("unwritable tmp_dir fails the request instead of crashing", function()
    -- a regular file used as tmp_dir can never hold request files
    local blocker = vim.fn.tempname()
    local fh = assert(io.open(blocker, "w"))
    fh:write("not a directory")
    fh:close()

    local state = neovim_ai_agent.__get_state()
    state.__tmp_dir = blocker

    local context = Prompt.search(state)
    ops.search(context, { additional_prompt = "find bugs" })
    test_utils.next_frame()

    eq("failed", context.state)
    eq(0, #provider.requests)
    -- the failed request is still tracked for history/debugging
    eq(1, #state.tracking:filter("search", "failed"))
  end)
end)
