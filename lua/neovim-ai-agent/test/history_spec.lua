-- luacheck: globals describe it assert before_each after_each
local neovim_ai_agent = require("neovim-ai-agent")
local Tracking = require("neovim-ai-agent.state.tracking")
local Window = require("neovim-ai-agent.window")
local utils = require("neovim-ai-agent.utils")
local test_utils = require("neovim-ai-agent.test.test_utils")
local eq = assert.are.same

describe("history", function()
  local provider
  local tmp_dir
  local previous_terminal
  local previous_capture_select_input

  before_each(function()
    provider = test_utils.TestProvider.new()
    tmp_dir = vim.fn.tempname()
    vim.fn.mkdir(tmp_dir, "p")
    previous_terminal = vim.deepcopy(Tracking.__config.terminal_counts)
    previous_capture_select_input = Window.capture_select_input

    neovim_ai_agent.setup(test_utils.get_test_setup_options({
      tmp_dir = tmp_dir,
      in_flight_options = { enable = false },
    }, provider))
    test_utils.create_file({ "local value = 1" }, "lua", 1, 0)
  end)

  after_each(function()
    Tracking.__config.terminal_counts = previous_terminal
    Window.capture_select_input = previous_capture_select_input
    Window.clear_active_popups()
    test_utils.clean_files()
  end)

  local function run(operation, status, prompt)
    neovim_ai_agent[operation]({ additional_prompt = prompt })
    provider:resolve(status, "result")
    test_utils.next_frame()
    return neovim_ai_agent.__get_state().tracking.history[#neovim_ai_agent.__get_state().tracking.history]
  end

  it("filters history by operation and state", function()
    run("search", "success", "a search")
    run("search", "failed", "a failed search")
    run("vibe", "success", "a vibe")

    local tracking = neovim_ai_agent.__get_state().tracking
    eq(2, #tracking:filter("search"))
    eq(1, #tracking:filter("vibe"))
    eq(1, #tracking:filter("search", "failed"))
    eq(2, #tracking:filter(nil, "success"))
    eq(3, #tracking:filter())
  end)

  it("prefixes non-success states in the canonical summary", function()
    local failed = run("search", "failed", "broken search")
    eq("failed search: broken search", failed:summary())

    local ok = run("search", "success", "good search")
    eq("search: good search", ok:summary())
  end)

  it("delete removes the request and updates persisted state", function()
    local req = run("search", "success", "delete me")
    local tracking = neovim_ai_agent.__get_state().tracking

    tracking:delete(req)
    eq(0, #tracking.history)
    eq(nil, tracking.id_to_request[req.xid])

    neovim_ai_agent.__get_state():sync()
    local raw =
      utils.read_file_json_safe(utils.named_tmp_file(tmp_dir, "state"))
    eq(0, #raw.requests)
  end)

  it("retry reuses the stored prompt with a fresh request", function()
    local req = run("search", "failed", "retry this search")

    neovim_ai_agent.retry(req)

    assert(provider.request, "expected a new in-flight request")
    eq("retry this search", provider.request.prompt.user_prompt)
    provider.request.prompt:stop()
  end)

  it("open lists terminal requests including failures", function()
    run("search", "success", "good one")
    run("vibe", "failed", "bad vibe")

    local captured
    Window.capture_select_input = function(_, opts)
      captured = opts.content
      return nil
    end

    neovim_ai_agent.open()
    assert(captured, "expected select window content")
    eq(2, #captured)
    assert(captured[1]:find("failed vibe"), "newest request first")
    assert(captured[2]:find("search: good one"))
  end)
end)
