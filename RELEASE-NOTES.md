# Release notes

The newest changes are first.

## 2026-12-30
### Fixed
- `install.ps1` of an organization playbook no longer replaces your own part of the global `CLAUDE.md`, or a command
  file that you changed. It updates only its own block. `-ReplaceBase` installs the playbook's copies over them.

## 2026-12-27
### Added
- [Optional setups](decisions/optional-setups.md): a suggestion for a shared location for installers, if you develop on
  more than one device.
- In the same document: options for CI on your own machines, as an alternative to GitHub Actions.
- An example build rule at the end of `home/CLAUDE.md`. It is in a comment, thus Claude Code does not read it until you
  move it out.

You do not have to do anything. No script or check needs these items.
