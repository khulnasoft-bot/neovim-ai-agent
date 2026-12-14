-- luacheck: globals describe it assert before_each after_each
local neovim_ai_agent = require("neovim-ai-agent")
local Providers = require("neovim-ai-agent.providers")
local test_utils = require("neovim-ai-agent.test.test_utils")
local eq = assert.are.same

describe("provider sessions", function()
  local provider

  before_each(function()
    provider = test_utils.TestProvider.new()
    provider.supports_sessions = true
    provider.session_id = "ses_test123"
    neovim_ai_agent.setup(test_utils.get_test_setup_options({
      in_flight_options = { enable = false },
    }, provider))
    test_utils.create_file({ "local value = 1" }, "lua", 1, 0)
  end)

  after_each(function()
    test_utils.clean_files()
  end)

  local function last_request()
    local history = neovim_ai_agent.__get_state().tracking.history
    return history[#history]
  end

  it("captures the provider session id as request metadata", function()
    neovim_ai_agent.search({ additional_prompt = "find it" })
    provider:resolve("success", "/tmp/x.lua:1:1,note")
    test_utils.next_frame()

    local request = last_request()
    eq("ses_test123", request.session_id)
    eq("success", request.state)

    local serialized = request:serialize()
    eq("ses_test123", serialized.session_id)
  end)

  it("follow-up continues the same provider session", function()
    neovim_ai_agent.search({ additional_prompt = "find it" })
    provider:resolve("success", "/tmp/x.lua:1:1,note")
    test_utils.next_frame()
    local original = last_request()

    local xid = neovim_ai_agent.followup(original, {
      additional_prompt = "now dig deeper",
    })
    assert.is_number(xid)

    local followup_request = provider.request
    assert.is_not_nil(followup_request)
    eq("now dig deeper", followup_request.prompt.user_prompt)
    eq("ses_test123", followup_request.prompt.session_id)
    eq(true, followup_request.prompt.resume_session)
    eq(provider, followup_request.prompt.provider_override)

    provider:resolve("success", "/tmp/y.lua:2:2,note")
    test_utils.next_frame()
    eq("success", last_request().state)
  end)

  it("follow-up works for vibe requests", function()
    neovim_ai_agent.vibe({ additional_prompt = "vibe it" })
    provider:resolve("success", "done")
    test_utils.next_frame()
    local original = last_request()

    neovim_ai_agent.followup(original, { additional_prompt = "more vibe" })
    assert.is_not_nil(provider.request)
    eq("vibe", provider.request.prompt.operation)
    eq("ses_test123", provider.request.prompt.session_id)
  end)

  it("rejects follow-up when the provider has no session support", function()
    provider.supports_sessions = false
    neovim_ai_agent.search({ additional_prompt = "find it" })
    provider:resolve("success", "/tmp/x.lua:1:1,note")
    test_utils.next_frame()
    local original = last_request()

    local xid = neovim_ai_agent.followup(original, {
      additional_prompt = "again",
    })
    eq(nil, xid)
    eq(0, #provider.requests)
  end)

  it("rejects follow-up when the request has no session id", function()
    provider.session_id = nil
    neovim_ai_agent.search({ additional_prompt = "find it" })
    provider:resolve("success", "/tmp/x.lua:1:1,note")
    test_utils.next_frame()
    local original = last_request()
    eq(nil, original.session_id)

    local xid = neovim_ai_agent.followup(original, {
      additional_prompt = "again",
    })
    eq(nil, xid)
    eq(0, #provider.requests)
  end)

  it("rejects follow-up for non search/vibe operations", function()
    neovim_ai_agent.tutorial({ additional_prompt = "teach me" })
    provider:resolve("success", "tutorial text")
    test_utils.next_frame()
    local original = last_request()

    local ok = pcall(neovim_ai_agent.followup, original, {
      additional_prompt = "again",
    })
    eq(false, ok)
  end)

  it("session id survives serialize/deserialize round-trip", function()
    neovim_ai_agent.search({ additional_prompt = "find it" })
    provider:resolve("success", "/tmp/x.lua:1:1,note")
    test_utils.next_frame()
    local original = last_request()

    local Prompt = require("neovim-ai-agent.prompt")
    local restored =
      Prompt.deserialize(neovim_ai_agent.__get_state(), original:serialize())
    eq("ses_test123", restored.session_id)

    local xid = neovim_ai_agent.followup(restored, {
      additional_prompt = "continue after restart",
    })
    assert.is_number(xid)
    eq("ses_test123", provider.request.prompt.session_id)
    eq(true, provider.request.prompt.resume_session)
  end)
end)

describe("provider session args", function()
  it("opencode adds --session when resuming", function()
    local context = {
      model = "m",
      session_id = "ses_abc",
      resume_session = true,
    }
    local cmd = Providers.OpenCodeProvider._build_command(
      Providers.OpenCodeProvider,
      "query",
      context
    )
    eq({
      "opencode",
      "run",
      "--agent",
      "build",
      "-m",
      "m",
      "--format",
      "json",
      "--session",
      "ses_abc",
      "query",
    }, cmd)
  end)

  it("claude adds --resume when resuming", function()
    local context = {
      model = "m",
      session_id = "uuid-1",
      resume_session = true,
    }
    local cmd = Providers.ClaudeCodeProvider._build_command(
      Providers.ClaudeCodeProvider,
      "query",
      context
    )
    eq({
      "claude",
      "--model",
      "m",
      "--print",
      "--output-format",
      "json",
      "--resume",
      "uuid-1",
      "query",
    }, cmd)
  end)

  it("providers without sessions return no session args", function()
    local context = { model = "m", session_id = "x", resume_session = true }
    eq(
      nil,
      Providers.BaseProvider._session_args(Providers.BaseProvider, context)
    )
    eq(
      nil,
      Providers.GeminiCLIProvider._session_args(
        Providers.GeminiCLIProvider,
        context
      )
    )
  end)

  it("extracts session ids from machine-readable output", function()
    eq(
      "ses_494719016ffe85dkDMj0FPRbHK",
      Providers.OpenCodeProvider:_extract_session_id(
        '{"type":"step_start","sessionID":"ses_494719016ffe85dkDMj0FPRbHK"}'
      )
    )
    eq(
      "550e8400-e29b-41d4-a716-446655440000",
      Providers.ClaudeCodeProvider:_extract_session_id(
        '{"session_id":"550e8400-e29b-41d4-a716-446655440000","result":"ok"}'
      )
    )
    eq(nil, Providers.OpenCodeProvider:_extract_session_id("plain text"))
  end)
end)
