-- luacheck: globals describe it assert before_each after_each
local neovim_ai_agent = require("neovim-ai-agent")
local Prompt = require("neovim-ai-agent.prompt")
local Window = require("neovim-ai-agent.window")
local ops = require("neovim-ai-agent.ops")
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

describe("clean up and observer failures", function()
  before_each(function()
    vim.api.nvim_list_uis = nvim_list_uis
  end)
  after_each(function()
    vim.api.nvim_list_uis = original_nvim_list_uis
    local state = neovim_ai_agent.__get_state()
    if state and state.status_window then
      state.status_window:stop()
    end
    Window.clear_active_popups()
  end)

  it(
    "observer callback errors are logged and transition success to failed",
    function()
      local provider = test_utils.test_setup(content, 2, 4)
      local state = neovim_ai_agent.__get_state()
      local context = Prompt.search(state)

      context:start_request({
        on_start = function() end,
        on_complete = function()
          error("callback exploded")
        end,
        on_stdout = function() end,
        on_stderr = function() end,
      })

      provider:resolve("success", "results are in")
      eq("failed", context.state)
      eq(0, #Window.active_windows)

      test_utils.next_frame()
      eq("failed", context.state)
      eq(0, #Window.active_windows)
    end
  )

  it("malformed provider responses fail instead of silent success", function()
    local provider = test_utils.test_setup(content, 2, 4)
    local state = neovim_ai_agent.__get_state()
    local context = Prompt.search(state)

    ops.search(context, { additional_prompt = "find the bugs" })
    eq(1, state.tracking:active_count())

    -- a nil response cannot be parsed into quickfix entries
    provider:resolve("success", nil)
    test_utils.next_frame()

    eq("failed", context.state)
    eq(0, #Window.active_windows)
  end)

  it(
    "unparseable responses complete successfully with no quickfix items",
    function()
      local provider = test_utils.test_setup(content, 2, 4)
      local state = neovim_ai_agent.__get_state()
      local context = Prompt.search(state)

      ops.search(context, { additional_prompt = "find the bugs" })
      provider:resolve("success", "total garbage\nno locations here")
      test_utils.next_frame()

      eq("success", context.state)
      eq(0, #context:qfix_data())
    end
  )

  it("cleanup callbacks run once and their failures are isolated", function()
    local provider = test_utils.test_setup(content, 2, 4)
    local state = neovim_ai_agent.__get_state()
    local context = Prompt.search(state)

    local runs = { first = 0, second = 0 }
    context:add_clean_up(function()
      runs.first = runs.first + 1
      error("cleanup boom")
    end)
    context:add_clean_up(function()
      runs.second = runs.second + 1
    end)

    ops.search(context, { additional_prompt = "find the bugs" })
    provider:resolve("success", "total garbage")
    test_utils.next_frame()

    eq("success", context.state)
    eq(1, runs.first)
    eq(1, runs.second)
  end)

  it("state synchronization runs once at the terminal boundary", function()
    local provider = test_utils.test_setup(content, 2, 4)
    local state = neovim_ai_agent.__get_state()
    local context = Prompt.search(state)

    local syncs = 0
    local orig_sync = state.sync
    state.sync = function(self_arg)
      syncs = syncs + 1
      return orig_sync(self_arg)
    end

    ops.search(context, { additional_prompt = "find the bugs" })
    provider:resolve("success", "total garbage")
    test_utils.next_frame()

    eq("success", context.state)
    eq(1, syncs)
  end)
end)
