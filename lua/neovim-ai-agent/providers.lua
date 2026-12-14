--- @class neovim_ai_agent.Providers.Observer
--- @field on_stdout fun(line: string): nil
--- @field on_stderr fun(line: string): nil
--- @field on_complete fun(status: neovim_ai_agent.Prompt.EndingState, res: string): nil
--- @field on_start fun(): nil

--- @param fn fun(...: any): nil
--- @return fun(...: any): nil
local function once(fn)
  local called = false
  return function(...)
    if called then
      return
    end
    called = true
    fn(...)
  end
end

--- @class neovim_ai_agent.Providers.Capabilities
--- @field default_model string | nil
--- @field model_listing "dynamic" | "static" | "none"
--- how models can be discovered: "dynamic" runs the provider CLI,
--- "static" returns a hardcoded list, "none" means unsupported
--- @field sessions boolean
--- whether the provider supports session/follow-up requests
--- @field trust_policy "none" | "opt_in_flags"
--- "opt_in_flags" means the provider has dangerous flags that bypass
--- permission prompts; they must be enabled explicitly through
--- provider_extra_args and never appear in the default command
--- @field dangerous_flags string[]
--- flags that bypass permission prompts, for documentation purposes

--- @class neovim_ai_agent.Providers.BaseProvider
--- @field _build_command fun(self, query: string, context: neovim_ai_agent.Prompt): string[]
--- @field _get_provider_name fun(self: neovim_ai_agent.Providers.BaseProvider): string
--- @field _get_default_model fun(): string
--- @field capabilities neovim_ai_agent.Providers.Capabilities?
local BaseProvider = {}

--- Default capabilities for providers that do not declare their own.
BaseProvider.capabilities = {
  model_listing = "none",
  sessions = false,
  trust_policy = "none",
  dangerous_flags = {},
}

--- @return neovim_ai_agent.Providers.Capabilities
function BaseProvider:_capabilities()
  local caps =
    vim.tbl_extend("force", BaseProvider.capabilities, self.capabilities or {})
  caps.default_model = self._get_default_model and self._get_default_model()
    or nil
  return caps
end

--- @param callback fun(models: string[]|nil, err: string|nil): nil
function BaseProvider.fetch_models(callback)
  callback(nil, "This provider does not support listing models")
end

--- @param context neovim_ai_agent.Prompt
function BaseProvider:_retrieve_response(context)
  local logger = context.logger:set_area(self:_get_provider_name())
  local tmp = context.tmp_file
  local success, result = pcall(function()
    return vim.fn.readfile(tmp)
  end)

  if not success then
    logger:error(
      "retrieve_results: failed to read file",
      "tmp_name",
      tmp,
      "error",
      result
    )
    return false, ""
  end

  local str = table.concat(result, "\n")
  logger:debug("retrieve_results", "results", str)

  return true, str
end

local STDERR_TAIL_LINES = 20

--- @param command any
--- @return boolean, string | nil
local function validate_command(command)
  if type(command) ~= "table" or #command == 0 then
    return false, "provider command must be a non-empty list of arguments"
  end
  for i, arg in ipairs(command) do
    if type(arg) ~= "string" or arg == "" then
      return false,
        string.format(
          "provider command argument %d must be a non-empty string",
          i
        )
    end
  end
  return true, nil
end

