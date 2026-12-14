local Logger = require("neovim-ai-agent.logger.logger")
local StatusWindow = require("neovim-ai-agent.window.status-window")
local State = require("neovim-ai-agent.state")
local Extensions = require("neovim-ai-agent.extensions")
local Providers = require("neovim-ai-agent.providers")
local Shared = require("neovim-ai-agent.api.shared")

--- The single setup/configuration path. Validates options, builds state,
--- wires extensions, and starts the in-flight status window.
--- @param opts neovim_ai_agent.Options?
local function setup(opts)
  opts = opts or {}

  local previous_state = Shared.get_state_or_nil()
  if previous_state then
    if previous_state.status_window then
      previous_state.status_window:stop()
    end
    for _, entry in ipairs(previous_state.tracking.history) do
      entry:clear_qfix_marks()
    end
  end

  local state = State.new(opts)
  Shared.set(state)

  local crules = state.completion.custom_rules
  for i, rule in ipairs(crules) do
    local str = Shared.expand(rule)
    assert(type(str) == "string", "error parsing rule: path must be a string")
    crules[i] = str
  end

  vim.api.nvim_create_autocmd("VimLeavePre", {
    callback = function()
      state.tracking:stop_all_requests()
      state:sync()
    end,
  })

  Logger:configure(opts.logger)

  if opts.model then
    assert(type(opts.model) == "string", "opts.model is not a string")
    state.model = opts.model
  else
    local provider = opts.provider or Providers.OpenCodeProvider
    if provider._get_default_model then
      state.model = provider._get_default_model()
    end
  end

  if opts.provider_extra_args then
    assert(
      type(opts.provider_extra_args) == "table",
      "opts.provider_extra_args must be a table"
    )
    for i, arg in ipairs(opts.provider_extra_args) do
      assert(
        type(arg) == "string" and arg ~= "",
        "opts.provider_extra_args[" .. i .. "] must be a non-empty string"
      )
    end
  end

  if opts.provider_timeout ~= nil then
    assert(
      type(opts.provider_timeout) == "number" and opts.provider_timeout > 0,
      "opts.provider_timeout must be a positive number"
    )
  end

  if opts.md_files then
    assert(type(opts.md_files) == "table", "opts.md_files is not a table")
    for _, md in ipairs(opts.md_files) do
      table.insert(state.md_files, md)
    end
  end

  if opts.tmp_dir then
    assert(type(opts.tmp_dir) == "string", "opts.tmp_dir must be a string")
  end
  state.__tmp_dir = opts.tmp_dir

  state.display_errors = opts.display_errors or false
  state:refresh_rules()
  Extensions.init(state)
  Extensions.capture_project_root()

  local sw = StatusWindow.new(state, opts.in_flight_options)
  sw:start()
  state.status_window = sw
end

return {
  setup = setup,
}
