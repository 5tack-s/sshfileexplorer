"""Loopback-only SSH fixture. Run with python3 -u test/mock_ssh.py."""
import asyncio
import tempfile
from pathlib import Path

import asyncssh


class Server(asyncssh.SSHServer):
    def password_auth_supported(self):
        return True

    def validate_password(self, username, password):
        return username == "tester" and password == "fixture"


async def shell(process):
    process.stdout.write("ready\n")
    process.exit(0)


async def main():
    with tempfile.TemporaryDirectory() as folder:
        root = Path(folder)
        (root / "a b").mkdir()
        (root / "a b" / "hello").write_text("Olá", encoding="utf8")
        (root / "edit.txt").write_bytes(b"\xef\xbb\xbfhello")
        (root / "binary").write_bytes(b"abc\x00")
        (root / "bad").write_bytes(b"\xff")
        (root / "large").write_bytes(b"x" * 2097153)
        (root / "sample.MP4").write_bytes(bytes(range(256)) * 4096)
        async with asyncssh.listen(
            "127.0.0.1", 0, server_factory=Server,
            server_host_keys=[asyncssh.generate_private_key("ssh-ed25519")],
            sftp_factory=lambda channel: asyncssh.SFTPServer(channel, chroot=folder),
            process_factory=shell,
        ) as server:
            print(server.get_port(), flush=True)
            await asyncio.Event().wait()


if __name__ == "__main__":
    asyncio.run(main())
