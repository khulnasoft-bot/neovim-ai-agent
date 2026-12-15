local Tracking = require("neovim-ai-agent.state.tracking")
local Logger = require("neovim-ai-agent.logger.logger")
local Window = require("neovim-ai-agent.window")
local select_window = require("neovim-ai-agent.window.select-window")
local Shared = require("neovim-ai-agent.api.shared")
local Operations = require("neovim-ai-agent.api.operations")
local Ui = require("neovim-ai-agent.api.ui")

local M = {}

local OP_FILTERS = { "all", "search", "vibe", "visual", "tutorial" }
local STATE_FILTERS = { "all", "success", "failed", "cancelled" }

local function cycle_filter(filter, values)
  local idx = 1
  for i, v in ipairs(values) do
    if v == filter then
      idx = i
      break
    end
  end
  return values[(idx % #values) + 1]
end

--- History browser. Lists terminal-state requests newest first and supports
--- filtering by operation (o) and state (e), deleting (d), retrying (r),
--- and following up on provider sessions (f).
function M.open()
  local state = Shared.get()
  local filter = { operation = "all", state = "all" }
  local current = { requests = {}, lines = {} }

  local function rebuild()
    local operation = filter.operation ~= "all" and filter.operation or nil
    local terminal = filter.state ~= "all" and filter.state or nil
    current.requests = {}
    local filtered = state.tracking:filter(operation, terminal)
    local decorated = {}
    for i, r in ipairs(filtered) do
      if r.state ~= "requesting" and r.state ~= "ready" then
        table.insert(decorated, { request = r, order = i })
      end
    end
    table.sort(decorated, function(a, b)
      local sa = a.request.started_at or 0
      local sb = b.request.started_at or 0
      if sa ~= sb then
        return sa > sb
      end
      return a.order > b.order
    end)
    for _, d in ipairs(decorated) do
      table.insert(current.requests, d.request)
    end
    current.lines = Tracking.to_selectable_list(current.requests)
    return current.lines
  end

  local function open_request(r)
    if r.state ~= "success" then
      Window.display_centered_message({
        string.format("request state: %s", r.state),
        "press r to retry or d to delete it",
      })
      return
    end
    if r.operation == "visual" then
      --- TODO: this is its own work item for being able to have a global mark
      --- section in which i keep track of marks for the lifetime of the
      --- editor and when you close the editor, then it should lose them
      print("visual not supported: i will figure this out... at some point")
    elseif r.operation == "search" or r.operation == "vibe" then
      Ui.open_qfix_for_request(r)
    elseif r.operation == "tutorial" then
      Ui.open_tutorial(r)
    end
  end

  local actions = {
    d = function(ctx)
      local r = ctx.idx and current.requests[ctx.idx]
      if not r then
        return
      end
      state.tracking:delete(r)
      state:sync()
      ctx.refresh(rebuild())
    end,
    r = function(ctx)
      local r = ctx.idx and current.requests[ctx.idx]
      if not r or r.state == "requesting" or r.state == "ready" then
        return
      end
      Window.clear_active_popups()
      Operations.retry(r)
    end,
    f = function(ctx)
      local r = ctx.idx and current.requests[ctx.idx]
      if not r or r.state == "requesting" or r.state == "ready" then
        return
      end
      if r.operation ~= "search" and r.operation ~= "vibe" then
        vim.notify(
          "neovim-ai-agent: follow-up is only supported for search and vibe",
          vim.log.levels.WARN
        )
        return
      end
      Window.clear_active_popups()
      Operations.followup(r, {})
    end,
    o = function(ctx)
      filter.operation = cycle_filter(filter.operation, OP_FILTERS)
      ctx.refresh(rebuild())
    end,
    e = function(ctx)
      filter.state = cycle_filter(filter.state, STATE_FILTERS)
      ctx.refresh(rebuild())
    end,
  }

  select_window(rebuild(), function(idx)
    local r = current.requests[idx]
    if r then
      open_request(r)
    end
  end, actions)
end

function M.view_logs()
  local state = Shared.get()
  local requests = state.tracking.history
  local str_requests = Tracking.to_selectable_list(requests)
  select_window(str_requests, function(idx)
    local r = requests[idx]
    local logs = Logger.logs_by_id(r.xid)
    if logs == nil then
      logs = { "No logs found for request: " .. r.xid }
    end
    Window.display_full_screen_message(logs)
  end)
end

function M.stop_all_requests()
  Shared.get().tracking:stop_all_requests()
end

function M.clear_previous_requests()
  Shared.get().tracking:clear_history()
end

return M
