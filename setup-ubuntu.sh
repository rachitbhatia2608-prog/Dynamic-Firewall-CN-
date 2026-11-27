#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
. /etc/os-release

if [[ "$ID" != ubuntu || ( "$VERSION_ID" != 22.04 && "$VERSION_ID" != 26.04 ) ]]; then
  echo "Supported targets: Ubuntu 22.04 LTS or Ubuntu 26.04 LTS (ARM64/x86_64). Detected: ${PRETTY_NAME:-unknown}." >&2
  exit 1
fi

sudo apt-get update
sudo apt-get install -y mininet openvswitch-switch python3-venv python3-pip tcpdump curl ca-certificates
sudo systemctl enable --now openvswitch-switch

if [[ "$VERSION_ID" == 22.04 ]]; then
  # Reproduce the original, pinned Python 3.10 environment.
  python3 -m venv .venv
else
  # Ubuntu 26.04 ships a newer system Python. Keep the controller on Python 3.10
  # so the project's tested OS-Ken/Eventlet dependency set remains isolated.
  if ! command -v uv >/dev/null 2>&1 && [[ ! -x "$HOME/.local/bin/uv" ]]; then
    echo "Installing uv so we can provision Python 3.10 without replacing Ubuntu's system Python..."
    curl -LsSf https://astral.sh/uv/install.sh | sh
  fi
  UV_BIN="$(command -v uv || true)"
  if [[ -z "$UV_BIN" ]]; then UV_BIN="$HOME/.local/bin/uv"; fi
  "$UV_BIN" python install 3.10
  "$UV_BIN" venv --python 3.10 .venv
fi

.venv/bin/python -m pip install 'pip==24.0' 'setuptools==69.5.1' 'wheel==0.43.0'
.venv/bin/python -m pip install -r requirements-controller.txt -c constraints-controller.txt
.venv/bin/python -m pip check
EVENTLET_NO_GREENDNS=yes .venv/bin/osken-manager --version
.venv/bin/python -m pip freeze > results/controller-environment.txt
sudo mn --switch ovsbr --test pingall
python3 -m unittest discover -s tests -v
.venv/bin/python tests/controller_smoke.py

echo "Setup checks passed. Next: ./run-controller.sh firewall, then in another terminal: sudo python3 topology.py --action demo --tag first-acceptance"
