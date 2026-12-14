local utils = require("neovim-ai-agent.utils")

--- Versioned schema for the persisted request history.
local M = {}

M.CURRENT_VERSION = 1

local VALID_OPERATIONS = {
  visual = true,
  tutorial = true,
  search = true,
  vibe = true,
}

local TERMINAL_STATES = {
  success = true,
  failed = true,
  cancelled = true,
}

local function warn(msg)
  vim.notify("neovim-ai-agent: " .. msg, vim.log.levels.WARN)
end

--- Normalizes one persisted request entry to the current schema.
--- Returns nil when the entry cannot be safely rehydrated.
--- @param entry any
--- @return table | nil
local function normalize_request(entry)
  if type(entry) ~= "table" or type(entry.data) ~= "table" then
    return nil
  end
  if not VALID_OPERATIONS[entry.data.type] then
    return nil
  end
  return {
    data = entry.data,
    user_prompt = type(entry.user_prompt) == "string" and entry.user_prompt
      or "",
    state = TERMINAL_STATES[entry.state] and entry.state or "success",
    started_at = type(entry.started_at) == "number" and entry.started_at or nil,
    provider = type(entry.provider) == "string" and entry.provider or nil,
  }
end

--- Reads, migrates, and validates the persisted state file.
--- Returns nil when the file is absent, unreadable, or unusable.
--- @param path string
--- @return { requests: table[] } | nil
function M.read(path)
  local raw = utils.read_file_json_safe(path)
  if raw == nil then
    return nil
  end
  if type(raw) ~= "table" or type(raw.requests) ~= "table" then
    warn("persisted state is malformed; ignoring")
    return nil
  end

  local version = tonumber(raw.version)
  if version == nil then
    warn("persisted state has no schema version; attempting migration")
  elseif version > M.CURRENT_VERSION then
    warn(
      string.format(
        "persisted state version %s is newer than supported version %s; ignoring",
        tostring(raw.version),
        M.CURRENT_VERSION
      )
    )
    return nil
  elseif version < M.CURRENT_VERSION then
    warn(
      string.format(
        "migrating persisted state from version %s to %s",
        tostring(version),
        M.CURRENT_VERSION
      )
    )
  end

  local requests = {}
  for _, entry in ipairs(raw.requests) do
    local normalized = normalize_request(entry)
    if normalized then
      table.insert(requests, normalized)
    else
      warn("dropping malformed persisted request")
    end
  end
  return { requests = requests }
end

--- Writes the serialized tracking payload with the current schema version.
--- Write failures are swallowed by utils.write_file_json_safe so a bad
--- persist never crashes Neovim or affects in-memory state.
--- @param serialized { requests: table[] }
--- @param path string
function M.write(serialized, path)
  utils.write_file_json_safe({
    version = M.CURRENT_VERSION,
    requests = serialized.requests or {},
  }, path)
end

return M
