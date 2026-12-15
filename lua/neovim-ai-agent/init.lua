local Logger = require("neovim-ai-agent.logger.logger")
local Level = require("neovim-ai-agent.logger.level")
local Providers = require("neovim-ai-agent.providers")
local Shared = require("neovim-ai-agent.api.shared")
local Setup = require("neovim-ai-agent.api.setup")
local Operations = require("neovim-ai-agent.api.operations")
local History = require("neovim-ai-agent.api.history")
local Ui = require("neovim-ai-agent.api.ui")
local Config = require("neovim-ai-agent.api.config")

--- @class neovim_ai_agent.Completion
--- @docs included
--- @field source "cmp" | "blink" | nil
--- @field custom_rules string[]
--- @field files neovim_ai_agent.Files.Config?

--- @class neovim_ai_agent.Options
--- @docs base
--- @field logger? neovim_ai_agent.Logger.Options
--- @field model? string
--- @field in_flight_options? neovim_ai_agent.StatusWindow.Opts
--- @field md_files? string[]
--- @field provider? neovim_ai_agent.Providers.BaseProvider
--- @field provider_extra_args? string[]
--- extra arguments appended to the provider command.  Dangerous flags that
--- bypass permission prompts (see provider capabilities) are opt-in here
--- @field provider_timeout? number
--- milliseconds before a provider process is killed; nil means no timeout
--- @field display_errors? boolean
--- @field auto_add_skills? boolean
--- @field completion? neovim_ai_agent.Completion
--- @field tmp_dir? string

--- @alias neovim_ai_agent.TraceID number

--- @class neovim_ai_agent
--- neovim-ai-agent is an agentic workflow that is meant to meld the current programmers ability
--- with the amazing powers of LLMs.  Instead of being a replacement, its meant to
--- augment the programmer.
---
--- As of now, the direction of neovim-ai-agent is to progress into agentic programming and surfacing
--- of information.  In the beginning and the original youtube video was about replacing
--- specific pieces of code.  The more i use neovim-ai-agent the more i realize the better use is
--- through `search` and `work`
---
--- ### Basic Setup
--- ```lua
--- {
---   "khulnasoft/neovim-ai-agent",
---   config = function()
---     local neovim_ai_agent = require("neovim-ai-agent")
---
---     -- File logging is useful when reporting bugs
---     local cwd = vim.uv.cwd()
---     local basename = vim.fs.basename(cwd)
---
---     neovim_ai_agent.setup({
---       -- provider = neovim_ai_agent.Providers.ClaudeCodeProvider, -- default: OpenCodeProvider
---       logger = {
---         level = neovim_ai_agent.DEBUG,
---         path = "/tmp/" .. basename .. ".neovim-ai-agent.debug",
---         print_on_error = true,
---       },
---       -- Providers run in the cwd; tools may need permission for outside paths
---       tmp_dir = "./tmp",
---
---       completion = {
---         -- Folders containing <skill_name>/SKILL.md files
---         custom_rules = { "scratch/custom_rules/" },
---         files = {
---           -- enabled = true,
---           -- max_file_size = 102400, -- bytes, skip larger files
---           -- max_files = 5000,
---           -- exclude = { ".env", ".env.*", "node_modules", ".git" },
---         },
---         source = "cmp", -- or "blink"
---       },
---
---       -- Rules are discovered relative to the request's directory
---       md_files = { "AGENT.md" },
---     })
---
---     vim.keymap.set("v", "<leader>9v", function()
---       neovim_ai_agent.visual()
---     end)
---     vim.keymap.set("n", "<leader>9x", function()
---       neovim_ai_agent.stop_all_requests()
---     end)
---     vim.keymap.set("n", "<leader>9s", function()
---       neovim_ai_agent.search()
---     end)
---   end,
--- }
--- ```
---
--- ### Usage
--- I would highly recommend trying out `search` as its the direction the library is going
---
--- ```lua
--- neovim_ai_agent.search()
--- ```
---
--- See search for more details
---
--- This module is a compatibility facade. Implementation lives in focused
--- modules under `neovim-ai-agent.api.*`:
--- * `api.setup` - setup() and option validation
--- * `api.operations` - search, vibe, visual, tutorial, retry
--- * `api.history` - request history browser, logs, request lifecycle controls
--- * `api.ui` - quickfix/tutorial/info display actions
--- * `api.config` - model, provider, and md file configuration
---
--- @docs base
--- @field setup fun(opts?: neovim_ai_agent.Options): nil
--- Sets up neovim_ai_agent.  Must be called for this library to work.  This is how we setup
--- in flight request spinners, set default values, get completion to work the
--- way you want it to.
--- @field search fun(opts: neovim_ai_agent.ops.SearchOpts): neovim_ai_agent.TraceID
--- Performs a search across your project with the prompt you provide and return out a list of
--- locations with notes that will be put into your quick fix list.
--- @field vibe fun(opts?: neovim_ai_agent.ops.Opts): neovim_ai_agent.TraceID | nil
--- will ask opencode or whatever provider currently being used to perform a vibe
--- session.
--- @field open fun(): nil
--- Opens a selection window for you to select the last interaction to open
--- and display its contents in a way that makes sense for its type.  For
--- search and vibe, it will open the qfix window.  For tutorial, it will open
--- the tutorial window.
--- @field visual fun(opts: neovim_ai_agent.ops.Opts): neovim_ai_agent.TraceID
--- takes your current selection and sends that along with the prompt provided and replaces
--- your visual selection with the results
--- @field view_logs fun(): nil
--- view_logs allows you to select the request you want to see and then you
--- get to see the logs.
--- @field stop_all_requests fun(): nil
--- stops all in flight requests.  this means that the underlying process will
--- be killed (OpenCode) and any result will be discared
--- @field clear_previous_requests fun(): nil
--- clears all previous search and visual operations
--- @field followup fun(request: neovim_ai_agent.Prompt, opts?: neovim_ai_agent.ops.Opts): neovim_ai_agent.TraceID | nil
--- continues the provider session of a completed search/vibe request when
--- the provider supports sessions; returns nil otherwise
--- @field Extensions neovim_ai_agent.Extensions
--- check out Worker for cool abstraction on search and vibe
local neovim_ai_agent = {
  DEBUG = Level.DEBUG,
  INFO = Level.INFO,
  WARN = Level.WARN,
  ERROR = Level.ERROR,
  FATAL = Level.FATAL,
}

