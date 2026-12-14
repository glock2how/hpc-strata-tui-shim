#!/bin/bash
# strata TUI против ruby-адаптера на HPC (:9932). Ключ из ~/strata/apikey-q4.txt.
# ./strata/tui.sh            -> интерактивный monitor
# ./strata/tui.sh status     -> статус; ./strata/tui.sh monitor --once -> один снимок
[ $# -eq 0 ] && set -- monitor
exec env STRATA_API_KEY="$(cat ~/strata/apikey-q4.txt)" ~/.local/share/strata/terminal/current/bin/strata "$@" --url http://127.0.0.1:9932
