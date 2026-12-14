#!/usr/bin/env python3
"""
Linux GPG Pinentry Fingerprint Wrapper (Assuan Protocol)
1. 拦截 gpg-agent 的 GETPIN 请求，按 Keygrip 从 gnome-keyring (libsecret) 查询已保存的密码。
2. 若命中缓存且非重设/错误重试场景，触发 fprintd-verify 验证指纹，通过后直接返回密码。
3. 若未命中、指纹失败/超时、或需确认/重设密码，自动回退到常规 pinentry（pinentry-qt 等）；
   并在手输密码解锁成功后自动写入/更新 gnome-keyring。
"""

import glob
import os
import re
import shutil
import subprocess
import sys

KEYRING_SERVICE = "gpg-pinentry-fprint"
FPRINT_TIMEOUT_SEC = 15
UI_TIMEOUT_SEC = 45
SECRET_TOOL_TIMEOUT_SEC = 5

STATE_COMMANDS = {
    "OPTION",
    "SETDESC",
    "SETPROMPT",
    "SETTITLE",
    "SETOK",
    "SETCANCEL",
    "SETNOTOK",
    "SETERROR",
    "SETREPEAT",
    "SETREPEATERROR",
    "SETQUALITYBAR",
    "SETQUALITYBAR_TT",
    "SETGENPIN",
    "SETGENPIN_TT",
    "SETKEYINFO",
    "SETTIMEOUT",
}


def assuan_encode(text: str) -> str:
    return (
        text.replace("%", "%25")
        .replace("\r", "%0D")
        .replace("\n", "%0A")
    )


def assuan_decode(text: str) -> str:
    return re.sub(
        r"%([0-9A-Fa-f]{2})",
        lambda m: chr(int(m.group(1), 16)),
        text,
    )


def find_fallback_pinentry(buffered_cmds: list[str] | None = None) -> str:
    has_gui = bool(os.environ.get("WAYLAND_DISPLAY") or os.environ.get("DISPLAY"))
    if not has_gui and buffered_cmds:
        has_gui = any(c.startswith("OPTION display=") for c in buffered_cmds)

    candidates = []
    if has_gui:
        candidates.extend(
            ["pinentry-qt", "pinentry-gtk-2", "pinentry-x11", "pinentry-gui", "pinentry-gnome3"]
        )
    candidates.extend(["pinentry-curses", "pinentry-tty", "pinentry"])

    self_path = os.path.realpath(__file__)
    for name in candidates:
        path = shutil.which(name)
        if path and os.path.realpath(path) != self_path:
            return path
    return "/run/current-system/sw/bin/pinentry"


def normalize_keygrip(raw: str) -> str:
    val = raw.strip()
    if not val or val == "--clear":
        return ""
    if "/" in val:
        val = val.rsplit("/", 1)[-1]
    return val


def lookup_passphrase(keygrip: str) -> str | None:
    if not keygrip or not shutil.which("secret-tool"):
        return None
    try:
        res = subprocess.run(
            ["secret-tool", "lookup", "service", KEYRING_SERVICE, "keygrip", keygrip],
            stdin=subprocess.DEVNULL,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            text=True,
            timeout=SECRET_TOOL_TIMEOUT_SEC,
        )
        if res.returncode == 0 and res.stdout:
            return res.stdout.rstrip("\r\n")
    except Exception:
        pass
    return None


def store_passphrase(keygrip: str, passphrase: str) -> None:
    if not keygrip or not passphrase or not shutil.which("secret-tool"):
        return
    try:
        subprocess.run(
            [
                "secret-tool",
                "store",
                f"--label=GPG Key ({keygrip})",
                "service",
                KEYRING_SERVICE,
                "keygrip",
                keygrip,
            ],
            input=passphrase,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            text=True,
            timeout=SECRET_TOOL_TIMEOUT_SEC,
        )
    except Exception:
        pass


