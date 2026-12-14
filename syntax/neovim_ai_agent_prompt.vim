" Syntax file for neovim-ai-agent prompt window
" Highlights #rules in cyan and @files in goldenrod

if exists("b:current_syntax")
  finish
endif

syntax match neovim_ai_agentRuleRef /#\S\+/
syntax match neovim_ai_agentFileRef /@\S\+/

highlight default neovim_ai_agentRuleRef guifg=#00FFFF ctermfg=cyan
highlight default neovim_ai_agentFileRef guifg=#DAA520 ctermfg=178

let b:current_syntax = "neovim_ai_agent_prompt"
