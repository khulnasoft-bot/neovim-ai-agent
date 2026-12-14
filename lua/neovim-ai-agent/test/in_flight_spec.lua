-- luacheck: globals describe it assert before_each after_each
local neovim_ai_agent = require("neovim-ai-agent")
local Prompt = require("neovim-ai-agent.prompt")
local Window = require("neovim-ai-agent.window")
local test_utils = require("neovim-ai-agent.test.test_utils")
local eq = assert.are.same

local content = {
  "local function foo()",
  "  return 1",
  "end",
}

--- You have to override this or else things will crash since the ui itself
--- does not exist.  this is a headless test so i fake it by returning a very
--- simple ui of 120x40
local original_nvim_list_uis = vim.api.nvim_list_uis
local function nvim_list_uis()
  return {
    { width = 120, height = 40 },
  }
end

describe("in_flight window", function()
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

  it("shows active requests and clears when request completes", function()
    local provider = test_utils.test_setup(content, 2, 4)
    local state = neovim_ai_agent.__get_state()
    local context = Prompt.search(state)

    context:start_request()

    -- window creation is synchronous with request start
    eq(1, #Window.active_windows)

    local win = Window.active_windows[1]
    eq("status", win.type)

    -- a window closed externally is recreated on the next sync
    vim.api.nvim_win_close(win.win_id, true)
    state.status_window:sync()
    eq(1, #Window.active_windows)

    local next_win = Window.active_windows[1]
    eq(true, win.win_id ~= next_win.win_id)

    provider:resolve("success", "results are in")

    -- terminal transitions remove the window synchronously
    eq(0, #Window.active_windows)
    test_utils.next_frame()
    eq(0, #Window.active_windows)
  end)

  it("enable false == do not show in flight", function()
    local provider = test_utils.test_setup(content, 2, 4, "lua", {
      in_flight_options = { enable = false },
    })
    local state = neovim_ai_agent.__get_state()
    local context = Prompt.search(state)

    context:start_request()
    eq(0, #Window.active_windows)

    provider:resolve("success", "results are in")
    eq(0, #Window.active_windows)
  end)

  it("clears the window when a request fails", function()
    local provider = test_utils.test_setup(content, 2, 4)
    local state = neovim_ai_agent.__get_state()
    local context = Prompt.search(state)

    context:start_request()
    eq(1, #Window.active_windows)

    provider:resolve("failed", "something broke")
    eq("failed", context.state)
    eq(0, #Window.active_windows)
  end)

  it("clears the window when a request is cancelled", function()
    local provider = test_utils.test_setup(content, 2, 4)
    local state = neovim_ai_agent.__get_state()
    local context = Prompt.search(state)

    context:start_request()
    eq(1, #Window.active_windows)

    context:cancel()
    eq("cancelled", context.state)
    eq(0, #Window.active_windows)

    -- a late provider completion must not resurrect the window
    provider:resolve("success", "late result")
    eq(0, #Window.active_windows)
  end)

  it("clears the window when all requests are stopped", function()
    local provider = test_utils.test_setup(content, 2, 4)
    local state = neovim_ai_agent.__get_state()
    local context = Prompt.search(state)

    context:start_request()
    eq(1, #Window.active_windows)

    neovim_ai_agent.stop_all_requests()
    eq(0, #Window.active_windows)

    provider:resolve("success", "late result")
    eq(0, #Window.active_windows)
  end)

  it("shows a single window for simultaneous requests", function()
    local provider = test_utils.test_setup(content, 2, 4)
    local state = neovim_ai_agent.__get_state()

    local search = Prompt.search(state)
    local vibe = Prompt.vibe(state)

    search:start_request()
    vibe:start_request()

    eq(2, state.tracking:active_count())
    eq(1, #Window.active_windows)

    -- completing one request keeps the window for the other
    provider:resolve_request(provider.requests[1], "success", "first")
    eq(1, state.tracking:active_count())
    eq(1, #Window.active_windows)

    provider:resolve_request(provider.requests[1], "success", "second")
    eq(0, state.tracking:active_count())
    eq(0, #Window.active_windows)
  end)

  it("tears down the previous status window on repeated setup", function()
    local provider_a = test_utils.test_setup(content, 2, 4)
    local state_a = neovim_ai_agent.__get_state()
    local context_a = Prompt.search(state_a)
    context_a:start_request()
    eq(1, #Window.active_windows)

    -- a second setup replaces plugin state and must stop the old lifecycle
    local provider_b = test_utils.test_setup(content, 2, 4)
    eq(0, #Window.active_windows)

    local state_b = neovim_ai_agent.__get_state()
    local context_b = Prompt.search(state_b)
    context_b:start_request()
    eq(1, #Window.active_windows)

    provider_b:resolve("success", "done")
    eq(0, #Window.active_windows)

    -- the stale provider resolving against the old state is harmless
    provider_a:resolve("success", "stale")
    eq(0, #Window.active_windows)
  end)
end)
