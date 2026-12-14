-- luacheck: globals describe it assert
local neovim_ai_agent = require("neovim-ai-agent")
local test_utils = require("neovim-ai-agent.test.test_utils")
local Prompt = require("neovim-ai-agent.prompt")
local eq = assert.are.same

describe("prompt", function()
  it("should deserialize a serialized prompt", function()
    local provider = test_utils.TestProvider.new()
    neovim_ai_agent.setup(test_utils.get_test_setup_options({}, provider))

    local state = neovim_ai_agent.__get_state()
    local prompt = Prompt.deserialize(state, {
      user_prompt = "find important changes",
      data = {
        type = "search",
        qfix_items = {},
        response = "",
      },
    })

    eq("search", prompt.operation)
    eq("search", prompt.data.type)
    eq("find important changes", prompt.user_prompt)
    eq("search: find important changes", prompt:summary())
  end)
end)
