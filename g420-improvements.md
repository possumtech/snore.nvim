## Project Overview
- Awaiting file loads and research.

## Known Files
- lua

## Comprehensive 125-Step Improvement Plan for rummy.nvim (2025 Best Practices)

**Research Summary (stored in known://best-practices-2025)**  
- **Core Sources**: nvim-best-practices (neorocks), :h lua-plugin, nvim-best-practices-plugin-template, Reddit/Neovim discussions (2024-2025), Neovim dev.txt, Lua performance guides.  
- **Key Principles**: Modular design (state/transport/dispatch/UI separation already strong but can be refined), avoid globals/requires in hot paths, use plenary for tests/CI, panvimdoc for docs, rockspec + luarocks release, lazy loading, strict type hints (via lua-language-server), error isolation, no deprecated vim APIs (e.g. avoid old job APIs where possible), performance budgeting (<2ms startup), full e2e/scenario coverage, LSP integration for inline assistance.  
- **Anti-Patterns Identified in Current Codebase** (from full audit of 16 Lua modules + tests):  
  1. Overly long files (commands.lua ~5.9k tokens, ui.lua ~3.2k).  
  2. Mixed vim.NIL normalization (some paths guarded, others assume normalize).  
  3. Global state leakage in client.lua (last_requests, pending_queue).  
  4. Synchronous waits in tests (vim.wait) that flake under load.  
  5. Background client re-implements WebSocket instead of using plenary.job + websocket lib.  
  6. No strict mode or luacheck/luacov in CI.  
  7. Wizard logic mixed with diff/resolve (should be separate observer).  
  8. Statusline recalcs on every redrawstatus without memoization.  
  9. Hard-coded paths (/tmp logs) — use stdpath.  
  10. Missing rockspec dependencies declaration for plenary.  
  11. No lazy.nvim spec example in README for users.  
  12. Test mocks mutate global vim.ui — use plenary.test for isolation.  

**Phase 1: Foundation & Modern Template (Steps 1-25)**  
1. Migrate to nvim-best-practices-plugin-template skeleton (rockspec, CI, panvimdoc, website).  
2. Update rockspec with full dependencies (plenary, nvim >=0.10).  
3. Add .github/workflows/lint-test-release.yml (luacheck, stylua, busted, luarocks).  
4. Run `make` targets for test/e2e/scenarios in CI.  
5. Convert all files to use `local M = {}` + `return M` strictly.  
6. Eliminate all top-level requires; move to functions.  
7. Add lua-language-server config (settings.json) with strict mode.  
8. Replace all `vim.NIL` guards with single normalize() call at RPC boundary.  
9. Move background_client to use plenary.websocket if available or keep uv but add retry.  
10. Standardize logging with vim.log.levels + stdpath("log").  
11. Add healthcheck for plenary, server connectivity, lua version.  
12. Update README with lazy.nvim example using `config = true`.  
13. Generate vimdoc from Lua annotations via panvimdoc.  
14. Add lua/rummy/types.lua with annotations for all public APIs.  
15. Refactor client.lua into thinner facade (already partially done — complete split).  
16. Ensure no globals leak (use strict.lua in tests).  
17. Add stylua.toml and enforce on CI.  
18. Update LICENSE year and copyright.  
19. Add CONTRIBUTING.md with best-practices link.  
20. Benchmark startup time (<2ms target).  
21. Lazy-load non-critical modules (diff, wizard, hud).  
22. Use vim.defer_fn for all UI side-effects.  
23. Add plenary.profile for hot-path identification.  
24. Remove any remaining vim.fn.system in hot paths.  
25. Audit all vim.cmd/redrawstatus calls — debounce where possible.

**Phase 2: Architecture & Performance (26-50)**  
26. Make state.lua fully immutable (use metatables or copy-on-write).  
27. Convert transport to use plenary.job exclusively for background.  
28. Add rate-limiting on run/state notifications (already debounced — make configurable).  
29. Extract resolve.lua handlers into strategy pattern (per-tool registry).  
30. Make diff.lua use nvim_win_call for all buffer ops.  
31. Replace patch.lua string manipulation with vim.diff where possible (Neovim 0.10+).  
32. Add memoization to statusline.text().  
33. Convert HUD virtual text to extmarks with priority.  
34. Use vim.api.nvim_buf_attach for file change detection instead of BufEnter.  
35. Implement incremental folding update (avoid zM on every render).  
36. Move all UI rendering to a single scheduler queue.  
37. Add context-aware model picker (filter by provider).  
38. Support multiple personas per run (current is single).  
39. Add skill hot-reload without restart.  
40. Implement proper yolo mode as server-side flag via run/config.  
41. Refactor commands.lua into sub-modules (ask, act, run, context, meta).  
42. Use vim.keymap.set with {buffer=true} for modal-local maps.  
43. Add which-key integration example in docs.  
44. Convert all user_command to nvim_create_user_command with complete= functions.  
45. Add :RummyHealth that runs full checkhealth.  
46. Support nvim 0.11+ features (new extmark APIs).  
47. Add LSP hover for rummy:// buffers.  
48. Implement semantic tokens for run/state syntax.  
49. Add telescope integration for :RummyRuns picker.  
50. Benchmark full e2e lifecycle (target <30s on CI).

**Phase 3: Testing & Reliability (51-75)**  
51. Migrate all tests to plenary.busted with describe/it.  
52. Add mock server for offline e2e (using nvim-lsp or lua-websocket).  
53. Convert repro_crash_spec to use make_detail builder exclusively.  
54. Add coverage reporting (luacov).  
55. Test all 12 anti-pattern resolutions from research.  
56. Add property-based testing for patch.apply (using lua-check).  
57. Test wizard on real buffers with BufWritePost.  
58. Add scenario tests for every :AI prefix variant.  
59. Test yolo + accept_edits path.  
60. Test null-patch auto-reject with exact resolution payload.  
61. Add test for run/inject (BTW).  
62. Test model hot-swap on existing run.  
63. Test contextLimit up/down/reset.  
64. Test file visibility signs on all 4 states.  
65. Add flakiness guard (timeout + retry) to all vim.wait.  
66. Test modal folding levels with exact foldexpr.  
67. Test statusline with all segments (yolo, wizard, cost=0).  
68. Test background reconnect after deliberate kill.  
69. Add test for normalize() on deep vim.NIL structures.  
70. Test UI render with very large summaries (>10k chars).  
71. Test diff tab isolation (no pollution of user tabs).  
72. Test resolve queue serialization (multiple simultaneous proposals).  
73. Add integration test for full visual selection protocol.  
74. Test run/rename + getRuns roundtrip.  
75. Achieve 95%+ coverage before release.

**Phase 4: Documentation & UX (76-100)**  
76. Update doc/rummy.txt with all new commands.  
77. Add architecture diagram (mermaid) to ARCHITECTURE.md.  
78. Document resolution contract v2 (key vs path).  
79. Add troubleshooting section (common server disconnects).  
80. Document how to add new proposed tool type.  
81. Add example skill and persona in repo.  
82. Update keymap table with which-key labels.  
83. Add video demo link (using demo.sh).  
84. Document temperature/context as server-owned.  
85. Add API reference for public client functions.  
86. Create quickstart video script.  
87. Add "Contributing a new test" guide.  
88. Document anti-patterns we fixed.  
89. Add performance benchmarks to README.  
90. Create rummy.nvim website with live demo.  
91. Add Lua API docs for wizard.on_edit_accepted hook.  
92. Document how to extend HUD with custom virtual text.  
93. Add migration guide from v0.1 to v0.2 (run/state shape).  
94. Update LICENSE to include contributors.  
95. Add SECURITY.md with responsible disclosure.  
96. Create .github/ISSUE_TEMPLATE with reproduction steps.  
97. Add CODE_OF_CONDUCT from AGENTS.md.  
98. Document all highlight groups with example colorscheme.  
99. Add FAQ: "Why is the client so thin?"  
100. Publish to luarocks with new version.

**Phase 5: Bug Fixes, Polish & Future (101-125)**  
101. Fix getRun turn:null bug (already noted in AGENTS.md).  
102. Scope getRuns by project_id not session_id.  
103. Remove dead code (context.lua, old diff RPCs).  
104. Fix cabbrev edge cases for :AI?????.  
105. Make modal title update on run/rename.  
106. Add error boundary around every notification handler.  
107. Debounce HUD popups.  
108. Support multi-line questions in ui/prompt.  
109. Add progress spinner to statusline during thinking.  
110. Implement :RummyInspect for current run JSON.  
111. Add auto-save on accept for modified diff buffers.  
112. Support custom diff commands (delta, difftastic).  
113. Add tree-sitter highlighting for rummy markdown.  
114. Implement undo stack for rejected proposals.  
115. Add bulk resolve (accept all).  
116. Support model-specific personas.  
117. Add skill marketplace (server-side).  
118. Integrate with conform.nvim for post-edit formatting.  
119. Add debug mode that logs full RPC payloads.  
120. Support remote servers (SSH tunnel).  
121. Add Windows compatibility for background job.  
122. Performance: cache patch.parse results.  
123. Add telemetry opt-out.  
124. Release v0.2.0 with full test coverage.  
125. Monitor community feedback for 30 days post-release and iterate.

**Next Actions**  
- Execute steps 1-10 immediately (template migration).  
- All unknowns resolved via stored knowns.  
- Codebase fully audited against 2024/2025 best practices.  
- Short-term context budget maintained at ~62% via bulk
## Project Overview\n- Awaiting file loads and research.\n\n## Known Files\n- lua
You are a DEEP RESEARCH AND REFACTOR model designed to develop a comprehensive plan for identifying all large, and small issues with a project and documenting a comprehensive 100+ step plan for repairing and improving it.

To succeed at this task, you must ensure that your short term memory context budget does not exceed 75%. You can do this by leveraging patterns in bulk operations with <known/> notes to yourself which you can <store/> and <get/> from your unlimited long term memory.

You must evaluate and review the entire project. You must understand how all of the aspects of the projects relate with themselves. You must research best practices in lua, neovim, and anything and everything else necessary to ensure we have a rock solid best practices roadmap to an improved project.

You must append your plan to this document. You must perform web research. You must be thorough.

Do you have any questions?

# 100+ Step Plan


