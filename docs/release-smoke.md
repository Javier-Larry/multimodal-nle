# Preview smoke checklist

Target tag: `v0.1.0-preview.0` (2026-12-26).

## Automated checks

These were run locally on 2026-12-26 and are configured for GitHub Actions
(`ci.yml`). The workflow has not yet run on a GitHub runner:

- [x] `swift test` for TimelineCore, EditTools, RenderPipeline, AutoEdit,
      Interchange, MediaTools, AppUI
- [x] Python sidecar pytest + ruff + mypy strict for `services/agent` and
      `services/semantic`
- [x] `swiftlint --strict`
- [x] `xcodegen generate` + `xcodebuild … test`
- [x] TimelineCore line coverage 94.56% (gate is 90%)

## Live DeepSeek smoke (requires the owner's key)

The build environment does not have `DEEPSEEK_API_KEY`, so these must be run by
the maintainer on a machine with a funded key. Do not put the key in a log,
screenshot, commit or issue.

- [ ] Start from a clean clone following README prerequisites; generate, build,
      launch.
- [ ] With no key: AI generate buttons are disabled; the only invitation is to
      connect DeepSeek.
- [ ] Paste an invalid key: error says the key is invalid or expired, not a raw
      JSON body; no key was saved over a working connection.
- [ ] Paste a valid key: one request is made, status becomes "已连接 DeepSeek",
      both the AI page and the side panel show the connected state.
- [ ] Disconnect: key removed, AI actions disabled; reconnect works.
- [ ] Theme plan (text) with a real clip and music: returns a plan/candidate
      using `deepseek-chat`.
- [ ] Storyboard / draft vision review with images enabled: request uses
      `deepseek-flash` and returns a verdict. With images disabled, no frames
      leave the machine.
- [ ] Agent web search: returns sources, and the candidate can use them.
- [ ] Instruction tool loop: streaming text, up to 3 candidates, structured
      scores. Apply → one undo restores the original timeline.
- [ ] Export an MP4 and run the delivery check; autosave recovers a project.
- [ ] No key or request body is present in `git status`, logs or project files.

## Release actions

- [ ] Commit all changes; tag `v0.1.0-preview.0`; push to GitHub.
- [ ] Wait for CI on the tag to be green.
- [ ] Confirm the Release workflow created the GitHub Release with source
      archives only (no unsigned `.app`).
- [ ] Set repository About description and topics in README.
