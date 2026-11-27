# Your next steps

1. Copy/unzip `dynamic-firewall` into your Ubuntu **22.04 or 26.04** VM (ARM64 is correct for Apple Silicon). Open a terminal inside the folder.
2. Run `bash setup-ubuntu.sh`. Stop at the first failure and share the error; don't continue blindly.
3. In Terminal A run `./run-controller.sh firewall`.
4. In Terminal B run `sudo python3 topology.py --action demo --tag first-acceptance`.
5. Look for `DEMO PASSED`. Share the terminal output if it fails. This is the first milestone.
6. Stop Terminal A with Ctrl+C. Run `./run-suite.sh` to collect actual demo/performance evidence.
7. Read `README.md` to understand the files and `DEMO_AND_VIVA.md` to rehearse with your teammates.

On Ubuntu 26.04, the setup script provisions an isolated Python 3.10 with uv so the controller dependencies do not use the system Python 3.14. This compatibility path still needs to be validated on your VM. The code has passed local socket/policy tests and a real-controller protocol smoke test, but Mininet/OVS must still be tested in Ubuntu. The original assignment spreadsheet, rubric and installation PDF need to be attached to the chat for exact requirements checking.
