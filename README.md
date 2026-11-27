# Dynamic Firewall with Security Event Logger

A small, readable, three-member Computer Networks project for **Monday, October 26, 2026**.

**Start here:** complete steps 1–4 below, then use `DEMO_AND_VIVA.md`. This is an implementation with local tests, not a claim that Mininet has already been tested on your VM.

## Compatibility fix update (October 2026)

`run-suite.sh` now checks that the controller listener actually starts, clears stale
controller processes launched from this project's virtual environment, waits for the
port to be released between modes, and passes an absolute controller event-log path.
`topology.py` now verifies the controller's `SWITCH_READY` event reports the requested
mode before starting services or benchmarks. This makes a stale firewall controller
fail early with a useful message instead of silently breaking the baseline benchmark.

After extracting the ZIP on Ubuntu, run `chmod +x run-controller.sh run-suite.sh setup-ubuntu.sh`.
The full Mininet/Open vSwitch suite still needs to be run inside the target Ubuntu VM;
the local socket/policy unit tests do not replace that VM integration test.

## Requirement status

The referenced conversation was retrieved, but the project spreadsheet, grading rubric, and Ubuntu installation PDF were **not available in this workspace or in the retrieved attachments**. This implementation follows the user's explicit requirements. Exact rubric mapping and any prescribed topology/controller/version remain pending those files. No grading weights or PDF instructions have been invented.

| Requested feature | Implementation / evidence |
|---|---|
| Python TCP multi-client/server | `server.py`, `client.py`; concurrent threads; newline framing; eight-client local integration test |
| Central socket-based security logger | `logger_server.py`, `events.py`; JSONL, timestamps, unique IDs, persistence acknowledgement |
| Mininet + Open vSwitch + SDN | `topology.py`, `controller.py`; OpenFlow 1.3; fixed four-host topology |
| Source/destination/TCP-port classification | `policy.py`; explicit source/destination/port rules and switch ingress-port validation |
| Dynamic allow, deny/drop rules | Controller installs bidirectional per-connection allow flows and exact-connection drop flows |
| Repeated attempts, temporary block, recovery | Three distinct unauthorized SYN connections within 10 seconds → 10-second source block |
| Blocking/recovery measurements | Barrier confirmation, switch flow-expiry event/counters, client recovery probes |
| Baseline vs firewall | Same controller/topology/services; baseline bypasses TCP policy; three alternating rounds, 30 samples each |
| Setup, demo, documentation, teamwork | Setup/run scripts, this README, `DEMO_AND_VIVA.md`, tests and validation record |

## Architecture and policy

```text
h1 10.0.0.1 (client) ---- port 1 ┐
h2 10.0.0.2 (client) ---- port 2 ├── s1 / Open vSwitch ── OpenFlow 1.3 ── controller
h3 10.0.0.3 (server) ---- port 3 ┤                                      root namespace
h4 10.0.0.4 (logger) ---- port 4 ┘                                      127.0.0.1:6653
        │
        └── h4 second interface 192.168.100.2/30 ── mgmt 192.168.100.1/30
                  Dedicated controller-to-logger management connection
```

The controller runs outside host namespaces. A separate management link solves a common integration problem: a root-namespace controller cannot automatically reach a Mininet host's private address. The application sends logs to `10.0.0.4:7000`; the controller sends to `192.168.100.2:7000`. Both reach the same logger process on h4. The management node is excluded from Mininet's host list so `pingall` checks the four data hosts.

- h1 and h2 → h3 TCP **5000**: allowed.
- h3 → h4 TCP **7000**: allowed for application logging.
- Replies: exact reverse connection rules installed with each allow rule.
- Other TCP connections: denied by **silent drop**, not TCP reset/reject.
- h3 TCP **9999** has a working echo listener solely to prove denied traffic would otherwise succeed.
- ARP and ICMP are permitted for address resolution and diagnostic `pingall`; this is a TCP firewall lab.
- IPv6, UDP and other unsupported traffic are dropped. Fragmented IPv4 packets reaching the controller are rejected. This is not a general fragment-reassembly firewall.
- Source IPv4 addresses must match the known switch ingress port. ARP is not authenticated.

