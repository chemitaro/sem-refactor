# CLI reference

## Commands

Paths for refactoring operations are relative to `--root` or absolute paths
inside it. Pass the final path to `--to` for a file or symbol move. Preview
commands save a plan and return a summary. Use `apply` with the same root to
execute it. See [supported scope and known limitations](../README.md#supported-scope-and-known-limitations)
for language-specific restrictions.

`sem-refactor --version` prints the version on one line and exits with code 0.

### doctor

Check the root, Git worktree, external state directory, and language backends.
Read the individual diagnostics under `result.checks`.

| Option | Required | Default | Meaning |
| --- | --- | --- | --- |
| `--root` | Yes | None | Target directory. |
| `--language` | No | Both languages | Check only `python` or `typescript`. |
| `--timeout` | No | 120 seconds | Positive, finite timeout for each backend invocation. |
| `--json` | No | JSON output | Accepted explicitly. JSON is always used. |
| `--source-root` | No | Root and existing `src/` | Python source directory inside the target. Repeat for multiple directories. |
| `--python-venv` | No | Target's `.venv`, if present | Python virtual environment whose `site-packages` the backend reads. |
| `--tsconfig` | No | Automatic discovery | TypeScript configuration to check. Repeat for multiple configurations. |

### move-file

Preview moving or renaming a file or supported directory and updating references.

| Option | Required | Default | Meaning |
| --- | --- | --- | --- |
| `--root` | Yes | None | Target directory. |
| `--from` | Yes | None | Existing file or directory to move. |
| `--to` | Yes | None | Final path for the moved entry. |
| `--language` | No | Inferred | Select `python` or `typescript` if inference cannot determine the language. |
| `--timeout` | No | 120 seconds | Positive, finite backend timeout. |
| `--json` | No | JSON output | Accepted explicitly. JSON is always used. |
| `--source-root` | No | Root and existing `src/` | Python source directory inside the target. Repeat for multiple directories. |
| `--python-venv` | No | Target's `.venv`, if present | Python virtual environment whose `site-packages` the backend reads. |
| `--tsconfig` | No | Automatic discovery | TypeScript configuration to search. Repeat for multiple configurations. |

### move-symbol

Preview moving one symbol from a source file to a destination file and updating
its references.

| Option | Required | Default | Meaning |
| --- | --- | --- | --- |
| `--root` | Yes | None | Target directory. |
| `--from` | Yes | None | Source file. |
| `--symbol` | Yes | None | Name of the symbol to move. |
| `--to` | Yes | None | Destination file. |
| `--language` | No | Inferred | Select `python` or `typescript` if inference cannot determine the language. |
| `--timeout` | No | 120 seconds | Positive, finite backend timeout. |
| `--json` | No | JSON output | Accepted explicitly. JSON is always used. |
| `--source-root` | No | Root and existing `src/` | Python source directory inside the target. Repeat for multiple directories. |
| `--python-venv` | No | Target's `.venv`, if present | Python virtual environment whose `site-packages` the backend reads. |
| `--tsconfig` | No | Automatic discovery | TypeScript configuration to search. Repeat for multiple configurations. |

When a Python import names the moved symbol together with other names, the import
is split. A comment on a name's own line stays with that name. A comment for the
whole statement, after the opening parenthesis or after the end of the statement
(including the trailing comment of a one-line import, such as `# noqa` or
`# ruff: ignore[...]`), is copied to every statement of the split. An import
with a comment that belongs to neither is refused with `import_not_rewritable`.
A comment that a changed file loses is reported as a `COMMENT_REMOVED` warning.
A Python source below a directory without `__init__.py` is refused with
`source_not_in_package`; `details.import_root` names the directory to pass with
`--source-root` when the project imports modules there by names relative to it.

### rename-symbol

Preview renaming a symbol and updating references the language engine resolves.

| Option | Required | Default | Meaning |
| --- | --- | --- | --- |
| `--root` | Yes | None | Target directory. |
| `--file` | Yes | None | File in which to locate the symbol. |
| `--symbol` | Yes | None | Current symbol name. |
| `--to` | Yes | None | New symbol name. |
| `--language` | No | Inferred | Select `python` or `typescript` if inference cannot determine the language. |
| `--timeout` | No | 120 seconds | Positive, finite backend timeout. |
| `--json` | No | JSON output | Accepted explicitly. JSON is always used. |
| `--source-root` | No | Root and existing `src/` | Python source directory inside the target. Repeat for multiple directories. |
| `--python-venv` | No | Target's `.venv`, if present | Python virtual environment whose `site-packages` the backend reads. |
| `--tsconfig` | No | Automatic discovery | TypeScript configuration to search. Repeat for multiple configurations. |

### apply

Apply a saved plan after rechecking paths and file contents. Review the preview
diff and warnings before using this command.

| Option | Required | Default | Meaning |
| --- | --- | --- | --- |
| `--root` | Yes | None | Same target directory as the preview. |
| `--plan` | Yes | None | Saved `plan_id` returned by the preview. |
| `--json` | No | JSON output | Accepted explicitly. JSON is always used. |

A successful result contains `plan_id`, `status` (`applied`), the path lists
`edited`, `created`, and `deleted`, `moved` entries with `from` and `to`,
and the `directories_created` and `directories_removed` lists.

### install-skill

Install the bundled Agent Skill. The tool creates the `semantic-refactoring`
subdirectory under the chosen destination.

| Option | Required | Default | Meaning |
| --- | --- | --- | --- |
| `--target` | No | `~/.agents/skills` | Parent directory for the Skill. |
| `--dry-run` | No | Off | Report proposed changes and conflicts without writing the Skill. |
| `--force` | No | Off | Back up conflicting files in external state and replace them. |
| `--json` | No | JSON output | Accepted explicitly. JSON is always used. |

The result contains:

| Key | Meaning |
| --- | --- |
| `target` | Destination path for the Skill directory. |
| `version` | Version of the bundled Skill. |
| `previous_version` | Previously recorded version, or null. |
| `dry_run` | Whether this was a dry run. |
| `changed` | Whether the installer found changes to make. |
| `requires_force` | Whether there are conflicts that require `--force`. |
| `files` | Path lists named `created`, `updated`, `unchanged`, `deleted`, `conflicts`, and `preserved`. |
| `backup_dir` | Backup path, or null when no backup was made. |
| `warnings` | Warning objects with `code`, `message`, and `path`. |

## Output envelope

Commands emit one JSON envelope on stdout. Help prints usage text.

| Key | Meaning |
| --- | --- |
| `schema` | `sem-refactor.cli/v1`. |
| `command` | Recognized subcommand, or null. |
| `ok` | Whether the command completed without a CLI error. |
| `result` | Command-specific result on success, or null on failure. |
| `error` | Null on success, otherwise an object with `code`, `message`, `hint` (possibly null), and `details`. |

## Preview summary

These keys appear in `result` for a successful preview.

| Key | Meaning |
| --- | --- |
| `plan_id` | Identifier to pass to `apply --plan`. |
| `operation` | Requested refactoring command. |
| `language` | Engine language, `python` or `typescript`. |
| `files_changed` | Count of edit entries. |
| `files_moved` | Count of move entries. |
| `files_created` | Count of create entries. |
| `files_deleted` | Count of delete entries. |
| `warnings` | Displayed warnings. Each has `code` and `message`, with `path` and `line` when available. |
| `warnings_truncated` | Count of additional warnings omitted from the summary. |
| `diff_path` | Path to the unified diff in external state. |

## Doctor diagnostics

The command returns `result.checks`. The envelope can have `ok: true` while an
individual check reports an error.

| Key | Meaning |
| --- | --- |
| `id` | Diagnostic identifier. |
| `language` | Language checked, or null for a common check. |
| `status` | `ok`, `warning`, or `error`. |
| `message` | Diagnostic text. |
| `hint` | Suggested action, or null. |

## Error codes

A successful command exits with code 0.

| Code | Exit | Meaning |
| --- | --- | --- |
| `INTERNAL_ERROR` | 1 | Unexpected CLI error. |
| `INVALID_ARGUMENT` | 2 | Missing, invalid, or incompatible arguments. |
| `LANGUAGE_AMBIGUOUS` | 2 | The CLI could not select the language. Pass `--language`. |
| `PLAN_NOT_FOUND` | 2 | No saved plan for this ID in the selected state directory. |
| `SYMBOL_NOT_FOUND` | 3 | The source did not contain a matching symbol. |
| `SYMBOL_AMBIGUOUS` | 3 | More than one declaration matched. |
| `DESTINATION_EXISTS` | 3 | The destination path or declaration is already occupied. |
| `NAME_CONFLICT` | 3 | The new name would conflict with an existing name. |
| `MOVE_BREAKS_BARREL` | 3 | A TypeScript symbol move introduces a type error in a remaining reference. Details identify the file, line, diagnostic code and text, and tsconfig. |
| `UNSUPPORTED_SYNTAX` | 3 | Source syntax is unsupported by the engine. |
| `UNSUPPORTED_TARGET` | 3 | The engine cannot safely perform this operation on the target. |
| `INVALID_REQUEST` | 3 | The backend rejected the requested inputs. |
| `PLAN_STALE` | 3 | The target no longer matches the saved plan. Preview again. |
| `PLAN_CONFLICT` | 3 | Proposed changes conflict, for example across TypeScript contexts. |
| `PLAN_ALREADY_APPLIED` | 3 | The saved plan has already been applied. |
| `PATH_OUTSIDE_ROOT` | 3 | A path would leave the target boundary or is unsuitable for boundary validation. |
| `PATH_IS_SYMLINK` | 3 | A path that the operation needs to access crosses a symlink. |
| `STATE_DIR_INSIDE_TARGET` | 3 | The state directory overlaps the protected target boundary. |
| `APPLY_LOCKED` | 3 | The advisory apply lock could not be obtained. |
| `SKILL_CONFLICT` | 3 | Skill files conflict with the bundle. Review changes with `--dry-run`. |
| `SKILL_TARGET_UNSAFE` | 3 | The Skill target or an entry in it cannot be replaced safely. |
| `UNSUPPORTED_ENGINE` | 4 | The engine or its version cannot serve the requested operation. |
| `ENGINE_ERROR` | 4 | The engine failed while processing the request. |
| `BACKEND_RACE` | 4 | Target files changed during preview. Run the preview again. |
| `BACKEND_START_FAILED` | 4 | The backend process could not start. Use `doctor` for diagnostics. |
| `BACKEND_TIMEOUT` | 4 | The backend exceeded the CLI deadline. |
| `BACKEND_PROTOCOL_ERROR` | 4 | The backend returned an invalid response or plan. |
| `STATE_DIR_UNWRITABLE` | 4 | The CLI could not read or write required external state. |
| `APPLY_FAILED_ROLLED_BACK` | 5 | Apply failed and completed changes were rolled back. |
| `APPLY_FAILED_PARTIAL` | 6 | Some changes could not be rolled back. Inspect `error.details` and Git status before proceeding. |
| `BACKUP_CORRUPT` | 6 | A backup needed for rollback could not be read or verified. Rollback stopped before making any further changes. Inspect `error.details.backup_dir`, `error.details.unrestored`, and Git status. |

## Error hints by reason

For a `move-file` error whose `error.details.reason` is listed below, `error.hint` gives the next step for that reason; for other reasons and other commands it is the general hint for the code. The code, exit status, and details do not change. `move-file` never creates `__init__.py` to make one of these moves possible.

| Reason | Meaning |
| --- | --- |
| `namespace_package` | The source directory has no `__init__.py`. Add one if it should be a regular package. |
| `destination_not_in_package` | A directory on the destination path has no `__init__.py`, or the destination is the top level of a source folder. |
| `source_not_in_package` | A directory above the source has no `__init__.py`. |
| `source_folder_is_package` | The source folder itself contains `__init__.py`. Pass the directory above with `--source-root`. |
| `destination_inside_source` | A package cannot move into itself. Move it in two steps through a free sibling path. |
| `intermediate_exists` | Both one-step intermediate paths exist. Move in two steps through a free path. |
| `outside_source_folders` | The path is outside the Python source folders. Pass `--source-root`. |
| `source_folder` | A source folder cannot move. Move the packages or modules inside it. |
| `init_module` | Move the package directory instead of `__init__.py`. |
| `not_a_module` | The source is not a `.py` module or a package directory with `__init__.py`. |
| `not_a_module_path` | The destination is not a valid module or package path. |
| `not_in_listing` | The source is excluded from the files sem-refactor reads. |
| `import_not_rewritten` | The engine left an import pointing at the old module. |
| `relative_import_not_rewritten` | The engine left a relative import that would resolve differently. |

For a Python `move-symbol` error, each reason below also has its own `error.hint`.

| Reason | Meaning |
| --- | --- |
| `engine_cannot_parse` | Rope cannot parse the files in `details.files` (`path`, `line`, `column`, `message`, in path order; `details.path`, `line`, and `column` repeat the first). Each position is where Rope's scan stopped, usually just after the construct it cannot read. This reason applies to `rename-symbol`, `move-symbol`, and `move-file`. Rewrite those spots so Rope can read them, or make the change by hand. |
| `source_not_in_package` | A directory between the source folder and the source module has no `__init__.py`, so its import name depends on how the code runs (pytest's rootdir and import mode, `sys.path`). `details.import_root` is the nearest such directory. If the code imports modules there by names relative to it, as pytest's default prepend mode does for test files, pass it with `--source-root` in addition to the existing source roots. Otherwise add `__init__.py`. |
| `destination_not_in_package` | A directory between the source folder and the destination has no `__init__.py`. Add one, or choose a destination inside a package. |
| `class_attribute_not_supported` | `--symbol` names a class attribute or member (`Class.attr`, or a bare name bound only inside a class). `details.classes` names the owning classes. `move-symbol` moves only top-level symbols; move class attributes by hand. |

## Warnings

Review each warning before applying a preview. Warnings do not prevent application.

| Code | Meaning |
| --- | --- |
| `LEFTOVER_REFERENCE` | The post-preview text scan found an old name or path. For dotted names, each dot also matches `[.]` or a dot preceded by one or more backslashes, such as `\.`. Check the reported location. |
| `LEFTOVER_SCAN_UNAVAILABLE` | The leftover text scan could not run. Search the target manually. |
| `IMPORT_REMOVED` | Rope removed an import while moving a Python symbol. Review the diff. |
| `COMMENT_REMOVED` | A comment of a file that a Python `move-file` or `move-symbol` changed is missing after the change, for example with an import that Rope rebuilt or that was removed. `line` is its line in the original file. Restore it by hand if you need it. |
| `UNSURE_REFERENCE` | Rope left a Python reference it could not resolve with certainty. |
| `IGNORED_FILES_NOT_MOVED` | A Python directory move leaves ignored files behind. |
| `EMPTY_DIRECTORY_NOT_MOVED` | A TypeScript directory move leaves an empty directory behind. |
| `TSCONFIG_NOT_SEARCHED` | A discovered TypeScript configuration was excluded by the explicit selection. |
| `TSCONFIG_NOT_UPDATED` | Review the TypeScript configuration for file membership after a move. |
| `BARREL_NOT_VERIFIED` | TypeScript could not verify remaining references in the reported file. |
| `SKILL_OLD_COPY_LEFT` | The Skill was installed but cleanup of the previous copy failed. |
| `SKILL_RECORD_INVALID` | The installer could not use the existing Skill record. |

## State directory

The CLI chooses its state directory in this order.

1. `SEM_REFACTOR_STATE_DIR` when set to a nonempty path.
2. `$XDG_STATE_HOME/sem-refactor/` when `XDG_STATE_HOME` is an absolute path.
3. `~/.local/state/sem-refactor/`, using `HOME` or the user's home directory.

Keep the directory outside the target and its Git worktree. The CLI rejects
state inside either with `STATE_DIR_INSIDE_TARGET`. Preview plans and their
diffs live under `plans/<plan_id>/`. Use the same state directory for preview and
apply. Apply backups live under `plans/<plan_id>/backup/<timestamp>-<suffix>/`.
Each backup's `manifest.json` lists the original `path`, permissions in `mode`,
the expected `sha256`, the `size` in bytes, and the relative backup `file`
(for example, `files/0`).

Each backend invocation uses `tmp/<timestamp>-<suffix>/` as its working
directory and temporary directory (`TMPDIR`). The CLI removes it when the
invocation ends.

The Skill installer also uses external state for conflict backups and
rejects state that overlaps the Skill destination when using `--force`.