--- @param query string
--- @param context neovim_ai_agent.Prompt
--- @param observer neovim_ai_agent.Providers.Observer
function BaseProvider:make_request(query, context, observer)
  observer.on_start()

  local provider_name = self:_get_provider_name()
  local logger = context.logger:set_area(provider_name)
  logger:debug("make_request", "tmp_file", context.tmp_file)

  local once_complete = once(
    --- @param status "success" | "failed" | "cancelled"
    ---@param text string
    function(status, text)
      observer.on_complete(status, text)
    end
  )

  local command = self:_build_command(query, context)
  local extra_args = context.neovim_ai_agent
      and context.neovim_ai_agent.provider_extra_args
    or {}
  if #extra_args > 0 then
    vim.list_extend(command, extra_args)
  end

  local valid, cmd_err = validate_command(command)
  if not valid then
    once_complete("failed", string.format("%s: %s", provider_name, cmd_err))
    return
  end

  if vim.fn.executable(command[1]) ~= 1 then
    once_complete(
      "failed",
      string.format("%s: executable not found: %s", provider_name, command[1])
    )
    return
  end

  logger:debug("make_request", "command", command)

  --- @type string[]
  local stderr_tail = {}

  local proc = vim.system(
    command,
    {
      text = true,
      timeout = context.neovim_ai_agent
          and context.neovim_ai_agent.provider_timeout
        or nil,
      stdout = vim.schedule_wrap(function(err, data)
        logger:debug("stdout", "data", data)
        if context:is_cancelled() then
          once_complete("cancelled", "")
          return
        end
        if err and err ~= "" then
          logger:debug("stdout#error", "err", err)
        end
        if not err and data then
          observer.on_stdout(data)
        end
      end),
      stderr = vim.schedule_wrap(function(err, data)
        logger:debug("stderr", "data", data)
        if context:is_cancelled() then
          once_complete("cancelled", "")
          return
        end
        if err and err ~= "" then
          logger:debug("stderr#error", "err", err)
        end
        if not err and data then
          table.insert(stderr_tail, data)
          if #stderr_tail > STDERR_TAIL_LINES then
            table.remove(stderr_tail, 1)
          end
          observer.on_stderr(data)
        end
      end),
    },
    vim.schedule_wrap(function(obj)
      if context:is_cancelled() then
        once_complete("cancelled", "")
        logger:debug("on_complete: request has been cancelled")
        return
      end
      if obj.code ~= 0 then
        local str = string.format(
          "%s: process failed (code: %s, signal: %s)\n%s",
          provider_name,
          tostring(obj.code),
          tostring(obj.signal),
          table.concat(stderr_tail, "")
        )
        once_complete("failed", str)
        logger:fatal(
          provider_name .. " make_query failed: " .. str,
          "obj from results",
          obj
        )
      else
        vim.schedule(function()
          local ok, res = self:_retrieve_response(context)
          if ok then
            once_complete("success", res)
          else
            once_complete(
              "failed",
              provider_name .. ": unable to retrieve response from temp file"
            )
          end
        end)
      end
    end)
  )

  context:_set_process(proc)
end

--- @class OpenCodeProvider : neovim_ai_agent.Providers.BaseProvider
local OpenCodeProvider = setmetatable({}, { __index = BaseProvider })
OpenCodeProvider.capabilities = {
  model_listing = "dynamic",
}

--- @param query string
--- @param context neovim_ai_agent.Prompt
--- @return string[]
function OpenCodeProvider._build_command(_, query, context)
  return {
    "opencode",
    "run",
    "--agent",
    "build",
    "-m",
    context.model,
    query,
  }
end

--- @return string
function OpenCodeProvider._get_provider_name()
  return "OpenCodeProvider"
end

--- @return string
function OpenCodeProvider._get_default_model()
  return "opencode/claude-sonnet-4-5"
end

function OpenCodeProvider.fetch_models(callback)
  vim.system({ "opencode", "models" }, { text = true }, function(obj)
    vim.schedule(function()
      if obj.code ~= 0 then
        callback(nil, "Failed to fetch models from opencode")
        return
      end
      local models = vim.split(obj.stdout, "\n", { trimempty = true })
      callback(models, nil)
    end)
  end)
end

--- @class ClaudeCodeProvider : neovim_ai_agent.Providers.BaseProvider
local ClaudeCodeProvider = setmetatable({}, { __index = BaseProvider })
ClaudeCodeProvider.capabilities = {
  model_listing = "static",
  trust_policy = "opt_in_flags",
  dangerous_flags = { "--dangerously-skip-permissions" },
}

--- @param query string
--- @param context neovim_ai_agent.Prompt
--- @return string[]
function ClaudeCodeProvider._build_command(_, query, context)
  -- dangerous flags such as "--dangerously-skip-permissions" are opt-in:
  -- pass them through provider_extra_args
  return {
    "claude",
    "--model",
    context.model,
    "--print",
    query,
  }
end

--- @return string
function ClaudeCodeProvider._get_provider_name()
  return "ClaudeCodeProvider"
end

--- @return string
function ClaudeCodeProvider._get_default_model()
  return "claude-sonnet-4-5"
end

