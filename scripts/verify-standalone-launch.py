#!/usr/bin/env python3
"""Start the packaged application with a clean profile on a disposable macOS runner."""
import os
from pathlib import Path
import socket
import subprocess
import sys
import tempfile
import time

def exercise(binary):
    if os.environ.get("GITHUB_ACTIONS") != "true" or os.environ.get("RUNNER_ENVIRONMENT") != "github-hosted":
        raise SystemExit("This test only runs on a fresh GitHub-hosted macOS runner.")
    helper = Path("/Library/PrivilegedHelperTools/io.github.raspberrysun.clashworkbench.Helper")
    root = Path.home() / ".config"
    if any(p.exists() for p in [root/"clashwb", root/"clashfx", helper, Path("/Applications/ClashFX.app")]):
        raise SystemExit("Expected a clean runner")
    with tempfile.TemporaryDirectory() as tmp:
        home = Path(tmp)
        profile = home / ".config/clashwb"
        profile.mkdir(parents=True)
        before = subprocess.check_output(["scutil", "--proxy"])
        with socket.socket() as listener:
            listener.bind(("127.0.0.1", 0))
            port = listener.getsockname()[1]
        config = f"mixed-port: {port}\nallow-lan: false\nmode: rule\ndns:\n  enable: false\nrules:\n  - MATCH,DIRECT\n"
        (profile/"config.yaml").write_text(config)
        env = dict(os.environ, HOME=tmp, CFFIXED_USER_HOME=tmp)
        with (home/"output.log").open("wb") as logs:
            child = subprocess.Popen([binary], cwd=home, env=env, stdout=logs, stderr=subprocess.STDOUT)
            try:
                for _ in range(90):
                    if child.poll() is not None:
                        break
                    try:
                        with socket.create_connection(("127.0.0.1",port),timeout=1) as s:
                            s.sendall(bytes([5,1,0]))
                            if s.recv(2) == bytes([5,0]):
                                time.sleep(2)
                                with socket.create_connection(("127.0.0.1",port),timeout=2) as second:
                                    second.sendall(bytes([5,1,0]))
                                    if second.recv(2) == bytes([5,0]) and child.poll() is None:
                                        assert not helper.exists()
                                        assert before == subprocess.check_output(["scutil", "--proxy"])
                                        print("PASS packaged Workbench: local SOCKS5 ready twice without a helper or another app. System proxy unchanged.")
                                        return
                    except OSError:
                        pass
                    time.sleep(0.5)
                logs.flush()
                for log in [home/"output.log", *home.glob("Library/Logs/ClashWorkbench/*.log")]:
                    lines=log.read_text(errors="ignore").splitlines()
                    print("\n".join(line[:240] for line in lines[-22:] if "secret" not in line.lower()))
                raise RuntimeError(f"Embedded proxy unavailable (exit {child.poll()})")
            finally:
                if child.poll() is None:
                    child.terminate()
                    try:
                        child.wait(timeout=5)
                    except subprocess.TimeoutExpired:
                        child.kill()
                        child.wait()
exercise(Path(sys.argv[1]).resolve()/"Contents/MacOS/ClashWorkbench")
