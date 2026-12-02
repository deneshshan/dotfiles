# tmux: session helpers. Active when tmux is installed.

if command -v tmux &>/dev/null; then

  _tattach() {
    if [[ -n $TMUX ]]; then
      tmux switch-client -t "=$1"
    else
      tmux attach -t "=$1"
    fi
  }

  # tn: new tmux session codeN (next free N) rooted at $PWD with claude / nvim /
  # terms windows, plus a tcN alias to get back to it.
  tn() {
    local n=1
    while tmux has-session -t "=code$n" 2>/dev/null; do (( n++ )); done

    tmux new-session -d -s "code$n" -c "$PWD" -n claude
    tmux new-window  -t "=code$n:" -c "$PWD" -n nvim
    tmux new-window  -t "=code$n:" -c "$PWD" -n terms

    alias tc$n="_tattach code$n"
    _tattach "code$n"
  }

  # Aliases only live in the shell that defined them, so new shells pick up
  # tcN for every codeN session already running.
  for session in ${(f)"$(tmux list-sessions -F '#S' 2>/dev/null)"}; do
    [[ $session == code<-> ]] && alias tc${session#code}="_tattach $session"
  done
  unset session

  alias ts="tmux attach -t server"
  alias ts2="tmux attach -t server2"
  alias tw="tmux attach -t wiki"

fi