Three distinct denied initial SYN 4-tuples from a source in a rolling 10-second window cause a source IPv4 drop rule. SYN retransmissions with the same tuple are counted once. It is a connection-attempt heuristic, not a perfect count of user actions or a SYN-flood detector. Rule priority 300 overrides pre-existing allows (100), denies (200), and ICMP rules (50). The switch expires the block after 10 seconds using `hard_timeout`; traffic cannot prolong it. A `FlowRemoved` event records recovery. The controller also expires its decision state by monotonic time as a fallback.

## 1. Prepare Ubuntu

Use a dedicated **Ubuntu 22.04 LTS or Ubuntu 26.04 LTS VM**, ideally 2 CPU cores and 4 GB RAM. On an ARM Mac use an ARM64 Ubuntu VM; do not assume an x86 VM image will boot natively. On Ubuntu 26.04, the setup script uses `uv` to provision an isolated Python 3.10 for the pinned controller stack, leaving the system Python untouched. Copy this entire folder into the VM, then open a terminal inside it.

```bash
bash setup-ubuntu.sh
```

This installs Mininet/Open vSwitch and creates `.venv` only for the controller. It checks package consistency, controller launcher availability, a basic standalone-switch `pingall`, and local Python tests. It also runs a real-controller protocol smoke test and records the resolved controller environment in `results/controller-environment.txt`.

The controller stack remains pinned: OS-Ken 2.6.0, eventlet 0.33.3, and dnspython 2.3.0. Do not substitute latest OS-Ken: version 4.0 removed `osken-manager`. Controller dependency versions are pinned in `constraints-controller.txt`. Ubuntu 22.04 uses its Python 3.10; Ubuntu 26.04 provisions isolated Python 3.10 with `uv`. Ubuntu apt packages are not frozen. Keep the generated environment record with your submission. The Ubuntu 26.04 path is a compatibility attempt and must be validated on the target VM before claiming the demo works.

If a previous Mininet experiment crashed, clean up **only in this dedicated lab VM**:

```bash
sudo mn -c
```

This removes old Mininet interfaces and processes and can disrupt other Mininet experiments. Do not run two topologies at the same time. Reserve `192.168.100.0/30` for the management link; change both `topology.py` and `FW_LOGGER` if your VM already uses it.

## 2. Run the firewall and interactive lab

Terminal A, from the project folder:

```bash
./run-controller.sh firewall
```

Terminal B, from the same folder:

```bash
sudo python3 topology.py --action cli --tag first-demo
```

Expected: four hosts ping successfully, three services start, and you see `mininet>`. Services start automatically. A tag must be new; results are never silently overwritten.

At the **Mininet prompt**:

```text
h1 python3 client.py --count 5
h2 python3 client.py --count 5
h2 python3 client.py --port 9999 --timeout 0.5
h2 python3 client.py --port 9999 --timeout 0.5
h2 python3 client.py --port 9999 --timeout 0.5
h2 python3 client.py --timeout 0.5
h1 python3 client.py --count 5
sh ovs-ofctl -O OpenFlow13 dump-flows s1
```

The three forbidden connections should time out. Then h2's allowed port should also time out, while h1 still works. Flow output should include a priority-300 rule with `hard_timeout=10` and empty/drop actions. After 10 seconds from the third denied attempt:

```text
h2 python3 client.py --count 5
sh ovs-ofctl -O OpenFlow13 dump-flows s1
exit
```

h2 should work again and the priority-300 rule should be gone. Review `results/first-demo/security.jsonl` for `ALLOW`, `DENY`, `BLOCK_REQUEST`, `BLOCK_CONFIRMED`, and `RECOVER`. The third denied attempt produces `BLOCK_REQUEST` instead of another `DENY` event. Controller local copies are in `results/controller.jsonl`; `event_id` identifies duplicates across local and central files.