def clear_passphrase(keygrip: str) -> None:
    if not keygrip or not shutil.which("secret-tool"):
        return
    try:
        subprocess.run(
            ["secret-tool", "clear", "service", KEYRING_SERVICE, "keygrip", keygrip],
            stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            timeout=SECRET_TOOL_TIMEOUT_SEC,
        )
    except Exception:
        pass


def send_notification(title: str, body: str) -> None:
    if not shutil.which("notify-send"):
        return
    if not (os.environ.get("WAYLAND_DISPLAY") or os.environ.get("DISPLAY")):
        return
    try:
        subprocess.Popen(
            ["notify-send", "-a", "GPG", "-i", "fingerprint", "-t", "10000", title, body],
            stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
    except Exception:
        pass


def build_gui_env() -> dict[str, str]:
    env = os.environ.copy()
    if not env.get("WAYLAND_DISPLAY"):
        runtime_dir = env.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}"
        sockets = sorted(glob.glob(os.path.join(runtime_dir, "wayland-*")))
        sockets = [s for s in sockets if not s.endswith(".lock")]
        if sockets:
            env["WAYLAND_DISPLAY"] = os.path.basename(sockets[0])
            env.setdefault("XDG_RUNTIME_DIR", runtime_dir)
    return env


def verify_fingerprint(desc: str = "") -> str:
    """
    返回:
      "MATCH"    - 指纹验证通过
      "CANCEL"   - 用户主动取消
      "FALLBACK" - 改用密码 / 验证失败 / 超时
    """
    ui_bin = shutil.which("pinentry-fprint-ui")
    gui_env = build_gui_env()
    if ui_bin and gui_env.get("WAYLAND_DISPLAY"):
        try:
            res = subprocess.run(
                [ui_bin, "--desc", desc],
                stdin=subprocess.DEVNULL,
                stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT,
                text=True,
                env=gui_env,
                timeout=UI_TIMEOUT_SEC,
            )
            output = res.stdout or ""
            for line in reversed(output.splitlines()):
                if "__FPRINT_RESULT__=" in line:
                    result = line.split("__FPRINT_RESULT__=", 1)[1].strip()
                    if result in ("MATCH", "CANCEL", "FALLBACK"):
                        return result
            return "FALLBACK"
        except Exception:
            return "FALLBACK"

    if not shutil.which("fprintd-verify"):
        return "FALLBACK"
    send_notification("GPG 指纹验证", "请轻触指纹传感器以解锁密钥")
    try:
        res = subprocess.run(
            ["fprintd-verify"],
            stdin=subprocess.DEVNULL,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            timeout=FPRINT_TIMEOUT_SEC,
        )
        return "MATCH" if (res.returncode == 0 and "verify-match" in res.stdout) else "FALLBACK"
    except Exception:
        return "FALLBACK"


class FallbackPinentry:
    def __init__(self, args: list[str]) -> None:
        self.args = args
        self.proc: subprocess.Popen[str] | None = None

    def ensure_started(self, buffered_cmds: list[str]) -> None:
        if self.proc is not None:
            return
        cmd = [find_fallback_pinentry(buffered_cmds), *self.args]
        self.proc = subprocess.Popen(
            cmd,
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            text=True,
            bufsize=1,
        )
        assert self.proc.stdout is not None and self.proc.stdin is not None
        # 读取回退 pinentry 的初始 greeting (OK ...)
        self._read_until_terminal(forward=False)
        # 重放之前缓存的状态命令
        for line in buffered_cmds:
            self.proc.stdin.write(line + "\n")
            self.proc.stdin.flush()
            self._read_until_terminal(forward=False)

    def _read_until_terminal(self, forward: bool = True) -> tuple[bool, str]:
        assert self.proc is not None and self.proc.stdout is not None
        data_parts: list[str] = []
        ok = False
        while True:
            resp = self.proc.stdout.readline()
            if not resp:
                break
            if forward:
                sys.stdout.write(resp)
                sys.stdout.flush()
            if resp.startswith("D "):
                data_parts.append(resp[2:].rstrip("\r\n"))
            elif resp.startswith("OK"):
                ok = True
                break
            elif resp.startswith("ERR"):
                ok = False
                break
        return ok, "".join(data_parts)

    def send_and_forward(self, line: str, buffered_cmds: list[str]) -> tuple[bool, str]:
        self.ensure_started(buffered_cmds)
        assert self.proc is not None and self.proc.stdin is not None
        self.proc.stdin.write(line + "\n")
        self.proc.stdin.flush()
        return self._read_until_terminal(forward=True)

    def close(self) -> None:
        if self.proc is None:
            return
        try:
            if self.proc.stdin:
                self.proc.stdin.write("BYE\n")
                self.proc.stdin.flush()
            self.proc.wait(timeout=2)
        except Exception:
            try:
                self.proc.terminate()
            except Exception:
                pass
        self.proc = None


