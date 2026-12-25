---
name: mermaid-ascii
description: Render Mermaid diagrams as terminal text via ascii.sh (backed by termaid). Use for flowcharts, sequence diagrams, state/ER/class diagrams, Mermaid examples, or ASCII diagrams.
---

# Mermaid Terminal Text Renderer

## Hard rules

1. **Output is terminal text only.** No PNG, no Kitty overlay, no popup, no image protocol. Box-drawing Unicode is OK; images are not.
2. **Do NOT print the mermaid source code block in the reply.** The user has explicitly rejected source-code echoing. Only the rendered terminal text goes in the reply.
3. **Bash tool result must stay clean.** `ascii.sh` writes rendered text to a temp file and prints only the path on stdout (one line). Do NOT cat / echo the rendered text inside the Bash invocation; use the Read tool on the printed path instead.
4. **Always pipe Mermaid source via STDIN** (the Write tool is sandboxed to the working directory and will refuse `/tmp` paths).
5. **If `ascii.sh` exits non-zero**, write a one-line note in the reply explaining what couldn't be rendered (or fall back to a concise table / Unicode tree when helpful). Do NOT fall back to PNG or print the mermaid source.

## How to invoke

Two-step flow:

```bash
# 1. Render to temp file. stdout is just the file path (one line).
bash ~/.claude/skills/mermaid-ascii/ascii.sh <<'EOF'
flowchart LR
    A[用户请求] -->|通过| B[业务服务]
EOF
```

Then use the Read tool on the printed path to pull the rendered text into context, and embed those lines in the reply inside a plain code fence.

**One diagram = one Bash call.** Don't bundle multiple diagrams into one Bash command with `echo "=== title ==="` separators — the echoed labels pollute the tool result. Multiple diagrams → multiple separate Bash invocations; the tool-result framing already groups them.

## What the renderer supports

Backed by `edte/termaid` (supports CJK display width, inline edge labels, and solid sequence lifelines with `┬`/`├`/`┤` junctions):

| Element | Status |
|---|---|
| `graph` / `flowchart` (LR / TD / TB / BT / RL) | ✅ |
| `sequenceDiagram` (incl. `alt`/`loop`/`opt`/`par`, `Note`, `autonumber`, activations, `actor`/`database`) | ✅ |
| `stateDiagram-v2` / `classDiagram` / `erDiagram` | ✅ |
| `block`, `gitGraph`, `gantt`, `architecture`, `pie`, `treemap`, `treeview`, `mindmap`, `timeline`, `kanban`, `quadrantChart`, `xychart-beta`, `journey`, `packet` | ✅ |
| Node shapes (`[]`, `{}`, `()`, `[()]`, etc.) | ✅ |
| CJK node labels & CJK edge labels | ✅ |
| `subgraph` nesting | ✅ |
| `classDef` / colors / styling | ignored (plain terminal text) |

## Authoring tips to keep terminal output readable

- Keep diagrams reasonably small (if a diagram has many nodes or crossing loops, split it into a high-level overview + detail diagrams).
- Use the diagram type that matches the topology: `flowchart LR` for linear/branching flows, `sequenceDiagram` for request/response or retries, `stateDiagram-v2` for state machines, `erDiagram` for schemas.
- Keep labels concise so diagrams fit comfortably inside a normal terminal width without wrapping awkwardly.

## Fallback when rendering fails

When `ascii.sh` exits non-zero, write a single line like:

> (图无法渲染为 ASCII：&lt;reason from stderr&gt;)

Do **not** dump the mermaid source as a fallback — the user has rejected source echoing. No image, no popup, no fancy workaround.

## Exit codes

| Code | Meaning | Fallback |
|---|---|---|
| 0 | Rendered text written | use it |
| 2 | Input missing / empty stdin | fix the call |
| 3 | `termaid` binary missing | install + retry, or one-line note |
| 5 | `termaid` failed (syntax/render error) | one-line note |

## Prerequisites

- `termaid` on `PATH`, or fallback binary at `~/.local/bin/termaid`.
- Preferred local install uses the fork with solid sequence lifelines and tee junctions:
  - `git clone https://github.com/edte/termaid.git ~/code/termaid`
  - `uv tool install --editable ~/code/termaid`
