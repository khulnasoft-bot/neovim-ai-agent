-- luacheck: globals describe it assert before_each after_each
local neovim_ai_agent = require("neovim-ai-agent")
local Prompt = require("neovim-ai-agent.prompt")
local Window = require("neovim-ai-agent.window")
local ops = require("neovim-ai-agent.ops")
local Providers = require("neovim-ai-agent.providers")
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

--- A provider backed by a real subprocess so cancellation can be observed
--- through vim.system process termination.
local SleepProvider = setmetatable({}, { __index = Providers.BaseProvider })

function SleepProvider._build_command()
  return { "sleep", "30" }
end

function SleepProvider._get_provider_name()
  return "SleepProvider"
end

describe("request cancellation", function()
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
    "stop_all_requests cancels and a late success cannot overwrite it",
    function()
      local provider = test_utils.test_setup(content, 2, 4)
      local state = neovim_ai_agent.__get_state()
      local context = Prompt.search(state)

      ops.search(context, { additional_prompt = "find the bugs" })
      eq(1, state.tracking:active_count())
      eq(1, #Window.active_windows)

      neovim_ai_agent.stop_all_requests()

      eq("cancelled", context.state)
      eq(0, state.tracking:active_count())
      eq(0, #Window.active_windows)

      -- a racing provider reporting success after cancellation must be rejected
      provider.requests[1].observer.on_complete("success", "late result")
      eq("cancelled", context.state)

      test_utils.next_frame()
      eq("cancelled", context.state)
      eq(0, #Window.active_windows)

      -- cancelled requests are distinguishable from failures and are never
      -- serialized as successful history
      assert.is_true(context:is_cancelled())
      eq(0, #state.tracking:successful())
      eq(0, #state.tracking:serialize().requests)
    end
  )

  it("duplicate completions after success are ignored", function()
    local provider = test_utils.test_setup(content, 2, 4)
    local state = neovim_ai_agent.__get_state()
    local context = Prompt.search(state)

    ops.search(context, { additional_prompt = "find the bugs" })
    local request = provider.requests[1]

    provider:resolve("success", "total garbage")
    test_utils.next_frame()
    eq("success", context.state)

    request.observer.on_complete("failed", "late failure")
    test_utils.next_frame()
    eq("success", context.state)
  end)

  it("stop_all_requests terminates the provider process", function()
    neovim_ai_agent.setup(test_utils.get_test_setup_options({}, SleepProvider))
    test_utils.create_file(content, "lua", 2, 4)

    local state = neovim_ai_agent.__get_state()
    local context = Prompt.search(state)

    ops.search(context, { additional_prompt = "find the bugs" })
    eq("requesting", context.state)
    eq(1, #Window.active_windows)

    local proc = context._proc
    assert.is_not_nil(proc)
    local pid = proc.pid

    neovim_ai_agent.stop_all_requests()
    eq("cancelled", context.state)
    eq(0, state.tracking:active_count())
    eq(0, #Window.active_windows)

    -- the subprocess is actually terminated
    local dead = vim.wait(2000, function()
      return not vim.uv.kill(pid, 0)
    end, 20)
    assert.is_true(dead)

    test_utils.next_frame()
    eq("cancelled", context.state)
    eq(0, #Window.active_windows)
  end)
end)
