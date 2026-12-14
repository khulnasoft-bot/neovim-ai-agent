local Window = require("neovim-ai-agent.window")
local Point = require("neovim-ai-agent.geo").Point

--- @class neovim_ai_agent.SelectWindow.ActionCtx
--- @field win neovim_ai_agent.window.Window
--- @field idx number | nil
--- @field line string
--- @field refresh fun(lines: string[]): nil

local function cursor_line(win)
  local point = Point:from_cursor()
  return point:line(win.buf_id) or ""
end

local function parse_idx(line)
  return tonumber(vim.fn.matchstr(line, "^\\d\\+"))
end

local ACTION_LABELS = {
  d = "delete",
  r = "retry",
  o = "cycle operation filter",
  e = "cycle state filter",
}

--- @param lines string[]
---@param cb fun(idx: number): nil
--- @param actions? table<string, fun(ctx: neovim_ai_agent.SelectWindow.ActionCtx): nil>
local function select_window(lines, cb, actions)
  actions = actions or {}
  local keymap = { enter = "select" }
  for key in pairs(actions) do
    keymap[key] = ACTION_LABELS[key] or key
  end
  local win = Window.capture_select_input("Select", {
    content = lines,
    keymap = keymap,
    cb = function(success, result)
      if not success or result == "" then
        return
      end

      local idx = parse_idx(result)
      if idx == nil then
        return
      end
      local r = lines[idx]
      if not r then
        return
      end
      cb(idx)
    end,
  })

  if not win then
    return nil
  end

  local function refresh(new_lines)
    if not Window.valid(win.win_id) then
      return
    end
    vim.bo[win.buf_id].modifiable = true
    vim.api.nvim_buf_set_lines(win.buf_id, 0, -1, false, new_lines)
    vim.bo[win.buf_id].modifiable = false
    vim.bo[win.buf_id].readonly = true
  end

  for key, action in pairs(actions) do
    vim.keymap.set("n", key, function()
      if not Window.valid(win.win_id) then
        return
      end
      local line = cursor_line(win)
      action({
        win = win,
        idx = parse_idx(line),
        line = line,
        refresh = refresh,
      })
    end, { buffer = win.buf_id, nowait = true })
  end

  return win
end

return select_window
