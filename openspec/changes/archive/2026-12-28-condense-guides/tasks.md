# Tasks

## 1. Baseline and structure

- [x] 1.1 Capture the current guide baseline (list the 6 target files and record line counts/headings) and confirm the per-guide target structures from design.md; verify by saving/producing a short working note in the apply session output showing all 6 guides and their target section outlines.
- [x] 1.2 Define the shared editing rules for the pass (link to README/other guides for duplicated content, keep command names/flags intact, one representative example per workflow, consistent `mix dala.*` naming); verify by checking the rules are reflected in the apply notes before editing.

## 2. Condense workflow guides

- [x] 2.1 Rewrite `guides/beginner_guide.md` to the beginner structure (Purpose, Prerequisites, Setup/First run, Next steps), removing repeated explanations; verify the file contains those sections, keeps key commands (`mix dala.new`, `mix dala.install`, `mix dala.doctor`, `mix dala.devices`, `mix dala.deploy`), and has a lower line count than baseline.
- [x] 2.2 Rewrite `guides/development_workflow.md` to the workflow structure (Purpose, Prerequisites, Common workflows, Troubleshooting pointers), consolidating overlapping run/update/debug examples; verify the file contains those sections, keeps key commands (`mix dala.deploy`, `mix dala.watch`, `mix dala.push`, `mix dala.connect`, `mix dala.logs`), and has a lower line count than baseline.
- [x] 2.3 Rewrite `guides/release_and_packaging.md` to the release structure (Purpose, Prerequisites, Build/package/publish per platform, Common issues), keeping platform-specific notes concise; verify the file contains those sections, keeps key commands (`mix dala.release`, `mix dala.publish`, `mix dala.release.android`, `mix dala.publish.android`, `mix dala.provision`), and has a lower line count than baseline.

## 3. Condense reference and architecture guides

- [x] 3.1 Condense `guides/dala_commands.md` into a compact command index grouped by workflow (core/device/dev/release/utilities) with one-line purpose, key flags/example, and `mix help <task>` pointers; verify the file is materially shorter than baseline and still references the main task names used across the other guides.
- [x] 3.2 Condense `guides/architecture.md` to the architecture structure (Purpose, System map, Key layers/data flows, Key modules/seams, Gotchas/pointers) and replace deep duplicated detail with links to AGENTS/build_release where appropriate; verify the file contains those sections, retains key module/layer names, and has a lower line count than baseline.
- [x] 3.3 Condense `guides/tui.md` to the TUI structure (Purpose, Quick start, Keybindings, Panels/features, Pointers) while keeping current key actions; verify the file contains those sections, keeps `mix dala_dev.tui` and core keybindings, and remains concise.

## 4. Consistency and integration check

- [x] 4.1 Run an integration pass across all 6 guides to confirm headings are consistent, local links/paths referenced in edited sections resolve, terminology uses `mix dala.*`/`dala_dev` consistently, and no guide contradicts the condensed command/index; verify with a Markdown/link sanity check (e.g., `rg` for old removed anchors or obvious broken local links) and a final line-count summary showing all 6 guides are shorter/clearer.

## Workflow follow-up

- Review the condensed guides for any obvious stale technical claims noticed during editing and report them as follow-up (out of scope to fix broadly in this change).
- Archive the change after the project's review requirements are satisfied.
