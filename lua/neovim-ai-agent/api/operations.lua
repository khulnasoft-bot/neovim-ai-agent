local ops = require("neovim-ai-agent.ops")
local Window = require("neovim-ai-agent.window")
local Prompt = require("neovim-ai-agent.prompt")
local Agents = require("neovim-ai-agent.extensions.agents")
local Extensions = require("neovim-ai-agent.extensions")
local Providers = require("neovim-ai-agent.providers")
local Shared = require("neovim-ai-agent.api.shared")

--- @param opts neovim_ai_agent.ops.Opts?
--- @return neovim_ai_agent.ops.Opts
local function process_opts(opts)
  opts = opts or {}
  for i, rule in ipairs(opts.additional_rules or {}) do
    local r = Shared.expand(rule)
    assert(
      type(r) ~= "string",
      "broken configuration.  additional_rules must never be a string"
    )
    opts.additional_rules[i] = r
  end
  return opts
end

--- @param cb fun(context: neovim_ai_agent.Prompt, o: neovim_ai_agent.ops.Opts?): nil
--- @param name string
--- @param context neovim_ai_agent.Prompt
--- @param opts neovim_ai_agent.ops.Opts
--- @param capture_content string[] | nil
local function capture_prompt(cb, name, context, opts, capture_content)
  Window.capture_input(name, {
    keymap = {
      [":w"] = "submit",
    },
    content = capture_content,

    --- @param ok boolean
    --- @param response string
    cb = function(ok, response)
      context.logger:debug(
        "capture_prompt",
        "success",
        ok,
        "response",
        response
      )
      if not ok then
        return
      end
      local rules_and_names = Agents.by_name(Shared.get().rules, response)
      opts.additional_rules = opts.additional_rules or {}
      for _, r in ipairs(rules_and_names.rules) do
        table.insert(opts.additional_rules, r)
      end
      opts.additional_prompt = response
      context.user_prompt = response
      cb(context, opts)
    end,
    on_load = function()
      Extensions.setup_buffer(Shared.get())
    end,
    rules = Shared.get().rules,
  })
end

local M = {}

--- @param opts? neovim_ai_agent.ops.Opts
--- @return neovim_ai_agent.TraceID
function M.vibe(opts)
  local o = process_opts(opts)
  local context = Prompt.vibe(Shared.get())
  if o.additional_prompt then
    context.user_prompt = o.additional_prompt
    ops.vibe(context, o)
  else
    capture_prompt(ops.vibe, "Vibe", context, o)
  end
  return context.xid
end

--- @param opts? neovim_ai_agent.ops.SearchOpts
--- @return neovim_ai_agent.TraceID
function M.search(opts)
  local o = process_opts(opts) --[[ @as neovim_ai_agent.ops.SearchOpts ]]
  local context = Prompt.search(Shared.get())
  if o.additional_prompt then
    context.user_prompt = o.additional_prompt
    ops.search(context, o)
  else
    capture_prompt(ops.search, "Search", context, o)
  end
  return context.xid
end

--- @param opts neovim_ai_agent.ops.Opts
function M.tutorial(opts)
  opts = process_opts(opts)
  local context = Prompt.tutorial(Shared.get())
  if opts.additional_prompt then
    context.user_prompt = opts.additional_prompt
    ops.tutorial(context, opts)
  else
    capture_prompt(ops.tutorial, "Tutorial", context, opts)
  end
end

--- @param opts neovim_ai_agent.ops.Opts?
--- @return neovim_ai_agent.TraceID
function M.visual(opts)
  opts = process_opts(opts)
  local context = Prompt.visual(Shared.get())
  if opts.additional_prompt then
    context.user_prompt = opts.additional_prompt
    ops.over_range(context, opts)
  else
    capture_prompt(ops.over_range, "Visual", context, opts)
  end
  return context.xid
end

--- Continues the provider session of a completed search/vibe request. The
--- new request reuses the original provider and session id; providers
--- without session support are rejected. Returns nil when the request has
--- no session to continue.
--- @param request neovim_ai_agent.Prompt
--- @param opts? neovim_ai_agent.ops.Opts
--- @return neovim_ai_agent.TraceID | nil
function M.followup(request, opts)
  opts = process_opts(opts)
  local operation = request.operation
  assert(
    operation == "search" or operation == "vibe",
    "follow-up is only supported for search and vibe requests"
  )
  assert(
    request.state ~= "requesting" and request.state ~= "ready",
    "cannot follow up a request that is still running"
  )

  local state = Shared.get()
  local name = request.provider_name
  local provider = (name and Providers[name])
    or state.provider_override
    or Providers.OpenCodeProvider

  local caps = provider._capabilities and provider:_capabilities()
    or { sessions = false }
  if not caps.sessions then
    vim.notify(
      "neovim-ai-agent: provider does not support sessions",
      vim.log.levels.WARN
    )
    return nil
  end
  if not request.session_id then
    vim.notify(
      "neovim-ai-agent: request has no provider session to continue",
      vim.log.levels.WARN
    )
    return nil
  end

  local context = operation == "search" and Prompt.search(state)
    or Prompt.vibe(state)
  context.session_id = request.session_id
  context.resume_session = true
  context.provider_override = provider

  if opts.additional_prompt then
    context.user_prompt = opts.additional_prompt
    if operation == "search" then
      ops.search(context, opts)
    else
      ops.vibe(context, opts)
    end
  else
    capture_prompt(
      operation == "search" and ops.search or ops.vibe,
      "Follow-up",
      context,
      opts
    )
  end
  return context.xid
end

--- Re-runs a completed request's operation with its stored prompt text.
--- Only the prompt text and current provider configuration are reused;
--- runtime state from the old request is never rehydrated.
--- @param request neovim_ai_agent.Prompt
function M.retry(request)
  local prompt = request.user_prompt ~= "" and request.user_prompt or nil
  if request.operation == "search" then
    M.search({ additional_prompt = prompt })
  elseif request.operation == "vibe" then
    M.vibe({ additional_prompt = prompt })
  elseif request.operation == "tutorial" then
    M.tutorial({ additional_prompt = prompt })
  else
    vim.notify(
      "neovim-ai-agent: cannot retry a " .. request.operation .. " request",
      vim.log.levels.WARN
    )
  end
end

return M
