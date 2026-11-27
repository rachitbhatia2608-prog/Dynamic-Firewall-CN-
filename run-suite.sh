#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
sudo -v
mkdir -p results

# Never silently benchmark against a manually started controller. Only stop
# controller processes launched from this project's own virtual environment.
project_controller="$PWD/.venv/bin/osken-manager"
mapfile -t stale_pids < <(pgrep -f "${project_controller}.*controller.py" || true)
if ((${#stale_pids[@]})); then
  echo "Stopping stale controller process(es) from this project: ${stale_pids[*]}"
  kill "${stale_pids[@]}" 2>/dev/null || true
  for _ in {1..30}; do
    alive=()
    for pid in "${stale_pids[@]}"; do kill -0 "$pid" 2>/dev/null && alive+=("$pid"); done
(("${#alive[@]}" == 0)) && break
    sleep .2
  done
fi

if ss -ltnH 'sport = :6653' | grep -q .; then
  echo "ERROR: TCP port 6653 is still occupied. Stop the process shown below, then rerun:" >&2
  sudo ss -ltnp 'sport = :6653' >&2 || true
  exit 1
fi

suite="$(date +%Y%m%d-%H%M%S)"
controller_pid=''
cleanup() {
  if [[ -n "$controller_pid" ]]; then
    kill "$controller_pid" 2>/dev/null || true
    wait "$controller_pid" 2>/dev/null || true
  fi
}
trap cleanup EXIT INT TERM

run() {
  local mode="$1" action="$2" tag="$3"
  local log="results/$tag-controller.log"
  local local_events="results/$tag-controller.jsonl"
  rm -f "$local_events"
  FW_LOCAL_LOG="$PWD/$local_events" ./run-controller.sh "$mode" > "$log" 2>&1 &
  controller_pid=$!

  # Wait for the listener, not just a live shell/launcher process.
  local ready=0
  for _ in {1..100}; do
    if ! kill -0 "$controller_pid" 2>/dev/null; then
      echo "ERROR: controller exited during startup ($mode). Log:" >&2
      cat "$log" >&2
      exit 1
    fi
    if ss -ltnH 'sport = :6653' | grep -q .; then ready=1; break; fi
    sleep .1
  done
  if [[ "$ready" != 1 ]]; then
    echo "ERROR: controller did not listen on port 6653 ($mode). Log:" >&2
    cat "$log" >&2
    exit 1
  fi

  sudo env FW_LOCAL_LOG="$PWD/$local_events" python3 topology.py --action "$action" --mode "$mode" --tag "$tag"
  cleanup
  controller_pid=''
  # Ensure the port is released before the next mode starts.
  for _ in {1..30}; do
    ss -ltnH 'sport = :6653' | grep -q . || break
    sleep .1
  done
  if ss -ltnH 'sport = :6653' | grep -q .; then
    echo "ERROR: controller port 6653 did not close after cleanup." >&2
    sudo ss -ltnp 'sport = :6653' >&2 || true
    exit 1
  fi
}
run firewall demo "$suite-demo"
for round in 1 2 3; do
  if [[ "$round" == 2 ]]; then modes='firewall baseline'; else modes='baseline firewall'; fi
  for mode in $modes; do run "$mode" bench "$suite-$round-$mode"; done
done
python3 summarize.py --prefix "$suite"
echo "Suite completed: $suite (raw measurements under results/)"
