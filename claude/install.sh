#!/usr/bin/env bash
# Symlink these Claude Code skills, agents and status line scripts into ~/.claude.
# Safe to re-run: anything already in ~/.claude that isn't a link to this repo is left alone.
#   claude/install.sh            link everything
#   claude/install.sh --dry-run  show what would happen
set -euo pipefail

repo="$(cd "$(dirname "$0")" && pwd)"
target="$HOME/.claude"
dry_run=false
[ "${1:-}" = "--dry-run" ] && dry_run=true

link() {
  local source="$1" dest="$2"

  if [ -L "$dest" ] && [ "$(readlink "$dest")" = "$source" ]; then
    echo "ok       $dest"
  elif [ -e "$dest" ] || [ -L "$dest" ]; then
    echo "skipped  $dest (already exists and points elsewhere; remove it to use this repo's copy)"
  elif $dry_run; then
    echo "would    $dest -> $source"
  else
    mkdir -p "$(dirname "$dest")"
    ln -s "$source" "$dest"
    echo "linked   $dest -> $source"
  fi
}

for skill in "$repo"/skills/*/; do
  link "${skill%/}" "$target/skills/$(basename "$skill")"
done

for agent in "$repo"/agents/*.md; do
  link "$agent" "$target/agents/$(basename "$agent")"
done

link "$repo/sl" "$target/bin/sl"
link "$repo/statusline.sh" "$target/statusline.sh"

cat <<'EOF'

To show the status line, ~/.claude/settings.json needs:
  "statusLine": { "type": "command", "command": "~/.claude/statusline.sh" }
EOF
