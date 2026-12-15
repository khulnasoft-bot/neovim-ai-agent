-- luacheck: globals describe it assert before_each after_each
local eq = assert.are.same
local Providers = require("neovim-ai-agent.providers")
local BaseProvider = Providers.BaseProvider

describe("providers", function()
  describe("OpenCodeProvider", function()
    it("builds correct command with model", function()
      local request = { model = "anthropic/claude-sonnet-4-5" }
      local cmd = Providers.OpenCodeProvider._build_command(
        Providers.OpenCodeProvider,
        "test query",
        request
      )
      eq({
        "opencode",
        "run",
        "--agent",
        "build",
        "-m",
        "anthropic/claude-sonnet-4-5",
        "--format",
        "json",
        "test query",
      }, cmd)
    end)

    it("has correct default model", function()
      eq(
        "opencode/claude-sonnet-4-5",
        Providers.OpenCodeProvider._get_default_model()
      )
    end)
  end)

  describe("ClaudeCodeProvider", function()
    it("builds correct command with model", function()
      local request = { model = "anthropic/claude-sonnet-4-5" }
      local cmd = Providers.ClaudeCodeProvider._build_command(
        Providers.ClaudeCodeProvider,
        "test query",
        request
      )
      eq({
        "claude",
        "--model",
        "anthropic/claude-sonnet-4-5",
        "--print",
        "--output-format",
        "json",
        "test query",
      }, cmd)
    end)

    it("has correct default model", function()
      eq("claude-sonnet-4-5", Providers.ClaudeCodeProvider._get_default_model())
    end)
  end)

  describe("CursorAgentProvider", function()
    it("builds correct command with model", function()
      local request = { model = "anthropic/claude-sonnet-4-5" }
      local cmd =
        Providers.CursorAgentProvider._build_command(nil, "test query", request)
      eq({
        "cursor-agent",
        "--model",
        "anthropic/claude-sonnet-4-5",
        "--print",
        "test query",
      }, cmd)
    end)

    it("has correct default model", function()
      eq("sonnet-4.5", Providers.CursorAgentProvider._get_default_model())
    end)
  end)

  describe("GeminiCLIProvider", function()
    it("builds correct command with model", function()
      local request = { model = "gemini-2.5-pro" }
      local cmd =
        Providers.GeminiCLIProvider._build_command(nil, "test query", request)
      eq({
        "gemini",
        "--approval-mode",
        "auto_edit",
        "--model",
        "gemini-2.5-pro",
        "--prompt",
        "test query",
      }, cmd)
    end)

    it("has correct default model", function()
      eq("auto", Providers.GeminiCLIProvider._get_default_model())
    end)
  end)

  describe("provider integration", function()
    it("can be set as provider override", function()
      local neovim_ai_agent = require("neovim-ai-agent")

      neovim_ai_agent.setup({ provider = Providers.ClaudeCodeProvider })
      local state = neovim_ai_agent.__get_state()
      eq(Providers.ClaudeCodeProvider, state.provider_override)
    end)

    it(
      "uses OpenCodeProvider default model when no provider or model specified",
      function()
        local neovim_ai_agent = require("neovim-ai-agent")

        neovim_ai_agent.setup({})
        local state = neovim_ai_agent.__get_state()
        eq("opencode/claude-sonnet-4-5", state.model)
      end
    )

    it(
      "uses ClaudeCodeProvider default model when provider specified but no model",
      function()
        local neovim_ai_agent = require("neovim-ai-agent")

        neovim_ai_agent.setup({ provider = Providers.ClaudeCodeProvider })
        local state = neovim_ai_agent.__get_state()
        eq("claude-sonnet-4-5", state.model)
      end
    )

    it(
      "uses CursorAgentProvider default model when provider specified but no model",
      function()
        local neovim_ai_agent = require("neovim-ai-agent")

        neovim_ai_agent.setup({ provider = Providers.CursorAgentProvider })
        local state = neovim_ai_agent.__get_state()
        eq("sonnet-4.5", state.model)
      end
    )

    it(
      "uses GeminiCLIProvider default model when provider specified but no model",
      function()
        local neovim_ai_agent = require("neovim-ai-agent")

        neovim_ai_agent.setup({ provider = Providers.GeminiCLIProvider })
        local state = neovim_ai_agent.__get_state()
        eq("auto", state.model)
      end
    )

    it("uses custom model when both provider and model specified", function()
      local neovim_ai_agent = require("neovim-ai-agent")

      neovim_ai_agent.setup({
        provider = Providers.ClaudeCodeProvider,
        model = "custom-model",
      })
      local state = neovim_ai_agent.__get_state()
      eq("custom-model", state.model)
    end)
  end)

  describe("provider_extra_args", function()
    it("stores provider_extra_args on state", function()
      local neovim_ai_agent = require("neovim-ai-agent")
      neovim_ai_agent.setup({
        provider_extra_args = { "--no-session-persistence" },
      })
      local state = neovim_ai_agent.__get_state()
      eq({ "--no-session-persistence" }, state.provider_extra_args)
    end)

    it("defaults provider_extra_args to empty table", function()
      local neovim_ai_agent = require("neovim-ai-agent")
      neovim_ai_agent.setup({})
      local state = neovim_ai_agent.__get_state()
      eq({}, state.provider_extra_args)
    end)
  end)

  describe("BaseProvider", function()
    it("all providers have make_request", function()
      eq("function", type(Providers.OpenCodeProvider.make_request))
      eq("function", type(Providers.ClaudeCodeProvider.make_request))
      eq("function", type(Providers.CursorAgentProvider.make_request))
      eq("function", type(Providers.GeminiCLIProvider.make_request))
    end)
  end)

  describe("capabilities", function()
    it("declares model listing, sessions, and trust policy", function()
      eq("dynamic", Providers.OpenCodeProvider:_capabilities().model_listing)
      eq("static", Providers.ClaudeCodeProvider:_capabilities().model_listing)
      eq("dynamic", Providers.CursorAgentProvider:_capabilities().model_listing)
      eq("none", Providers.GeminiCLIProvider:_capabilities().model_listing)
      eq(true, Providers.OpenCodeProvider:_capabilities().sessions)
      eq(true, Providers.ClaudeCodeProvider:_capabilities().sessions)
      eq(false, Providers.GeminiCLIProvider:_capabilities().sessions)
      eq(
        "claude-sonnet-4-5",
        Providers.ClaudeCodeProvider:_capabilities().default_model
      )
    end)

    it("dangerous flags are opt-in and never in default commands", function()
      local claude = Providers.ClaudeCodeProvider:_capabilities()
      eq("opt_in_flags", claude.trust_policy)
      eq({ "--dangerously-skip-permissions" }, claude.dangerous_flags)

      local cursor = Providers.CursorAgentProvider:_capabilities()
      eq("opt_in_flags", cursor.trust_policy)
      eq({ "--trust", "--force" }, cursor.dangerous_flags)

      local kiro = Providers.KiroProvider:_capabilities()
      eq("opt_in_flags", kiro.trust_policy)
      eq({ "--trust-all-tools" }, kiro.dangerous_flags)

      local opencode = Providers.OpenCodeProvider:_capabilities()
      eq("none", opencode.trust_policy)
      eq({}, opencode.dangerous_flags)
    end)
  end)

  describe("process handling", function()
    local neovim_ai_agent = require("neovim-ai-agent")
    local Prompt = require("neovim-ai-agent.prompt")
    local ops = require("neovim-ai-agent.ops")
    local test_utils = require("neovim-ai-agent.test.test_utils")

    local content = { "local function foo()", "  return 1", "end" }

    --- @param command string[]
    --- @return neovim_ai_agent.Providers.BaseProvider
    local function command_provider(command)
      local provider = setmetatable({ _command = command }, {
        __index = BaseProvider,
      })
      function provider._build_command()
        return vim.deepcopy(provider._command)
      end
      function provider._get_provider_name()
        return "CommandProvider"
      end
      return provider
    end

    local function start_search(provider, opts)
      neovim_ai_agent.setup(test_utils.get_test_setup_options(opts, provider))
      test_utils.create_file(content, "lua", 2, 4)
      local state = neovim_ai_agent.__get_state()
      local context = Prompt.search(state)
      ops.search(context, { additional_prompt = "find the bugs" })
      return context
    end

    it("fails cleanly when the executable is missing", function()
      local provider = command_provider({ "neovim-ai-agent-no-such-binary" })
      local context = start_search(provider)

      eq("failed", context.state)
      eq(0, neovim_ai_agent.__get_state().tracking:active_count())
    end)

    it("includes provider name and stderr in exit failures", function()
      local provider =
        command_provider({ "sh", "-c", "echo 'boom details' >&2; exit 3" })

      local result
      neovim_ai_agent.setup(test_utils.get_test_setup_options({}, provider))
      test_utils.create_file(content, "lua", 2, 4)
      local state = neovim_ai_agent.__get_state()
      local context = Prompt.search(state)
      context:start_request({
        on_start = function() end,
        on_complete = function(status, res)
          result = { status = status, res = res }
        end,
        on_stdout = function() end,
        on_stderr = function() end,
      })

      vim.wait(2000, function()
        return context.state ~= "requesting"
      end, 20)

      eq("failed", context.state)
      eq("failed", result.status)
      assert.is_not_nil(result.res:find("CommandProvider", 1, true))
      assert.is_not_nil(result.res:find("boom details", 1, true))
    end)

    it("kills the process when provider_timeout is exceeded", function()
      local provider = command_provider({ "sleep", "30" })
      local context = start_search(provider, { provider_timeout = 200 })

      vim.wait(5000, function()
        return context.state ~= "requesting"
      end, 20)

      eq("failed", context.state)
      neovim_ai_agent.stop_all_requests()
    end)

    it("appends provider_extra_args to the provider command", function()
      local provider = command_provider({ "sleep", "30" })
      local captured
      local orig_system = vim.system
      vim.system = function(cmd, opts, on_exit)
        captured = cmd
        return orig_system(cmd, opts, on_exit)
      end

      local ok, err = pcall(function()
        local context = start_search(provider, {
          provider_extra_args = { "--opt-in-flag" },
        })
        neovim_ai_agent.stop_all_requests()
        eq("cancelled", context.state)
      end)
      vim.system = orig_system
      assert(ok, err)

      eq({ "sleep", "30", "--opt-in-flag" }, captured)
    end)

    it("rejects non-string provider_extra_args at setup", function()
      local ok = pcall(neovim_ai_agent.setup, {
        provider_extra_args = { "--ok", 42 },
      })
      assert.is_false(ok)
    end)
  end)
end)
