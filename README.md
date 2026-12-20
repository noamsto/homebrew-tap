# homebrew-tap

Homebrew tap: tmux with tmux-og's FriBidi bidi layout and patches.

## tmux-bidi

```sh
brew install noamsto/tap/tmux-bidi
```

Builds the same tmux as [noamsto/tmux-og](https://github.com/noamsto/tmux-og):
upstream tmux at the commit tmux-og pins, plus tmux-og's patches, with FriBidi
so Hebrew and Arabic in tmux panes display right-to-left. For macOS machines
that can't use Nix. It conflicts with the `tmux` formula.

A terminal without its own bidi support (stock kitty, Ghostty, iTerm2) needs
this in `~/.tmux.conf`:

```tmux
set -as terminal-features '*:bidi'
set -g bidi-layout on
```

Outside tmux there is no bidi: only text inside tmux panes is laid out.

### Updates

`.github/workflows/sync-tmux-og.yml` runs daily (and on demand). It runs
`scripts/sync-formula.sh`, which reads tmux-og `main` and rewrites the formula
when the pinned upstream tmux rev, the `mkTmux` patch list, a patch's content
or the tmux version string changed. It then opens or updates a PR from the
`sync/tmux-og` branch. Merge it and `brew upgrade tmux-bidi` picks it up.

`scripts/sync-formula.sh --check` exits non-zero if the formula has drifted.

Repo setup: enable Settings → Actions → General → "Allow GitHub Actions to
create and approve pull requests". PRs opened with `GITHUB_TOKEN` don't
trigger other workflows, so close and reopen the sync PR to run CI on it.

### CI

`brew (macos-15)` builds from source, runs `brew test` and
`brew audit --strict`. `--new` is skipped: its notability checks (stars,
forks, age) only apply to homebrew-core submissions.