function neovim_ai_agent.setup(opts)
  Setup.setup(opts)
end

function neovim_ai_agent.info()
  Ui.info()
end

function neovim_ai_agent.open_tutorial(context)
  Ui.open_tutorial(context)
end

function neovim_ai_agent.retry(request)
  Operations.retry(request)
end

function neovim_ai_agent.followup(request, opts)
  return Operations.followup(request, opts)
end

function neovim_ai_agent.open()
  History.open()
end

function neovim_ai_agent.vibe(opts)
  return Operations.vibe(opts)
end

function neovim_ai_agent.search(opts)
  return Operations.search(opts)
end

function neovim_ai_agent.tutorial(opts)
  Operations.tutorial(opts)
end

function neovim_ai_agent.visual(opts)
  return Operations.visual(opts)
end

function neovim_ai_agent.view_logs()
  History.view_logs()
end

function neovim_ai_agent.open_qfix_for_request(request)
  Ui.open_qfix_for_request(request)
end

function neovim_ai_agent.stop_all_requests()
  History.stop_all_requests()
end

function neovim_ai_agent.clear_previous_requests()
  History.clear_previous_requests()
end

--- if you touch this function you will be fired
--- @return neovim_ai_agent.State | nil
function neovim_ai_agent.__get_state()
  return Shared.get_state_or_nil()
end

function neovim_ai_agent.add_md_file(md)
  return Config.add_md_file(md)
end

function neovim_ai_agent.rm_md_file(md)
  return Config.rm_md_file(md)
end

function neovim_ai_agent.set_model(model)
  return Config.set_model(model)
end

function neovim_ai_agent.get_model()
  return Config.get_model()
end

function neovim_ai_agent.get_provider()
  return Config.get_provider()
end

function neovim_ai_agent.set_provider(provider)
  return Config.set_provider(provider)
end

function neovim_ai_agent.__debug()
  Logger:configure({
    path = nil,
    level = Level.DEBUG,
  })
end

neovim_ai_agent.Providers = Providers

--- @class neovim_ai_agent.Extensions
--- @field Worker neovim_ai_agent.Extensions.Worker
neovim_ai_agent.Extensions = {
  Worker = require("neovim-ai-agent.extensions.work.worker"),
}
return neovim_ai_agent