For separate component startup (without the automatic topology launcher), the commands used are:

```text
h4 python3 logger_server.py --output results/manual-security.jsonl &
h3 python3 server.py --logger-host 10.0.0.4 &
h3 python3 server.py --port 9999 --logger-host 10.0.0.4 &
h1 python3 client.py --host 10.0.0.3 --port 5000 --count 10
```

Do not start a second copy when `topology.py` has already started these services. Its cleanup terminates the processes it owns.

## 3. Run the automated acceptance demo

Start a fresh firewall controller in Terminal A, then in Terminal B:

```bash
sudo python3 topology.py --action demo --tag acceptance-1
```

The demo checks the forbidden listener locally, runs concurrent clients, tests allowed connections, makes three denied attempts, confirms the switch processed the block, checks h2 is blocked and h1 is unaffected, probes automatic recovery, and checks that port 9999 remains denied afterward. It fails on a refused connection rather than accepting that as proof of drop behavior.

Expected end message: `DEMO PASSED`. Output includes `demo.json`, `recovery.json`, centralized events and service logs. No prerecorded result stands in for a successful VM run.

## 4. Collect performance evidence

Stop any manually running controller and topology first. Then:

```bash
./run-suite.sh
```

The suite starts its own controller and topology for each run. It runs one acceptance demo plus three rounds of baseline/firewall benchmarks with alternating order. Each condition gets 30 measured samples per round (90 total). A sample is a fresh connection carrying 200 sequential 4096-byte messages. Warm-up is discarded. The suite usually needs a few minutes; VM speed matters.

Each run has raw `benchmark.jsonl`; the final timestamped `*-summary.md` compares per-round medians and percentage changes. It reports failures as failures; it does not manufacture a performance graph or expected numerical result.

For a shorter manual measurement, run `./run-controller.sh baseline` in Terminal A, then:

```bash
sudo python3 topology.py --action bench --mode baseline --tag quick-baseline --samples 10
```

Restart Terminal A in firewall mode and repeat with `--mode firewall --tag quick-firewall`. Generate a report with `python3 summarize.py --prefix quick`. The baseline still uses the same SDN controller and dynamic forwarding; only TCP access checks are bypassed. This isolates policy overhead better than changing the whole switching design.

### What each measurement means

| Measurement | Definition / limits |
|---|---|
| `connect_ms` | Client connect start to completed TCP handshake; captures initial flow setup |
| `first_echo_ms` | First application exchange; includes connection-event logging and logger fsync |
| `steady_median_ms`, `p95_echo_ms` | Within-connection echo latency; steady median excludes first exchange; p95 includes it |
| `application_mbps` | Request payload bits / echo-loop time; sequential request-response goodput, **not** line-rate link bandwidth |
| `barrier_ms` | Controller block decision to OpenFlow barrier reply; switch processed prior rules, not direct timestamp of first packet drop |
| `switch_duration_s` | Duration reported by switch on source-block removal |
| `dropped_packets` | Packet counter on temporary source-block rule, not all denied traffic |
| `observed_recovery_ms` | Block decision to first successful client recovery echo; includes probe timing, startup and scheduling |

Recovery probes have a 250 ms connect timeout and a 250 ms sleep plus process/VM overhead. The last failed probe and first successful probe are recorded, but a failed probe can overlap rule expiry: do not call this an exact expiry bound. All Mininet processes share the same kernel monotonic clock. Cross-machine monotonic timestamps cannot be compared this way.

Run under similar VM load. Keep raw data, report sample sizes and outliers, and show all three rounds. Small positive/negative differences can be noise; do not claim significance from medians alone. Allowed established traffic runs in the switch, so a dramatic sustained throughput penalty is not expected by design.

## Files and logs

