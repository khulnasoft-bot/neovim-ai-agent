local Mark = require("neovim-ai-agent.ops.marks")
local Point = require("neovim-ai-agent.geo").Point

local M = {}

--- Attaches a tracking extmark to every quickfix entry whose target resolves
--- to an already-loaded buffer. Entries for unloaded or missing files keep
--- their recorded positions. Marks live outside the visual-operation marks so
--- they survive request cleanup and keep reopened results accurate.
--- @param context neovim_ai_agent.Prompt
--- @param items neovim_ai_agent.Search.Result[]
function M.attach(context, items)
  context.qfix_marks = context.qfix_marks or {}
  for i, item in ipairs(items) do
    local buf = vim.fn.bufnr(item.filename)
    if buf ~= -1 and vim.fn.bufloaded(buf) == 1 then
      local row = item.lnum - 1
      local lines = vim.api.nvim_buf_get_lines(buf, row, row + 1, false)
      if #lines > 0 then
        local col = math.min(item.col, #lines[1] + 1)
        local ok, mark =
          pcall(Mark.mark_point, buf, Point:from_1_based(item.lnum, col))
        if ok then
          context.qfix_marks[i] = mark
        end
      end
    end
  end
end

--- Rebuilds quickfix items from live marks so reopened results point at the
--- current line after edits. Entries whose buffer was wiped or whose mark was
--- deleted are flagged invalid (shown as stale) instead of pointing at the
--- wrong lines. Requests restored from disk have no marks and fall back to
--- the recorded positions.
--- @param context neovim_ai_agent.Prompt
--- @return table[]
function M.to_qflist(context)
  local data = context.data or {}
  local items = (data.type == "search" or data.type == "vibe")
      and data.qfix_items
    or {}
  local marks = context.qfix_marks or {}
  local out = {}
  for i, item in ipairs(items) do
    --- @type table
    local qf = {
      filename = item.filename,
      lnum = item.lnum,
      col = item.col,
      text = item.text,
    }
    local mark = marks[i]
    if mark then
      local live = false
      if vim.api.nvim_buf_is_valid(mark.buffer) then
        local pos = vim.api.nvim_buf_get_extmark_by_id(
          mark.buffer,
          mark.nsid,
          mark.id,
          {}
        )
        if #pos > 0 then
          qf.bufnr = mark.buffer
          qf.filename = nil
          qf.lnum = pos[1] + 1
          qf.col = pos[2] + 1
          live = true
        end
      end
      if not live then
        qf.valid = false
        qf.text = (qf.text ~= "" and qf.text .. " " or "") .. "[stale]"
      end
    end
    table.insert(out, qf)
  end
  return out
end

--- Deletes every tracked quickfix mark. Called when a request leaves history
--- so marks do not accumulate in buffers.
--- @param context neovim_ai_agent.Prompt
function M.clear(context)
  for _, mark in pairs(context.qfix_marks or {}) do
    pcall(function()
      if vim.api.nvim_buf_is_valid(mark.buffer) then
        mark:delete()
      end
    end)
  end
  context.qfix_marks = {}
end

return M