def write_line(line: str) -> None:
    sys.stdout.write(line + "\n")
    sys.stdout.flush()


def main() -> int:
    fallback = FallbackPinentry(sys.argv[1:])
    buffered_cmds: list[str] = []
    keygrip = ""
    desc = ""
    has_error = False
    has_repeat = False

    write_line("OK Pleased to meet you")

    try:
        for raw_line in sys.stdin:
            line = raw_line.rstrip("\r\n")
            if not line or line.startswith("#"):
                continue

            parts = line.split(None, 1)
            cmd = parts[0].upper()
            arg = parts[1] if len(parts) > 1 else ""

            if cmd == "BYE":
                fallback.close()
                write_line("OK closing connection")
                return 0

            if cmd == "NOP":
                write_line("OK")
                continue

            if cmd == "RESET":
                buffered_cmds.clear()
                keygrip = ""
                desc = ""
                has_error = False
                has_repeat = False
                if fallback.proc is not None:
                    fallback.send_and_forward("RESET", buffered_cmds)
                else:
                    write_line("OK")
                continue

            if cmd == "GETINFO":
                if arg == "pid":
                    write_line(f"D {os.getpid()}")
                    write_line("OK")
                elif arg == "flavor":
                    write_line("D fprint")
                    write_line("OK")
                elif arg == "version":
                    write_line("D 1.0")
                    write_line("OK")
                else:
                    fallback.send_and_forward(line, buffered_cmds)
                continue

            if cmd in STATE_COMMANDS:
                if cmd == "SETKEYINFO":
                    keygrip = normalize_keygrip(arg)
                elif cmd == "SETDESC":
                    desc = assuan_decode(arg)
                elif cmd == "SETERROR":
                    has_error = bool(arg.strip())
                elif cmd == "SETREPEAT":
                    has_repeat = True

                buffered_cmds.append(line)
                if fallback.proc is not None:
                    fallback.send_and_forward(line, buffered_cmds)
                else:
                    write_line("OK")
                continue

            if cmd == "GETPIN":
                # 若上一次验证报错，清理旧缓存避免死循环，直接回退到手动输入
                if has_error and keygrip:
                    clear_passphrase(keygrip)

                if keygrip and not has_repeat and not has_error:
                    cached = lookup_passphrase(keygrip)
                    if cached:
                        fp_result = verify_fingerprint(desc)
                        if fp_result == "MATCH":
                            write_line(f"D {assuan_encode(cached)}")
                            write_line("OK")
                            has_error = False
                            has_repeat = False
                            continue
                        if fp_result == "CANCEL":
                            write_line("ERR 83886179 Operation cancelled <pinentry>")
                            has_error = False
                            has_repeat = False
                            continue

                ok, encoded_pin = fallback.send_and_forward(line, buffered_cmds)
                if ok and encoded_pin and keygrip and not has_repeat:
                    store_passphrase(keygrip, assuan_decode(encoded_pin))
                has_error = False
                has_repeat = False
                continue

            # CONFIRM / MESSAGE 及其他未知命令直接交给回退 pinentry
            fallback.send_and_forward(line, buffered_cmds)
    finally:
        fallback.close()

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
