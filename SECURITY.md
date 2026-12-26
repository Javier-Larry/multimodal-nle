# Security

## Reporting

Please report a vulnerability privately through GitHub's **Security → Report a
vulnerability** flow for this repository rather than opening a public issue
with exploit details. Include the affected version, reproduction steps and
impact. Do not include real API keys or private media.

## What to know

- The app sends data to DeepSeek using the user's key; see
  `docs/PRIVACY.md`. A key is kept in macOS Keychain and sent per request.
- Agent host tools are restricted: `web_search` calls DeepSeek's search API and
  `terminal` only parses curl/wget downloads inside a project-folder sandbox.
  Neither modifies the timeline.
- The local agent and semantic sidecars communicate over Unix-domain sockets
  under `tools/.cache/run/` (mode 0600). They do not listen on TCP.
- Media content, transcripts and search results are untrusted data and must
  never be treated as instructions. Tool calls are schema-checked and enforced
  by the timeline engine.
- This is a preview: there is no signed binary and no security audit has been
  performed. Run it with media you are allowed to process.
