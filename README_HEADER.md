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

___DOCS___

## Completions

Reference rules and files directly in the prompt buffer:

| Trigger | Resolves | Configuration |
| --- | --- | --- |
| `#` | Rules from your configured rule directories | `completion.custom_rules` |
| `@` | Project files | `completion.files` |

Referenced content is resolved and injected into the AI context automatically. Requires cmp with `source = "cmp"` in your completion config.

## Providers

Multiple AI CLI backends are supported. Set `provider` in `setup()` to switch; an explicit `model` always overrides the default.

| Provider | CLI tool | Default model |
| --- | --- | --- |
| `OpenCodeProvider` (default) | `opencode` | `opencode/claude-sonnet-4-5` |
| `ClaudeCodeProvider` | `claude` | `claude-sonnet-4-5` |
| `CursorAgentProvider` | `cursor-agent` | `sonnet-4.5` |
| `GeminiCLIProvider` | `gemini` | `auto` |

```lua
neovim_ai_agent.setup({
  provider = neovim_ai_agent.Providers.ClaudeCodeProvider,
  model = "claude-sonnet-4-5", -- optional
})
```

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
