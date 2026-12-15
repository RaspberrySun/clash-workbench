#!/usr/bin/env python3
"""Start the packaged application with a clean profile on a disposable macOS runner."""
import os
from pathlib import Path
import socket
import subprocess
import sys
import tempfile
import time


def receive(stream, count):
    data = bytearray()
    while len(data) < count:
        block = stream.recv(count - len(data))
        if not block:
            raise ConnectionError("Short read on local test connection")
        data.extend(block)
    return bytes(data)


def verify_forwarding(proxy):
    # The only target is an ephemeral socket owned by this test on loopback.
    with socket.socket() as target:
        target.bind(("127.0.0.1", 0))
        target.listen(1)
        target.settimeout(3)
        port = target.getsockname()[1]
        proxy.sendall(bytes([5, 1, 0, 1, 127, 0, 0, 1]) + port.to_bytes(2, "big"))
        reply = receive(proxy, 4)
        if reply[:3] != bytes([5, 0, 0]):
            raise ConnectionError(f"SOCKS5 CONNECT failed with status {reply[1]}")
        address_size = {1: 4, 4: 16}.get(reply[3])
        if reply[3] == 3:
            address_size = receive(proxy, 1)[0]
        if not address_size:
            raise ConnectionError("Unexpected SOCKS5 address type")
        receive(proxy, address_size + 2)
        peer, _ = target.accept()
        with peer:
            peer.settimeout(3)
            outbound, inbound = os.urandom(32), os.urandom(32)
            proxy.sendall(outbound)
            assert receive(peer, len(outbound)) == outbound
            peer.sendall(inbound)
            assert receive(proxy, len(inbound)) == inbound


def exercise(binary, upgraded=False):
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
        if upgraded:
            # Generated profiles survive a clean exit. No helper or DNS journal
            # is present; the app must prove core absence and still forward.
            (profile/".enhanced_config.previous.yaml").write_text(config)
        env = dict(os.environ, HOME=tmp, CFFIXED_USER_HOME=tmp)
        with (home/"output.log").open("wb") as logs:
            child = subprocess.Popen([binary], cwd=home, env=env, stdout=logs, stderr=subprocess.STDOUT)
            try:
                deadline = time.monotonic() + 60
                last_error = None
                while time.monotonic() < deadline:
                    if child.poll() is not None:
                        break
                    try:
                        with socket.create_connection(("127.0.0.1",port),timeout=1) as s:
                            s.sendall(bytes([5,1,0]))
                            if receive(s, 2) == bytes([5,0]):
                                time.sleep(2)
                                with socket.create_connection(("127.0.0.1",port),timeout=2) as second:
                                    second.sendall(bytes([5,1,0]))
                                    if receive(second, 2) == bytes([5,0]) and child.poll() is None:
                                        verify_forwarding(second)
                                        assert child.poll() is None
                                        assert not helper.exists()
                                        logs.flush()
                                        for entry in [home/"output.log", *home.glob("Library/Logs/ClashWorkbench/*.log")]:
                                            assert "[Workbench] helper installer requested" not in entry.read_text(errors="ignore"), "Unexpected installer at launch"
                                        assert before == subprocess.check_output(["scutil", "--proxy"])
                                        print("PASS packaged Workbench: two SOCKS5 handshakes and bidirectional TCP forwarding without a helper or another app. System proxy unchanged.")
                                        return
                    except OSError as error:
                        last_error = error
                    time.sleep(0.5)
                logs.flush()
                for log in [home/"output.log", *home.glob("Library/Logs/ClashWorkbench/*.log")]:
                    lines=log.read_text(errors="ignore").splitlines()
                    print("\n".join(line[:240] for line in lines[-22:] if "secret" not in line.lower()))
                raise RuntimeError(f"Embedded proxy unavailable (exit {child.poll()}, last error {last_error})")
            finally:
                if child.poll() is None:
                    child.terminate()
                    try:
                        child.wait(timeout=5)
                    except subprocess.TimeoutExpired:
                        child.kill()
                        child.wait()

if __name__ == "__main__":
    binary = Path(sys.argv[1]).resolve()/"Contents/MacOS/ClashWorkbench"
    exercise(binary)
    exercise(binary, upgraded=True)
