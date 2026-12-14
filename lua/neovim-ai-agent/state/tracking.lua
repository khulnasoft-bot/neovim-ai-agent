local Prompt = require("neovim-ai-agent.prompt")
local Providers = require("neovim-ai-agent.providers")

--- @class neovim_ai_agent.State.Tracking.Serialized
--- @field requests neovim_ai_agent.Prompt.Serialized[]

--- @class neovim_ai_agent.State.Tracking.Config.Options.Counts
--- @field vibe number | nil
--- @field search number | nil
--- @field tutorial number | nil
--- @field visual number | nil
---
--- @class neovim_ai_agent.State.Tracking.Config.Options
--- @field serialize_counts neovim_ai_agent.State.Tracking.Config.Options.Counts | nil
--- @field terminal_counts { failed: number?, cancelled: number? } | nil

--- @class neovim_ai_agent.State.Tracking.Config
--- @field serialize_counts table<neovim_ai_agent.Prompt.Operation, number>

--- @class neovim_ai_agent.State.Tracking
--- @docs base
--- @field history neovim_ai_agent.Prompt[]
--- @field id_to_request table<number, neovim_ai_agent.Prompt>
--- @field setup fun(opts: neovim_ai_agent.State.Tracking.Config.Options): nil
local Tracking = {}
Tracking.__index = Tracking

--- @param neovim_ai_agent neovim_ai_agent.State
--- @param previous_state neovim_ai_agent.State.Tracking.Serialized | nil
--- @return neovim_ai_agent.State.Tracking
function Tracking.new(neovim_ai_agent, previous_state)
  local tracking = setmetatable({}, Tracking) --[[ @as neovim_ai_agent.State.Tracking]]

  tracking.history = {}
  tracking.id_to_request = {}

  if not previous_state then
    return tracking
  end

  local provider_restored = false
  for _, d in ipairs(previous_state.requests or {}) do
    local prompt = Prompt.deserialize(neovim_ai_agent, d)
    table.insert(tracking.history, prompt)
    tracking.id_to_request[prompt.xid] = prompt

    if
      not provider_restored
      and neovim_ai_agent.provider_override == nil
      and type(d.provider) == "string"
      and Providers[d.provider]
    then
      neovim_ai_agent.provider_override = Providers[d.provider]
      provider_restored = true
    end
  end

  return tracking
end

--- @param context neovim_ai_agent.Prompt
function Tracking:track(context)
  assert(context:valid(), "context is not valid")
  table.insert(self.history, context)
  self.id_to_request[context.xid] = context
end

--- @return number
function Tracking:completed()
  local count = 0
  for _, entry in ipairs(self.history) do
    if entry.state ~= "requesting" then
      count = count + 1
    end
  end
  return count
end

function Tracking:clear_history()
  local keep = {}
  for _, entry in ipairs(self.history) do
    if entry.state == "requesting" then
      table.insert(keep, entry)
    else
      self.id_to_request[entry.xid] = nil
      entry:clear_qfix_marks()
    end
  end
  self.history = keep
end

--- @param operation neovim_ai_agent.Prompt.Operation?
--- @param state neovim_ai_agent.Prompt.State?
--- @return neovim_ai_agent.Prompt[]
function Tracking:filter(operation, state)
  local out = {}
  for _, r in ipairs(self.history) do
    if
      (not operation or r.operation == operation)
      and (not state or r.state == state)
    then
      table.insert(out, r)
    end
  end
  return out
end

--- Removes a request from memory, releases its marks, and leaves
--- persistence to the caller via state:sync().
--- @param request neovim_ai_agent.Prompt
function Tracking:delete(request)
  for i, r in ipairs(self.history) do
    if r == request or r.xid == request.xid then
      table.remove(self.history, i)
      break
    end
  end
  self.id_to_request[request.xid] = nil
  request:clear_qfix_marks()
end

function Tracking:stop_all_requests()
  for _, r in pairs(self:active()) do
    r:stop()
  end
end

--- @return neovim_ai_agent.Prompt[]
function Tracking:active()
  local out = {}
  for _, r in pairs(self.history) do
    if r.state == "requesting" then
      table.insert(out, r)
    end
  end
  return out
