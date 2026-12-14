-- luacheck: globals describe it assert before_each after_each
local neovim_ai_agent = require("neovim-ai-agent")
local test_utils = require("neovim-ai-agent.test.test_utils")
local QFix = require("neovim-ai-agent.ops.qfix")
local eq = assert.are.same

describe("qfix tracking", function()
  local provider
  local bufnr
  local filename

  before_each(function()
    provider = test_utils.TestProvider.new()
    neovim_ai_agent.setup(test_utils.get_test_setup_options({}, provider))

    filename = vim.fn.tempname() .. ".lua"
    bufnr = vim.api.nvim_create_buf(true, false)
    vim.api.nvim_buf_set_name(bufnr, filename)
    vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { "one", "two", "three" })
    vim.api.nvim_set_current_buf(bufnr)
  end)

  after_each(function()
    pcall(vim.api.nvim_buf_delete, bufnr, { force = true })
    test_utils.clean_files()
  end)

  --- @param response string
  --- @return neovim_ai_agent.Prompt
  local function search(response)
    local xid = neovim_ai_agent.search({ additional_prompt = "find it" })
    provider:resolve("success", response)
    test_utils.next_frame()
    return neovim_ai_agent.__get_state().tracking.id_to_request[xid]
  end

  it("resolves quickfix entries to live mark positions after edits", function()
    local context = search(filename .. ":2:1,hit note")
    local mark = context.qfix_marks[1]
    assert(mark, "expected a tracking mark for a loaded buffer")

    local items = vim.fn.getqflist()
    eq(2, items[1].lnum)

    vim.api.nvim_buf_set_lines(bufnr, 0, 0, false, { "inserted" })
    neovim_ai_agent.open_qfix_for_request(context)

    items = vim.fn.getqflist()
    eq(3, items[1].lnum)
    eq(bufnr, items[1].bufnr)
  end)

  it("flags entries as stale when the buffer is wiped", function()
    local context = search(filename .. ":2:1,hit note")
    assert(context.qfix_marks[1], "expected a tracking mark")

    vim.api.nvim_buf_delete(bufnr, { force = true })
    bufnr = -1

    local items = QFix.to_qflist(context)
    eq(false, items[1].valid)
    assert(
      items[1].text:find("%[stale%]"),
      "expected stale marker in text, got: " .. items[1].text
    )
  end)

  it("keeps recorded positions for files without a loaded buffer", function()
    local missing = "/tmp/definitely-missing-dir-xyz/file.lua"
    local context = search(missing .. ":5:3,note")

    eq(0, #context.qfix_marks)

    local items = QFix.to_qflist(context)
    eq(5, items[1].lnum)
    eq(3, items[1].col)
    eq(nil, items[1].valid)
  end)

  it("creates no marks for cancelled requests", function()
    local xid = neovim_ai_agent.search({ additional_prompt = "find it" })
    provider:resolve("cancelled", "")
    test_utils.next_frame()

    local context = neovim_ai_agent.__get_state().tracking.id_to_request[xid]
    eq(0, #(context.qfix_marks or {}))
  end)

  it("removes marks when requests leave history", function()
    local context = search(filename .. ":2:1,hit note")
    local mark = context.qfix_marks[1]
    assert(mark, "expected a tracking mark")

    neovim_ai_agent.clear_previous_requests()
    eq(0, #context.qfix_marks)

    local pos =
      vim.api.nvim_buf_get_extmark_by_id(mark.buffer, mark.nsid, mark.id, {})
    eq({}, pos)
  end)
end)
