-- luacheck: globals describe it assert before_each after_each
local neovim_ai_agent = require("neovim-ai-agent")
local Window = require("neovim-ai-agent.window")
local Logger = require("neovim-ai-agent.logger.logger")
local test_utils = require("neovim-ai-agent.test.test_utils")
local QFixHelpers = require("neovim-ai-agent.ops.qfix-helpers")
local eq = assert.are.same

local function some_window_has(str)
  local wins = vim.api.nvim_list_wins()

  for _, winid in ipairs(wins) do
    local bufnr = vim.api.nvim_win_get_buf(winid)
    local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
    local content = table.concat(lines, "\n")
    if str == content then
      return
    end
  end
  assert(
    false,
    "unable to find buffer with the str contents from an active window"
  )
end

local function qfix_items()
  local items = vim.fn.getqflist()
  local out = {}
  for _, item in ipairs(items) do
    table.insert(out, {
      filename = vim.api.nvim_buf_get_name(item.bufnr),
      col = item.col,
      lnum = item.lnum,
      text = item.text,
    })
  end
  return out
end

describe("open", function()
  local provider
  local previous_capture_select_input
  local previous_display_full_screen_message
  local previous_logs_by_id

  before_each(function()
    provider = test_utils.TestProvider.new()
    neovim_ai_agent.setup(test_utils.get_test_setup_options({}, provider))

    previous_capture_select_input = Window.capture_select_input
    previous_display_full_screen_message = Window.display_full_screen_message
    previous_logs_by_id = Logger.logs_by_id
  end)

  after_each(function()
    Window.capture_select_input = previous_capture_select_input
    Window.display_full_screen_message = previous_display_full_screen_message
    Logger.logs_by_id = previous_logs_by_id
  end)

  --- @param term "search" | "tutorial" | "vibe"
  ---@param result_str any
  local function op(term, result_str)
    neovim_ai_agent[term]({ additional_prompt = result_str })
    local out = result_str
    provider:resolve("success", out)
    test_utils.next_frame()
    return out
  end

  local function search()
    return op("search", "/tmp/foo.lua:1:1,search note")
  end

  local function vibe()
    return op("vibe", "/tmp/bar.lua:2:2,search bar note")
  end

  local function tutorial()
    return op("tutorial", "here is a large tutorial")
  end

  local function select_content(idx)
    Window.capture_select_input = function(_, opts)
      opts.cb(true, opts.content[idx])
    end
  end

  it("selects a previous search and passes edited output to vibe", function()
    local s = search()
    local v = vibe()
    local t = tutorial()

    select_content(1)
    neovim_ai_agent.open()
    some_window_has(t)

    select_content(2)
    neovim_ai_agent.open()
    eq(QFixHelpers.create_qfix_entries(v), qfix_items())

    select_content(3)
    neovim_ai_agent.open()
    eq(QFixHelpers.create_qfix_entries(s), qfix_items())
  end)

  it("views logs for selected request xid", function()
    search()
    vibe()

    local history = neovim_ai_agent:__get_state().tracking.history
    local logs_by_xid = {
      [history[1].xid] = { "search log" },
      [history[2].xid] = { "vibe log" },
    }
    Logger.logs_by_id = function(xid)
      return logs_by_xid[xid]
    end

    local shown = nil
    Window.display_full_screen_message = function(lines)
      shown = lines
    end

    select_content(1)
    neovim_ai_agent.view_logs()
    eq({ "search log" }, shown)

    select_content(2)
    neovim_ai_agent.view_logs()
    eq({ "vibe log" }, shown)
  end)
end)