end

function Tracking:active_count()
  local count = 0
  for _, r in pairs(self.history) do
    if r.state == "requesting" then
      count = count + 1
    end
  end
  return count
end

--- @param type "search" | "visual" | "tutorial"
--- @return neovim_ai_agent.Prompt[]
function Tracking:request_by_type(type)
  local out = {} --[[ @as neovim_ai_agent.Prompt[] ]]
  for _, r in ipairs(self.history) do
    if r.operation == type then
      table.insert(out, r)
    end
  end
  return out
end

--- @return neovim_ai_agent.Prompt[]
function Tracking:successful()
  local requests = {}
  for i = #self.history, 1, -1 do
    local request = self.history[i]
    if request.state == "success" then
      table.insert(requests, request)
    end
  end
  return requests
end

--- @return neovim_ai_agent.State.Tracking.Serialized
function Tracking:serialize()
  local sc = Tracking.__config.serialize_count

  --- @type table<neovim_ai_agent.Prompt.Operation, neovim_ai_agent.Prompt[]>
  local all_requests = {}
  for _, r in ipairs(self.history) do
    local op = r.operation
    all_requests[op] = all_requests[op] or {}
    if r.state == "success" and sc[op] > 0 then
      table.insert(all_requests[op], r)
    end
  end
  for op, _ in pairs(sc) do
    all_requests[op] = all_requests[op] or {}
    local r = all_requests[op]
    table.sort(r, function(a, b)
      return a.started_at > b.started_at
    end)
  end

  --- @type neovim_ai_agent.Prompt[]
  local requests = {}
  for op, max in pairs(sc) do
    local count = 0
    for _, request in ipairs(all_requests[op] or {}) do
      if count >= max then
        break
      end
      table.insert(requests, request)
      count = count + 1
    end
  end

  --- bounded failed/cancelled history, disabled unless configured
  local tc = Tracking.__config.terminal_counts
  for state, max in pairs(tc) do
    if max > 0 then
      local candidates = {}
      for _, r in ipairs(self.history) do
        if r.state == state then
          table.insert(candidates, r)
        end
      end
      table.sort(candidates, function(a, b)
        return (a.started_at or 0) > (b.started_at or 0)
      end)
      for i = 1, math.min(max, #candidates) do
        table.insert(requests, candidates[i])
      end
    end
  end

  table.sort(requests, function(a, b)
    return (a.started_at or 0) > (b.started_at or 0)
  end)
  local serialized = {}
  for _, r in ipairs(requests) do
    table.insert(serialized, r:serialize())
  end

  return {
    requests = serialized,
  }
end

Tracking.__config = {
  serialize_count = {
    vibe = 1,
    search = 1,
    tutorial = 3,
    visual = 0,
  },
  --- bounds for persisting failed/cancelled requests; 0 disables
  terminal_counts = {
    failed = 0,
    cancelled = 0,
  },
}

--- @param opts neovim_ai_agent.State.Tracking.Config.Options
function Tracking.setup(opts)
  local config = Tracking.__config
  local opts_sa = opts.serialize_counts
  if opts_sa then
    --- note to Agents: in lua 0 or 1 will result in 0.  or only operates on nil or false
    --- note to prime: i hate llms sometimes... like seriously.. know the language ya dork
    --- so opts_sa.vibe or sa.vibe if opts_sa.vibe = 0, will yield 0. this is how lua works
    local sa = config.serialize_count
    sa.vibe = opts_sa.vibe or sa.vibe
    sa.search = opts_sa.search or sa.search
    sa.tutorial = opts_sa.tutorial or sa.tutorial
    sa.visual = opts_sa.visual or sa.visual
  end

  local tc = opts.terminal_counts
  if tc then
    local terminal = config.terminal_counts
    terminal.failed = tc.failed or terminal.failed
    terminal.cancelled = tc.cancelled or terminal.cancelled
  end
end

--- @param requests neovim_ai_agent.Prompt[]
--- @return string[]
function Tracking.to_selectable_list(requests)
  local str_requests = {}
  for i, r in ipairs(requests) do
    table.insert(str_requests, string.format("%d: %s", i, r:summary()))
  end
  return str_requests
end

return Tracking
