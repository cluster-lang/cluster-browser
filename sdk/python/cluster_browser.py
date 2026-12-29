"""Minimal zero-dependency Python MCP client for cluster-browser."""
import json
import subprocess


class ClusterBrowserClient:
    def __init__(self, binary="cluster-browser", extra_args=None):
        cmd = [binary, "mcp"] + (extra_args or [])
        self._proc = subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        self._id = 0
        self.init_result = self._rpc("initialize", {})

    def _rpc(self, method, params=None):
        self._id += 1
        req = {"jsonrpc": "2.0", "id": self._id, "method": method, "params": params or {}}
        self._proc.stdin.write((json.dumps(req) + "\n").encode())
        self._proc.stdin.flush()
        return json.loads(self._proc.stdout.readline().decode())

    def call(self, name, **arguments):
        return self._rpc("tools/call", {"name": name, "arguments": arguments})

    def close(self):
        self._proc.terminate()
        self._proc.wait(timeout=3)
