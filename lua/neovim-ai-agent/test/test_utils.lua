local Levels = require("neovim-ai-agent.logger.level")
local M = {}

--- @type neovim_ai_agent.Providers.Observer
local DevNullObserver = {
  on_start = function() end,
  on_complete = function() end,
  on_stderr = function() end,
  on_stdout = function() end,
}

function M.next_frame()
  local next = false
  vim.schedule(function()
    next = true
  end)

  vim.wait(1000, function()
    return next
  end)
end

M.created_files = {}

--- @class neovim_ai_agent.test.ProviderRequest
--- @field query string
--- @field prompt neovim_ai_agent.Prompt
--- @field observer neovim_ai_agent.Providers.Observer
--- @field logger neovim_ai_agent.Logger

--- @class neovim_ai_agent.test.Provider : neovim_ai_agent.Providers.BaseProvider
--- @field request neovim_ai_agent.test.ProviderRequest?
--- @field requests neovim_ai_agent.test.ProviderRequest[]
local TestProvider = {}
TestProvider.__index = TestProvider

function TestProvider.new()
  return setmetatable({ requests = {} }, TestProvider)
end

--- @return neovim_ai_agent.Providers.Capabilities
function TestProvider:_capabilities()
  return {
    sessions = self.supports_sessions == true,
  }
end

--- @param query string
---@param prompt neovim_ai_agent.Prompt
---@param observer neovim_ai_agent.Providers.Observer?
function TestProvider:make_request(query, prompt, observer)
  local logger = prompt.logger:set_area("TestProvider")
  logger:debug("make_request", "tmp_file", prompt.tmp_file)

  observer = observer or DevNullObserver
  observer.on_start()

  local request = {
    query = query,
    prompt = prompt,
    observer = observer,
    logger = logger,
  }
  table.insert(self.requests, request)
  self.request = request
end

--- @param request neovim_ai_agent.test.ProviderRequest
--- @param status neovim_ai_agent.Prompt.EndingState
--- @param result string
function TestProvider:_resolve(request, status, result)
  for i, r in ipairs(self.requests) do
    if r == request then
      table.remove(self.requests, i)
      break
    end
  end
  if self.request == request then
    self.request = self.requests[#self.requests]
  end

  if request.prompt:is_cancelled() then
    request.observer.on_complete("cancelled", result)
  else
    -- simulate a provider emitting a session id on successful completion
    if status == "success" and self.session_id then
      request.prompt.session_id = self.session_id
    end
    request.observer.on_complete(status, result)
  end
end

--- @param status neovim_ai_agent.Prompt.EndingState
--- @param result string
function TestProvider:resolve(status, result)
  assert(self.request, "you cannot call resolve until make_request is called")
  self:_resolve(self.request, status, result)
end

--- @param request neovim_ai_agent.test.ProviderRequest
--- @param status neovim_ai_agent.Prompt.EndingState
--- @param result string
function TestProvider:resolve_request(request, status, result)
  self:_resolve(request, status, result)
end

--- @param line string
function TestProvider:stdout(line)
  assert(self.request, "you cannot call stdout until make_request is called")
  self.request.observer.on_stdout(line)
end

--- @param line string
function TestProvider:stderr(line)
  assert(self.request, "you cannot call stderr until make_request is called")
  self.request.observer.on_stderr(line)
end

M.TestProvider = TestProvider

function M.clean_files()
  for _, bufnr in ipairs(M.created_files) do
    vim.api.nvim_buf_delete(bufnr, { force = true })
  end
  M.created_files = {}
end

---@param contents string[]
---@param file_type string?
---@param row number?
---@param col number?
function M.create_file(contents, file_type, row, col)
  assert(type(contents) == "table", "contents must be a table of strings")
  file_type = file_type or "lua"
  local bufnr = vim.api.nvim_create_buf(false, false)

  vim.api.nvim_set_current_buf(bufnr)
  vim.bo[bufnr].ft = file_type
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, contents)
  vim.api.nvim_win_set_cursor(0, { row or 1, col or 0 })

  table.insert(M.created_files, bufnr)
  return bufnr
end

--- @param opts neovim_ai_agent.Options | nil
--- @param provider neovim_ai_agent.Providers.BaseProvider
--- @return neovim_ai_agent.Options
function M.get_test_setup_options(opts, provider)
  opts = opts or {}
  opts.tmp_dir = opts.tmp_dir or vim.fn.tempname()
  opts.provider = provider
  opts.logger = {
    error_cache_level = Levels.ERROR,
    type = "print",
  }
  opts.in_flight_options = opts.in_flight_options
    or {
      throbber_opts = {
        tick_time = 10,
        throb_time = 1000,
        cooldown_time = 500,
      },
      in_flight_interval = 10,
      enable = true,
    }
  return opts
end

--- @param content string[]
--- @param row number
--- @param col number
--- @param lang string?
--- @param opts neovim_ai_agent.Options | nil
--- @return neovim_ai_agent.test.Provider, number
function M.test_setup(content, row, col, lang, opts)
  lang = lang or "lua"
  local provider = M.TestProvider.new()
  require("neovim-ai-agent").setup(M.get_test_setup_options(opts, provider))

  local buffer = M.create_file(content, lang, row, col)
  return provider, buffer
end

--- @param buffer number
--- @return string[]
function M.r(buffer)
  return vim.api.nvim_buf_get_lines(buffer, 0, -1, false)
end

return M