-- TODO: the claude CLI has no way to list available models.
-- We could use the Anthropic API (https://docs.anthropic.com/en/api/models)
-- but that requires the user to have an ANTHROPIC_API_KEY set which isn't ideal.
-- Until Anthropic adds a CLI command for this, we have to hardcode the list here.
-- See https://github.com/anthropics/claude-code/issues/12612
function ClaudeCodeProvider.fetch_models(callback)
  callback({
    "claude-opus-4-6",
    "claude-sonnet-4-5",
    "claude-haiku-4-5",
    "claude-opus-4-5",
    "claude-opus-4-1",
    "claude-sonnet-4-0",
    "claude-opus-4-0",
    "claude-3-7-sonnet-latest",
  }, nil)
end

--- @class CursorAgentProvider : neovim_ai_agent.Providers.BaseProvider
local CursorAgentProvider = setmetatable({}, { __index = BaseProvider })
CursorAgentProvider.capabilities = {
  model_listing = "dynamic",
  trust_policy = "opt_in_flags",
  dangerous_flags = { "--trust", "--force" },
}

--- @param query string
--- @param context neovim_ai_agent.Prompt
--- @return string[]
function CursorAgentProvider._build_command(_, query, context)
  -- "--trust" and "--force" bypass directory trust and command prompts;
  -- they are opt-in through provider_extra_args
  return {
    "cursor-agent",
    "--model",
    context.model,
    "--print",
    query,
  }
end

--- @return string
function CursorAgentProvider._get_provider_name()
  return "CursorAgentProvider"
end

--- @return string
function CursorAgentProvider._get_default_model()
  return "sonnet-4.5"
end

function CursorAgentProvider.fetch_models(callback)
  vim.system({ "cursor-agent", "models" }, { text = true }, function(obj)
    vim.schedule(function()
      if obj.code ~= 0 then
        callback(nil, "Failed to fetch models from cursor-agent")
        return
      end
      local models = {}
      for _, line in ipairs(vim.split(obj.stdout, "\n", { trimempty = true })) do
        -- `cursor-agent models` outputs lines like "model-id - description",
        -- so we grab everything before the first " - " separator
        local id = line:match("^(%S+)%s+%-")
        if id then
          table.insert(models, id)
        end
      end
      callback(models, nil)
    end)
  end)
end

--- @class KiroProvider : neovim_ai_agent.Providers.BaseProvider
local KiroProvider = setmetatable({}, { __index = BaseProvider })
KiroProvider.capabilities = {
  trust_policy = "opt_in_flags",
  dangerous_flags = { "--trust-all-tools" },
}

--- @param query string
--- @param context neovim_ai_agent.Prompt
--- @return string[]
function KiroProvider._build_command(_, query, context)
  -- "--trust-all-tools" bypasses tool permission prompts; it is opt-in
  -- through provider_extra_args
  return {
    "kiro-cli",
    "chat",
    "--no-interactive",
    "--model",
    context.model,
    query,
  }
end

--- @return string
function KiroProvider._get_provider_name()
  return "KiroProvider"
end

--- @return string
function KiroProvider._get_default_model()
  return "claude-sonnet-4.5"
end

--- @class GeminiCLIProvider : neovim_ai_agent.Providers.BaseProvider
local GeminiCLIProvider = setmetatable({}, { __index = BaseProvider })

--- @param query string
--- @param context neovim_ai_agent.Prompt
--- @return string[]
function GeminiCLIProvider._build_command(_, query, context)
  return {
    "gemini",
    "--approval-mode",
    -- Allow writing to temp files by default. See:
    -- https://geminicli.com/docs/core/policy-engine/#default-policies
    "auto_edit",
    "--model",
    context.model,
    "--prompt",
    query,
  }
end

--- @return string
function GeminiCLIProvider._get_provider_name()
  return "GeminiCLIProvider"
end

--- @return string
function GeminiCLIProvider._get_default_model()
  -- Default to auto-routing between pro and flash. See:
  -- https://geminicli.com/docs/cli/model/
  return "auto"
end

return {
  BaseProvider = BaseProvider,
  OpenCodeProvider = OpenCodeProvider,
  ClaudeCodeProvider = ClaudeCodeProvider,
  CursorAgentProvider = CursorAgentProvider,
  KiroProvider = KiroProvider,
  GeminiCLIProvider = GeminiCLIProvider,
}
