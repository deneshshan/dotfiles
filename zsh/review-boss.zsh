# review-boss (github.com/froogle/review-boss) — active when its launcher is
# installed (scripts/install.sh links ~/.local/bin/review-boss).
#
# The launcher runs whatever `node` is on PATH, and mise picks that from the
# current directory, so wawa-clinic's .node-version (22.16) would win there.
# review-boss needs >= 22.20, so the alias names the version explicitly. It
# runs mise from the review-boss checkout, which has no mise config, so a
# project's mise.toml (wawa-clinic's tools, .env and PATH) never applies.
# --host 127.0.0.1 because the server has no authentication; --port 4327
# because podium already listens on review-boss's default, 4317.
#
# `reviewboss` starts the server in the background, detached from the shell
# (backgrounded inside a subshell, so it never joins the job table and the
# cd stays out of your shell), logging to ~/.review-boss/server.log.
# `reviewboss-kill` sends SIGTERM to whatever listens on 4327, which the
# server handles by cancelling its agents and cleaning up before it exits.
# `reviewboss-killall` sends the same SIGTERM to every review-boss server,
# whatever port it was started on. It signals only the node child, not its
# tsx wrapper: tsx relays the signal, and a second SIGTERM makes the server
# exit at once, skipping that cleanup (server/main.ts).

if [[ -x "$HOME/.local/bin/review-boss" ]]; then
  export REVIEW_BOSS_ROOTS="$HOME/Documents/github:$HOME/Documents/work"
  alias reviewboss='(cd "$HOME/Documents/github/review-boss" && nohup mise exec node@22.22.2 -- "$HOME/.local/bin/review-boss" --host 127.0.0.1 --port 4327 >> "$HOME/.review-boss/server.log" 2>&1 &)'
  alias reviewboss-kill='lsof -tiTCP:4327 -sTCP:LISTEN | xargs kill'
  alias reviewboss-killall='pkill -f "review-boss/node_modules/tsx/dist/preflight\.cjs.*server/main\.ts" || echo "no review-boss servers running"'
else
  echo "\033[38;5;12mreview-boss is not installed\033[0m"
fi
