-- luacheck: globals describe it assert before_each after_each
local neovim_ai_agent = require("neovim-ai-agent")
local Tracking = require("neovim-ai-agent.state.tracking")
local Schema = require("neovim-ai-agent.state.schema")
local Providers = require("neovim-ai-agent.providers")
local utils = require("neovim-ai-agent.utils")
local test_utils = require("neovim-ai-agent.test.test_utils")
local eq = assert.are.same

local function state_file(tmp_dir)
  return utils.named_tmp_file(tmp_dir, "state")
end

local function write_raw(tmp_dir, obj)
  vim.fn.mkdir(tmp_dir, "p")
  local fh = assert(io.open(state_file(tmp_dir), "w"))
  fh:write(vim.json.encode(obj))
  fh:close()
end

describe("state schema", function()
  local tmp_dir
  local previous_terminal

  before_each(function()
    tmp_dir = vim.fn.tempname()
    vim.fn.mkdir(tmp_dir, "p")
    previous_terminal = vim.deepcopy(Tracking.__config.terminal_counts)
  end)

  after_each(function()
    Tracking.__config.terminal_counts = previous_terminal
    test_utils.clean_files()
  end)

  it("writes a versioned state file and restores history", function()
    local provider = test_utils.TestProvider.new()
    provider._get_provider_name = function()
      return "TestProvider"
    end
    neovim_ai_agent.setup(test_utils.get_test_setup_options({
      tmp_dir = tmp_dir,
      in_flight_options = { enable = false },
    }, provider))

    neovim_ai_agent.search({ additional_prompt = "find bugs" })
    provider:resolve("success", "no results")
    test_utils.next_frame()

    local raw = utils.read_file_json_safe(state_file(tmp_dir))
    eq(Schema.CURRENT_VERSION, raw.version)
    eq(1, #raw.requests)
    eq("success", raw.requests[1].state)
    eq("search", raw.requests[1].operation)
    eq("TestProvider", raw.requests[1].provider)
    assert(type(raw.requests[1].started_at) == "number")

    -- a fresh setup against the same tmp_dir restores the request
    local provider2 = test_utils.TestProvider.new()
    neovim_ai_agent.setup(test_utils.get_test_setup_options({
      tmp_dir = tmp_dir,
      in_flight_options = { enable = false },
    }, provider2))

    local history = neovim_ai_agent.__get_state().tracking.history
    eq(1, #history)
    eq("find bugs", history[1].user_prompt)
    eq("success", history[1].state)
  end)

  it("restores provider_override from persisted provider name", function()
    write_raw(tmp_dir, {
      version = Schema.CURRENT_VERSION,
      requests = {
        {
          data = { type = "search", qfix_items = {}, response = "" },
          user_prompt = "old search",
          state = "success",
          provider = "ClaudeCodeProvider",
        },
      },
    })

    local opts = test_utils.get_test_setup_options({
      tmp_dir = tmp_dir,
      in_flight_options = { enable = false },
    }, test_utils.TestProvider.new())
    opts.provider = nil
    neovim_ai_agent.setup(opts)

    eq(
      Providers.ClaudeCodeProvider,
      neovim_ai_agent.__get_state().provider_override
    )
  end)

  it("migrates legacy unversioned state", function()
    write_raw(tmp_dir, {
      requests = {
        {
          data = { type = "vibe", qfix_items = {}, response = "" },
          user_prompt = "legacy vibe",
        },
      },
    })

    neovim_ai_agent.setup(test_utils.get_test_setup_options({
      tmp_dir = tmp_dir,
      in_flight_options = { enable = false },
    }, test_utils.TestProvider.new()))

    local history = neovim_ai_agent.__get_state().tracking.history
    eq(1, #history)
    eq("legacy vibe", history[1].user_prompt)
    eq("success", history[1].state)
  end)

  it("ignores state from a newer schema version", function()
    write_raw(tmp_dir, {
      version = Schema.CURRENT_VERSION + 1,
      requests = {
        {
          data = { type = "search", qfix_items = {}, response = "" },
          user_prompt = "from the future",
        },
      },
    })

    neovim_ai_agent.setup(test_utils.get_test_setup_options({
      tmp_dir = tmp_dir,
      in_flight_options = { enable = false },
    }, test_utils.TestProvider.new()))

    eq(0, #neovim_ai_agent.__get_state().tracking.history)
  end)

  it("degrades safely on malformed state", function()
    write_raw(tmp_dir, { nonsense = true })

    neovim_ai_agent.setup(test_utils.get_test_setup_options({
      tmp_dir = tmp_dir,
      in_flight_options = { enable = false },
    }, test_utils.TestProvider.new()))

    eq(0, #neovim_ai_agent.__get_state().tracking.history)
  end)

  it("drops malformed request entries but keeps valid ones", function()
    write_raw(tmp_dir, {
      version = Schema.CURRENT_VERSION,
      requests = {
        { data = { type = "not-an-op" }, user_prompt = "bad" },
        "garbage",
        {
          data = { type = "tutorial", tutorial = {}, buffer = 0, window = 0 },
          user_prompt = "good tutorial",
          state = "failed",
        },
      },
    })

    neovim_ai_agent.setup(test_utils.get_test_setup_options({
      tmp_dir = tmp_dir,
      in_flight_options = { enable = false },
    }, test_utils.TestProvider.new()))

    local history = neovim_ai_agent.__get_state().tracking.history
    eq(1, #history)
    eq("good tutorial", history[1].user_prompt)
    eq("failed", history[1].state)
  end)

  it("bounds persisted failed and cancelled requests when enabled", function()
    Tracking.setup({
      terminal_counts = { failed = 1, cancelled = 1 },
    })

    local provider = test_utils.TestProvider.new()
    neovim_ai_agent.setup(test_utils.get_test_setup_options({
      tmp_dir = tmp_dir,
      in_flight_options = { enable = false },
    }, provider))

    neovim_ai_agent.search({ additional_prompt = "fail one" })
    provider:resolve("failed", "boom")
    neovim_ai_agent.search({ additional_prompt = "fail two" })
    provider:resolve("failed", "boom")
    test_utils.next_frame()

    local serialized = neovim_ai_agent.__get_state().tracking:serialize()
    local failed = 0
    for _, r in ipairs(serialized.requests) do
      if r.state == "failed" then
        failed = failed + 1
      end
    end
    eq(1, failed)
  end)
end)
