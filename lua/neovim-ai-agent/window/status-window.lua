local Window = require("neovim-ai-agent.window")
local Consts = require("neovim-ai-agent.consts")
local Throbber = require("neovim-ai-agent.ops.throbber")

--- @alias neovim_ai_agent.StatusWindow.State "init" | "running"

--- @class neovim_ai_agent.StatusWindow.Opts
--- this is pure a class for testing.   helps controls timings
--- @docs include
--- @field throbber_opts neovim_ai_agent.Throbber.Opts | nil
--- options for the throbber in the top left
--- @field in_flight_interval number | nil
--- frequency in which the in-flight interval checks to see if it should be
--- displayed / removed
--- @field enable boolean | nil
--- defaults to true

--- @param opts neovim_ai_agent.StatusWindow.Opts | nil
--- @return neovim_ai_agent.StatusWindow.Opts
local function default_opts(opts)
  opts = opts or {}
  opts.throbber_opts = opts.throbber_opts
    or {
      throb_time = Consts.throbber_throb_time,
      cooldown_time = Consts.throbber_cooldown_time,
      tick_time = Consts.throbber_tick_time,
    }
  opts.in_flight_interval = opts.in_flight_interval
    or Consts.show_in_flight_requests_loop_time
  opts.enable = opts.enable == nil and true or opts.enable
  return opts
end

--- @class neovim_ai_agent.StatusWindow
--- @field opts neovim_ai_agent.StatusWindow.Opts
--- @field state neovim_ai_agent.StatusWindow.State
--- @field win neovim_ai_agent.window.Window | nil
--- @field throbber neovim_ai_agent.Throbber | nil
--- @field neovim_ai_agent neovim_ai_agent.State
local StatusWindow = {}
StatusWindow.__index = StatusWindow

--- @param neovim_ai_agent neovim_ai_agent.State
--- @param opts neovim_ai_agent.StatusWindow.Opts | nil
function StatusWindow.new(neovim_ai_agent, opts)
  return setmetatable({
    opts = default_opts(opts),
    state = "init",
    neovim_ai_agent = neovim_ai_agent,
  }, StatusWindow)
end

--- Destroys the status window and throbber if they exist. Idempotent.
function StatusWindow:_destroy_window()
  if self.throbber then
    self.throbber:stop()
  end

  local win = self.win
  if win ~= nil then
    Window.close(win)
  end
  self.win = nil
  self.throbber = nil
end

--- Creates the status window and starts its throbber. The throbber only
--- renders the window contents; creation and removal are owned by sync().
--- @return boolean
function StatusWindow:_open_window()
  local ok, win = pcall(Window.status_window)
  if not ok then
    --- TODO: There needs to be a way to display logs for "all active requests"
    --- this is its own activity and should not be added to any work set
    return false
  end

  local throb = Throbber.new(function(throb)
    local current = self.win
    if current == nil or not Window.valid(current) then
      return
    end
    if not Window.is_active_window(current) then
      return
    end

    local count = self.neovim_ai_agent.tracking:active_count()

    --- @type string[]
    local lines = {
      throb .. " requests(" .. tostring(count) .. ") " .. throb,
    }

    for _, c in ipairs(self.neovim_ai_agent.tracking:active()) do
      if c.state == "requesting" then
        table.insert(lines, c.operation)
      end
    end

    Window.resize(current, #lines[1], #lines)
    vim.api.nvim_buf_set_lines(current.buf_id, 0, -1, false, lines)
  end, self.opts.throbber_opts)

  self.win = win
  self.throbber = throb

  throb:start()
  return true
end

--- Reconciles the status window with the requests currently in flight.
--- This is the single owner of status window creation and removal; it is
--- called synchronously on request lifecycle events and on a timer as a
--- safety net for windows closed outside of this class.
function StatusWindow:sync()
  if self.state ~= "running" or not self.opts.enable then
    self:_destroy_window()
    return
  end

  Window.refresh_active_windows()

  local current_win = self.win
  if current_win ~= nil and not Window.is_active_window(current_win) then
    self:_destroy_window()
    current_win = nil
  end

  if self.neovim_ai_agent.tracking:active_count() == 0 then
    self:_destroy_window()
    return
  end

  if current_win == nil then
    self:_open_window()
  end
end

function StatusWindow:_run_loop()
  if self.state ~= "running" then
    self:_destroy_window()
    return
  end

  self:sync()

  vim.defer_fn(function()
    self:_run_loop()
  end, self.opts.in_flight_interval)
end

function StatusWindow:start()
  if not self.opts.enable then
    return
  end

  assert(
    self.state == "init",
    "you cannot start an inflight request if we are not in init state: "
      .. self.state
  )

  self.state = "running"
  self:_run_loop()
end

function StatusWindow:stop()
  self.state = "init"
  self:_destroy_window()
end

return StatusWindow