- `policy.py`: allow-list, attempt window, block/recovery state.
- `controller.py`: packet parsing, ingress validation, OpenFlow rules and security events.
- `server.py`, `client.py`: threaded TCP echo application and measurement client.
- `logger_server.py`, `events.py`: central JSONL logging and acknowledgement protocol.
- `topology.py`: network, service lifecycle, acceptance demo and benchmarks.
- `tests/test_project.py`: dependency-free policy and real localhost socket tests.
- `tests/controller_smoke.py`: controller protocol smoke test; see validation record for execution status.
- `summarize.py`: reports only measured benchmark files.
- `DEMO_AND_VIVA.md`: presentation order, explanations and team split.

The controller queues network logging away from its packet handler and always appends a local event copy. Logger outage does not disable firewall decisions. The queue is bounded; there is no automatic replay. Application logger failures are printed as JSON with the original event to the service log. Do not claim exactly-once delivery: an acknowledgement lost after persistence can leave a locally reported failure even though the logger stored the event. Logs are lab evidence, not authenticated audit records; no TLS or log rotation is included.

## Troubleshooting

| Symptom | Check / fix |
|---|---|
| `No module named mininet` | Use `/usr/bin/python3` via `sudo python3 topology.py`, not controller `.venv` |
| `osken-manager` missing | Use the pinned requirements in the setup-created Python 3.10 venv; do not upgrade to OS-Ken 4.x |
| Eventlet/`GreenSocket`/DNS error | Use the setup-created Python 3.10 venv and `run-controller.sh`, which sets `EVENTLET_NO_GREENDNS=yes` |
| `Address already in use` | Stop the previous controller on 6653; do not launch the suite while it is running |
| Controller not connected | `sudo ovs-vsctl show`; check `tcp:127.0.0.1:6653`, `is_connected: true`, Terminal A errors |
| `pingall` fails | Ensure no previous block/topology remains; inspect controller startup; check `sudo systemctl status openvswitch-switch` |
| Root controller cannot log | `ping 192.168.100.2` while lab is running; verify management subnet has no conflict |
| h3 cannot log | Inspect h4 logger log, h3 server log and TCP 7000 allow rule |
| Timeout even after recovery | Check `RECOVER`, priority-300 flow expiry, h3 server still running and OpenFlow errors |
| Denied connect is refused | Service on 9999 is not running or baseline mode is selected; this is not proof of filtering |
| `FileExistsError` for tag | Choose a new tag; previous evidence is intentionally preserved |
| No events in central log | Inspect local controller JSONL and `LOGGER_UNAVAILABLE`; start logger before testing |
| Leftover interfaces after a crash | Stop controllers, then `sudo mn -c` in the dedicated lab VM |
| Benchmark mode mismatch | Restart controller with requested mode; test validates the mode from real events |

## Scope and limitations

Single switch, fixed IP/port mapping, IPv4/TCP only; no routing, NAT, TLS inspection, malicious-ARP defense or full TCP connection tracking. Bidirectional rules are a lightweight reply allowance and do not validate TCP state/sequence numbers. Existing allowed rules expire (idle 5 seconds, hard 30 seconds) and may be reinstalled. Controller restart clears switch rules and in-memory strike state; this is not HA. During controller loss, existing flows can persist until timeout and new flows fail closed. The source block filters outgoing IPv4 from the offending client; it is not bidirectional host quarantine. ARP still passes. A queue plus timeout protects responsiveness, not against an unbounded hostile flood. Run only on the isolated educational topology.

## Sources consulted

- [Mininet official installation](https://mininet.org/download/) and [walkthrough](https://mininet.org/walkthrough/).
- [OS-Ken 2.6.0 release/package](https://pypi.org/project/os-ken/2.6.0/).
- [OS-Ken release notes: removal of CLI tools in 4.0](https://docs.openstack.org/releasenotes/os-ken/2026.1.html).

These support setup choices; they do not replace the missing assignment documents.
