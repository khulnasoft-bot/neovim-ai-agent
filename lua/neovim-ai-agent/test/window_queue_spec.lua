-- luacheck: globals describe it assert before_each after_each
local neovim_ai_agent = require("neovim-ai-agent")
local Window = require("neovim-ai-agent.window")
local test_utils = require("neovim-ai-agent.test.test_utils")
local eq = assert.are.same

describe("window action queue", function()
  local provider
  local previous_list_uis
  local previous_capture_input

  before_each(function()
    provider = test_utils.TestProvider.new()
    neovim_ai_agent.setup(test_utils.get_test_setup_options({
      in_flight_options = { enable = false },
    }, provider))
    test_utils.create_file({ "local value = 1" }, "lua", 1, 0)

    previous_list_uis = vim.api.nvim_list_uis
    vim.api.nvim_list_uis = function()
      return { { width = 120, height = 40 } }
    end
    previous_capture_input = Window.capture_input
  end)

  after_each(function()
    vim.api.nvim_list_uis = previous_list_uis
    Window.capture_input = previous_capture_input
    Window.clear_active_popups()
    vim.cmd("silent! cclose")
    test_utils.clean_files()
  end)

  local function search()
    neovim_ai_agent.search({ additional_prompt = "find it" })
    provider:resolve("success", "/tmp/x.lua:1:1,note")
    test_utils.next_frame()
  end

  it("runs actions immediately when no popup is active", function()
    local ran = false
    Window.queue_action(function()
      ran = true
    end)
    assert.is_true(ran)
    eq(0, Window.pending_actions())
  end)

  it("defers result opening until interactive popups close", function()
    Window.capture_input("Prompt", { cb = function() end })
    assert.is_true(Window.has_active_window())

    search()
    -- the quickfix result must not have opened while the popup is active
    eq(1, Window.pending_actions())
    eq(0, #vim.fn.getqflist())

    Window.clear_active_popups()
    eq(0, Window.pending_actions())
    eq(1, #vim.fn.getqflist())
  end)

  it("does not let the status window block queued actions", function()
    Window.status_window() -- registers a type="status" popup

    local ran = false
    Window.queue_action(function()
      ran = true
    end)
    assert.is_true(ran)
  end)

  it("processes queued actions in order", function()
    Window.capture_input("Prompt", { cb = function() end })

    local order = {}
    Window.queue_action(function()
      table.insert(order, "first")
    end)
    Window.queue_action(function()
      table.insert(order, "second")
    end)

    Window.clear_active_popups()
    eq({ "first", "second" }, order)
  end)

  it("swallows queued action errors without breaking the queue", function()
    Window.capture_input("Prompt", { cb = function() end })

    Window.queue_action(function()
      error("boom")
    end)
    local ran = false
    Window.queue_action(function()
      ran = true
    end)

    Window.clear_active_popups()
    assert.is_true(ran)
    eq(0, Window.pending_actions())
  end)
end)
