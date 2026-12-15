#!/bin/bash
# usage: offline_copy_live_driver.sh <udid> <hold-dir>      (started by `TIER=live ui_chain.sh`, stopped by the chain)
# Companion of PassYUITests/Live/OfflineCopyLiveTests: the test cannot stop the server, so it creates
# <hold-dir>/vw-stop.req or vw-start.req and waits for <name>.done. Also keeps `log stream` of the app's
# "PASSY-..." log lines running in $PASSY_OUT/app-log.txt (restarted when the simulator reboots).
# Only touches the Vaultwarden of this run (PID in $PASSY_OUT/vw.pid, port $VW_PORT, data in $PASSY_SCRATCH/vw-data).
source "$(dirname "$0")/env.sh"
U=$1; HOLD=$2; O=$PASSY_OUT; PORT=$VW_PORT
mkdir -p "$HOLD"
LOGPID=""
stop_log() { [ -n "$LOGPID" ] && kill "$LOGPID" 2>/dev/null; }
trap 'stop_log; exit 0' TERM INT EXIT

vw_stop() {
  local pid; pid=$(cat "$O/vw.pid" 2>/dev/null)
  [ -n "$pid" ] && kill "$pid" 2>/dev/null
  for _ in $(seq 1 30); do curl -s -o /dev/null "http://localhost:$PORT/alive" || { echo "$(date '+%F %T') driver: server $pid stopped" >> "$O/chain.log"; return 0; }; sleep 1; done
  return 1
}
vw_start() {
  curl -s -o /dev/null "http://localhost:$PORT/alive" && return 0
  DATA_FOLDER=$PASSY_SCRATCH/vw-data ROCKET_PORT=$PORT LOGIN_RATELIMIT_SECONDS=1 LOGIN_RATELIMIT_MAX_BURST=1000 DOMAIN=http://localhost:$PORT \
    SIGNUPS_ALLOWED=true WEB_VAULT_ENABLED=false EXPERIMENTAL_CLIENT_FEATURE_FLAGS=pm-32009-new-item-types \
    nohup "$VW_BIN" >> "$O/vaultwarden.log" 2>&1 &
  echo $! > "$O/vw.pid"
  for _ in $(seq 1 30); do curl -s -o /dev/null "http://localhost:$PORT/alive" && { echo "$(date '+%F %T') driver: server started (pid $(cat "$O/vw.pid"))" >> "$O/chain.log"; return 0; }; sleep 1; done
  return 1
}

while true; do
  if [ -z "$LOGPID" ] || ! kill -0 "$LOGPID" 2>/dev/null; then
    if xcrun simctl list devices | grep -F "$U" | grep -q Booted; then
      xcrun simctl spawn "$U" log stream --style compact --predicate 'eventMessage CONTAINS "PASSY-"' >> "$O/app-log.txt" 2>&1 &
      LOGPID=$!
    fi
  fi
  for name in vw-stop vw-start; do
    if [ -f "$HOLD/$name.req" ]; then
      rm -f "$HOLD/$name.req"
      case $name in vw-stop) vw_stop ;; vw-start) vw_start ;; esac && touch "$HOLD/$name.done"
    fi
  done
  sleep 0.5
done
