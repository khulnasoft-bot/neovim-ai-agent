# neovim-ai-agent

> **The AI client Neovim deserves — built by people who still enjoy writing code by hand.**

---

> [!WARNING]
> **The API is still moving.** This is a beta project: APIs may disappear or change. Please attach full debug logs when reporting a bug.

## Contents

- [Why another AI client?](#why-another-ai-client)
- [At a glance](#at-a-glance)
- [Quick start](#quick-start)
- [API reference](#neovim_ai_agent)
- [Completions](#completions)
- [Providers](#providers)
- [Extensions](#extensions)
- [Reporting a bug](#reporting-a-bug)

## Why another AI client?

This repo is an exploration ground for mixing AI with traditional coding. Hand coding is still important — the best tools augment the programmer instead of replacing them (see opencode vs Claude Code).

## At a glance

```mermaid
flowchart LR
    P[Prompt buffer] --> R[Provider CLI]
    R --> T[Temp result file]
    T --> O{Operation}
    O -->|search / vibe| Q[Quickfix list]
    O -->|visual| B[Buffer replacement]
    O -->|tutorial| W[Tutorial window]
```

| Action | API | Result |
| --- | --- | --- |
| Find locations with notes | `search()` | Quickfix list |
| Let the agent work on the project | `vibe()` | Quickfix list |
| Replace a visual selection | `visual()` | Buffer text |
| Generate a guide from context | `tutorial()` | Tutorial window |
| Reopen a previous result | `open()` | Selection window |

## Quick start

Requires Neovim with an LSP-capable setup and one of the supported provider CLIs on your `PATH`.

```lua
{
  "khulnasoft/neovim-ai-agent",
  config = function()
    local neovim_ai_agent = require("neovim-ai-agent")
    neovim_ai_agent.setup({})
  end,
}
```

Pick a provider with `setup({ provider = ... })`; if you omit `model`, the provider's default is used. See [Providers](#providers) for the full list.

## neovim_ai_agent
neovim-ai-agent is an agentic workflow that is meant to meld the current programmers ability
with the amazing powers of LLMs.  Instead of being a replacement, its meant to
augment the programmer.

As of now, the direction of neovim-ai-agent is to progress into agentic programming and surfacing
of information.  In the beginning and the original youtube video was about replacing
specific pieces of code.  The more i use neovim-ai-agent the more i realize the better use is
through `search` and `work`

### Basic Setup
```lua
{
  "khulnasoft/neovim-ai-agent",
  config = function()
    local neovim_ai_agent = require("neovim-ai-agent")

    -- File logging is useful when reporting bugs
    local cwd = vim.uv.cwd()
    local basename = vim.fs.basename(cwd)

    neovim_ai_agent.setup({
      -- provider = neovim_ai_agent.Providers.ClaudeCodeProvider, -- default: OpenCodeProvider
      logger = {
        level = neovim_ai_agent.DEBUG,
        path = "/tmp/" .. basename .. ".neovim-ai-agent.debug",
        print_on_error = true,
      },
      -- Providers run in the cwd; tools may need permission for outside paths
      tmp_dir = "./tmp",

      completion = {
        -- Folders containing <skill_name>/SKILL.md files
        custom_rules = { "scratch/custom_rules/" },
        files = {
          -- enabled = true,
          -- max_file_size = 102400, -- bytes, skip larger files
          -- max_files = 5000,
          -- exclude = { ".env", ".env.*", "node_modules", ".git" },
        },
        source = "cmp", -- or "blink"
      },

      -- Rules are discovered relative to the request's directory
      md_files = { "AGENT.md" },
    })

    vim.keymap.set("v", "<leader>9v", function()
      neovim_ai_agent.visual()
    end)
    vim.keymap.set("n", "<leader>9x", function()
      neovim_ai_agent.stop_all_requests()
    end)
    vim.keymap.set("n", "<leader>9s", function()
      neovim_ai_agent.search()
    end)
  end,
}
```

### Usage
I would highly recommend trying out `search` as its the direction the library is going

```lua
neovim_ai_agent.search()
```

See search for more details

### Description
| Name | Type | Default Value |
| --- | --- | --- |
| `setup` | `fun(opts?: neovim_ai_agent.Options): nil` | - |
| `search` | `fun(opts: neovim_ai_agent.ops.SearchOpts): neovim_ai_agent.TraceID` | - |
| `vibe` | `fun(opts?: neovim_ai_agent.ops.Opts): neovim_ai_agent.TraceID \| nil` | - |
| `open` | `fun(): nil` | - |
| `retry` | `fun(request: neovim_ai_agent.Prompt): nil` | - |
| `followup` | `fun(request: neovim_ai_agent.Prompt, opts?: neovim_ai_agent.ops.Opts): neovim_ai_agent.TraceID \| nil` | - |
| `visual` | `fun(opts: neovim_ai_agent.ops.Opts): neovim_ai_agent.TraceID` | - |
| `view_logs` | `fun(): nil` | - |
| `stop_all_requests` | `fun(): nil` | - |
| `clear_previous_requests` | `fun(): nil` | - |
| `Extensions` | `neovim_ai_agent.Extensions` | - |

### API

#### setup
Sets up neovim_ai_agent.  Must be called for this library to work.  This is how we setup
in flight request spinners, set default values, get completion to work the
way you want it to.

#### search
Performs a search across your project with the prompt you provide and return out a list of
locations with notes that will be put into your quick fix list.

#### vibe
will ask opencode or whatever provider currently being used to perform a vibe
session.

#### open
Opens a history browser over previous requests (success, failed, and
cancelled), newest first. Select an entry to open its result; failed and
cancelled entries can be retried or deleted instead.

| Key | Action |
| --- | --- |
| `Enter` | Open the selected result (quickfix for search/vibe, window for tutorial) |
| `d` | Delete the selected request from history and persisted state |
| `r` | Retry the selected request with its stored prompt |
| `f` | Follow up on the selected request's provider session (search/vibe only) |
| `o` | Cycle the operation filter (all/search/vibe/visual/tutorial) |
| `e` | Cycle the state filter (all/success/failed/cancelled) |
| `q` | Close the window |

#### retry
Re-runs a previous request's operation using only its stored prompt text
and the current provider configuration. Runtime state from the old request
is never reused. `visual` requests cannot be retried.

#### followup
Continues the provider session of a completed `search`/`vibe` request when
the provider supports sessions (currently OpenCode and Claude Code). The
new request reuses the original provider and session id, so the provider
sees the follow-up as part of the same conversation. Providers without
session support continue to work one-shot; `followup` returns `nil` for
them or when the request has no session id. Session ids are stored as
request metadata and redacted from logs.

#### visual
takes your current selection and sends that along with the prompt provided and replaces
your visual selection with the results

#### view_logs
view_logs allows you to select the request you want to see and then you
get to see the logs.

#### stop_all_requests
stops all in flight requests.  this means that the underlying process will
be killed (OpenCode) and any result will be discared

#### clear_previous_requests
clears all previous search and visual operations

#### Extensions
check out Worker for cool abstraction on search and vibe

## neovim_ai_agent.Extensions.Worker
A persistent way to keep track of work.

this will likely be where the most change and focus goes into.  I would like
to take this into worktree territory and be able to swap between stuff super
slick.

Until then, it is going to be a single bit of work that you can provide
the description and then use search to find what is left that needs to be done.

### Description
| Name | Type | Default Value |
| --- | --- | --- |
| `set_work` | `fun(opts?: neovim_ai_agent.WorkOpts): nil` | - |
| `search` | `fun(): nil` | - |

### API

#### set_work
will set the work for the project.  If opts provide a description then no
input capture of work description will be required

#### search
will use neovim_ai_agent.search to find what is left to be done for this work item to be
considered done

## neovim_ai_agent.Options
No description.

### Description
| Name | Type | Default Value |
| --- | --- | --- |
| `logger` | `neovim_ai_agent.Logger.Options \| nil` | - |
| `model` | `string \| nil` | - |
| `in_flight_options` | `neovim_ai_agent.StatusWindow.Opts \| nil` | - |
| `md_files` | `string[] \| nil` | - |
| `provider` | `neovim_ai_agent.Providers.BaseProvider \| nil` | - |
| `provider_extra_args` | `string[] \| nil` | - |
| `provider_timeout` | `number \| nil` | - |
| `display_errors` | `boolean \| nil` | - |
| `auto_add_skills` | `boolean \| nil` | - |
| `completion` | `neovim_ai_agent.Completion \| nil` | - |
| `tmp_dir` | `string \| nil` | - |

### API

#### logger
No description.

#### model
No description.

#### in_flight_options
No description.

#### md_files
No description.

#### provider
No description.

#### provider_extra_args
Extra arguments appended to the provider command. This is the **only** way
to enable flags that bypass permission prompts (see
[provider trust](#provider-trust-and-dangerous-flags)). Every element must
be a non-empty string; invalid values are rejected at `setup()`.

#### provider_timeout
Milliseconds before a provider process is killed. When unset, the provider
CLI's own behavior applies. Useful for providers that can hang.

#### display_errors
No description.

#### auto_add_skills
No description.

#### completion
No description.

#### tmp_dir
No description.

## neovim_ai_agent.State.Tracking
No description.

### Description
| Name | Type | Default Value |
| --- | --- | --- |
| `history` | `neovim_ai_agent.Prompt[]` | - |
| `id_to_request` | `table<number, neovim_ai_agent.Prompt>` | - |
| `setup` | `fun(opts: neovim_ai_agent.State.Tracking.Config.Options): nil` | - |

### API

#### history
No description.

#### id_to_request
No description.

#### setup
No description.

## neovim_ai_agent.ops.Opts
The options that are used throughout all the interations with neovim-ai-agent.  This
includes search, visual, and others

### Description
| Name | Type | Default Value |
| --- | --- | --- |
| `additional_prompt` | `string \| nil` | - |
| `additional_rules` | `neovim_ai_agent.Agents.Rule[] \| nil` | - |

### API

#### additional_prompt
by providing `additional_prompt` you will not be required to provide a prompt.
this allows you to define actions based on remaps

```lua
remap("n", "<leader>9d", function()
  --- this function could be used to auto debug your project
  neovim_ai_agent.search({
    additional_prompt = [[
run `make test` and debug the test failures and provide me a comprehensive set of steps where
the tests are breaking ]]
  })
end)
```

This would kick off a search job that will run your tests in the background.
the resulting failures would be diagnosed and search results would be transfered
into a quick fix list.

#### additional_rules
can be used to provide extra args.  If you have a skill called "cloudflare" you could
provide the rule for cloudflare and its context will be injected into your request

## neovim_ai_agent.ops.SearchOpts
See `neovim_ai_agent.opts.Opts` for more information.

There are no properties yet.  But i would like to tweek some behavior based on opts

### Description
| Name | Type | Default Value |
| --- | --- | --- |
| - | - | - |

### API
No properties.

## neovim_ai_agent.WorkOpts
No description.

### Description
| Name | Type | Default Value |
| --- | --- | --- |
| `description` | `string \| nil` | - |

### API

#### description
No description.

## neovim_ai_agent.Completion
No description.

### Description
| Name | Type | Default Value |
| --- | --- | --- |
| `source` | `"cmp" \| "blink" \| nil` | - |
| `custom_rules` | `string[]` | - |
| `files` | `neovim_ai_agent.Files.Config?` | - |

### API

#### source
No description.

#### custom_rules
No description.

#### files
No description.

## neovim_ai_agent.Logger.Options
No description.

### Description
| Name | Type | Default Value |
| --- | --- | --- |
| `level` | `number?` | - |
| `type` | `"print" \| "void" \| "file" \| nil` | - |
| `path` | `string?` | - |
| `print_on_error` | `boolean \| nil` | - |
| `max_requests_cached` | `number \| nil` | - |

### API

#### level
No description.

#### type
No description.

#### path
No description.

#### print_on_error
No description.

#### max_requests_cached
No description.

## neovim_ai_agent.StatusWindow.Opts
this is pure a class for testing.   helps controls timings

### Description
| Name | Type | Default Value |
| --- | --- | --- |
| `throbber_opts` | `neovim_ai_agent.Throbber.Opts \| nil` | - |
| `in_flight_interval` | `number \| nil` | - |
| `enable` | `boolean \| nil` | - |

### API

#### throbber_opts
options for the throbber in the top left

#### in_flight_interval
frequency in which the in-flight interval checks to see if it should be
displayed / removed

#### enable
defaults to true

## neovim_ai_agent.Agents.Rule
No description.

### Description
| Name | Type | Default Value |
| --- | --- | --- |
| `name` | `string` | - |
| `path` | `string` | - |
| `absolute_path` | `string?` | - |

### API

#### name
No description.

#### path
No description.

#### absolute_path
No description.

## Completions

Reference rules and files directly in the prompt buffer:

| Trigger | Resolves | Configuration |
| --- | --- | --- |
| `#` | Rules from your configured rule directories | `completion.custom_rules` |
| `@` | Project files | `completion.files` |

Referenced content is resolved and injected into the AI context automatically. Requires cmp with `source = "cmp"` in your completion config.

## Providers

Multiple AI CLI backends are supported. Set `provider` in `setup()` to switch; an explicit `model` always overrides the default.

| Provider | CLI tool | Default model | Model listing | Sessions | Trust policy |
| --- | --- | --- | --- | --- | --- |
| `OpenCodeProvider` (default) | `opencode` | `opencode/claude-sonnet-4-5` | dynamic | no | none |
| `ClaudeCodeProvider` | `claude` | `claude-sonnet-4-5` | static | no | opt-in flags |
| `CursorAgentProvider` | `cursor-agent` | `sonnet-4.5` | dynamic | no | opt-in flags |
| `KiroProvider` | `kiro-cli` | `claude-sonnet-4.5` | none | no | opt-in flags |
| `GeminiCLIProvider` | `gemini` | `auto` | none | no | none |

- **Model listing** — `dynamic` providers can enumerate models from the CLI (`fetch_models`), `static` returns a built-in list, `none` means unsupported.
- **Sessions** — whether the provider supports follow-up/session requests. All current providers are `false`; follow-up requests are tracked as separate requests.
- **Trust policy** — `opt-in flags` means the provider ships flags that bypass its own permission prompts. They are **never** added automatically.

```lua
neovim_ai_agent.setup({
  provider = neovim_ai_agent.Providers.ClaudeCodeProvider,
  model = "claude-sonnet-4-5", -- optional
})
```

### Provider trust and dangerous flags

Some provider CLIs can skip their interactive permission prompts entirely. neovim-ai-agent deliberately does **not** pass those flags by default — your provider's normal permission/trust settings apply to every request.

Each provider declares its dangerous flags in `provider.capabilities.dangerous_flags`. To opt in, pass them explicitly:

```lua
neovim_ai_agent.setup({
  provider = neovim_ai_agent.Providers.ClaudeCodeProvider,
  -- ⚠️ bypasses claude's permission prompts for every request
  provider_extra_args = { "--dangerously-skip-permissions" },
})
```

Only enable these if you understand the implications: the provider CLI can read, write, and execute with your full user privileges.

### Provider process handling

- The provider command and `provider_extra_args` are validated before the process starts; a missing executable or malformed args fails the request cleanly with the provider name instead of crashing.
- Non-zero exits report the provider name, exit code, signal, and the last lines of stderr in the request logs.
- `provider_timeout` (milliseconds) kills hung provider processes.
- `stop_all_requests()` kills in-flight provider processes.

## State, logs, and troubleshooting

### Temporary files and persisted state

Everything request-related lives under `tmp_dir` (default `./tmp`, expand `~` etc. with `vim.fn.expand`):

| Path | Contents |
| --- | --- |
| `<tmp_dir>/neovim-ai-agent-<id>` | Provider response file for an in-flight request |
| `<tmp_dir>/neovim-ai-agent-<id>-prompt` | The assembled prompt sent to the provider |
| `<tmp_dir>/neovim-ai-agent-state` | Persisted request history (versioned JSON, schema v1) |

The state file restores search/vibe/tutorial history across Neovim restarts. It is schema-versioned: newer versions are ignored with a warning, legacy unversioned files are migrated, and malformed entries are dropped individually. In-memory state is never affected by write failures.

### Logs

Configure `logger.path` to write logs to a file (see [Basic Setup](#basic-setup)). Without it, logs go to the message area / `:messages`. `view_logs()` opens a picker to inspect any past request's logs.

> [!WARNING]
> Logs can contain secrets (API keys in env, file contents). Scrub the `query` field before sharing.

### Troubleshooting

| Symptom | Likely cause / fix |
| --- | --- |
| `ProviderName: executable not found: <cli>` | The provider CLI isn't on `PATH`. Install it and restart Neovim, or pick another `provider`. |
| Request fails with `process failed (code: N)` | The provider exited non-zero. Check `view_logs()` for stderr tail, provider auth (`claude login`, `opencode auth`, etc.), and `provider_timeout`. |
| Completions (`#`, `@`) don't resolve | Requires an LSP-capable setup for `@` file completion and the configured `completion.source` (`cmp` or `blink`) for `#` rules. |
| Old requests reappear after restart | Expected — history is restored from `<tmp_dir>/neovim-ai-agent-state`. Delete entries in the `open()` browser or remove the file. |
| State file warnings on startup | A newer plugin version wrote the file, or it was corrupted. The plugin ignores/migrates it safely; delete the file to start fresh. |
| Request hangs | Set `provider_timeout`, or `<leader>9x`-style `stop_all_requests()` to kill the process. |

## Extensions

<details>
<summary><b>Telescope — model selector</b></summary>

With [telescope.nvim](https://github.com/nvim-telescope/telescope.nvim) installed, switch models on the fly:

```lua
vim.keymap.set("n", "<leader>9m", function()
  require("neovim-ai-agent.extensions.telescope").select_model()
end)
```

The selected model is used for all subsequent requests in the current session.

</details>

<details>
<summary><b>Telescope — provider selector</b></summary>

Switch between providers (OpenCode, Claude, Cursor, Kiro) without restarting Neovim. Switching also resets the model to that provider's default.

```lua
vim.keymap.set("n", "<leader>9p", function()
  require("neovim-ai-agent.extensions.telescope").select_provider()
end)
```

</details>

<details>
<summary><b>fzf-lua</b></summary>

If you use [fzf-lua](https://github.com/ibhagwan/fzf-lua) instead of telescope, the same pickers are available:

```lua
vim.keymap.set("n", "<leader>9m", function()
  require("neovim-ai-agent.extensions.fzf_lua").select_model()
end)

vim.keymap.set("n", "<leader>9p", function()
  require("neovim-ai-agent.extensions.fzf_lua").select_provider()
end)
```

</details>

## Reporting a bug

1. Reproduce the issue with logging enabled.
2. Capture the last run's logs with `:lua require("neovim-ai-agent").view_logs()`.
3. Open an issue with the full logs and the steps to reproduce.

Please don't open feature requests — those are better discussed publicly. If you do file one, it will likely be closed.

> [!TIP]
> Logs can contain secrets. Remove the `query` field before sharing them.
