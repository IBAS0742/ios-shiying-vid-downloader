import os
import pty
import time
import select
import sys

# 设备 UDID 与 usbmuxd 地址都从环境变量读，别把网关写死（WSL 重启后网关会变）
UDID = os.environ.get("SHIYING_UDID", "").strip()
if not UDID:
    print("SHIYING_UDID is not set; run through Scripts/resign.ps1 (or Scripts/自动重签.ps1) or export it first.", file=sys.stderr)
    sys.exit(2)
X = os.environ.get("XTOL") or "/home/ubuntu/.locl/bin/xtool"
LOGP = "/home/ubuntu/dev-run.log"
CODF = "/home/ubuntu/code.txt"

# TLS 握手失败（典型：XTL_HTTP_PROXY 指到 7890 这类 HTTP 代理口，POST /v1/devices 报
# handshakeFailed / EOF during handshake）。出现后不必等满 2400 秒超时：
# 留 15 秒让 xtool 把错误打完就收尾，直接标记失败。
HANDSHAKE_PAT = (
    "handshakefailed",
    "eof during handshake",
    "transport threw an error",
    "devices_createinstance",
)

env = dict(os.environ)
env["HOME"] = "/home/ubuntu"
env["PATH"] = "/home/ubuntu/.local/share/swiftly/bin:/home/ubuntu/.locl/bin:" + env.get("PATH", "/usr/bin:/bin")
# 代理：xtool 的 HTTP 客户端只认 XTL_HTTP_PROXY。调用方给了就保留，没给才清掉。
# 默认应由调用方（Scripts/自动重签.ps1）直连、不设代理；别指到 7890 这类 HTTP 代理口，
# 设备注册 POST /v1/devices 会报 handshakeFailed (EOF during handshake)。
for k in ("XTL_HTTP_PROXY", "http_proxy", "https_proxy", "ALL_PROXY"):
    if os.environ.get(k):
        env[k] = os.environ.get(k)
    else:
        env.pop(k, None)
ADDR = os.environ.get("USBMUXD_SOCKET_ADDRESS") or "172.19.48.1:27015"
env["USBMUXD_SOCKET_ADDRESS"] = ADDR
env["USBMUXD_SOCKET_ADDRESS_DEVICE"] = ADDR

site = open(LOGP, "wb", 0)


def log(b):
    site.write(b)
    try:
        site.flush()
    except Exception:
        pass


def run(cmd, cwd, maxsec):
    log(("\n===== RUN %s @%s =====\n" % (" ".join(cmd[1:]), time.strftime("%H:%M:%S"))).encode())
    pid, fd = pty.fork()
    if pid == 0:
        try:
            os.chdir(cwd)
        except Exception:
            pass
        os.execve(cmd[0], cmd, env)
        os._exit(127)
    sentcod = 0
    ansered = 0
    abort_reason = ""
    dead = time.time() + maxsec
    acc = b""
    rc = None
    while time.time() < dead:
        r, _, _ = select.select([fd], [], [], 1.0)
        if r:
            try:
                chunk = os.read(fd, 8192)
            except OSError:
                chunk = b""
            if not chunk:
                break
            log(chunk)
            acc += chunk
            low = acc.decode("utf-8", "replace").lower()
            tail = chunk.decode("utf-8", "replace").lower()
            if not abort_reason and any(p in low for p in HANDSHAKE_PAT):
                abort_reason = "HANDSHAKE_FAILED"
                dead = min(dead, time.time() + 15)
                log(b"\n<<ABORT_ON_HANDSHAKE_ERROR>>\n")
            if "code:" in tail and sentcod == 0:
                for _ in range(0, 120):
                    try:
                        cod = open(CODF).read().strip()
                    except OSError:
                        cod = ""
                    if cod:
                        break
                    time.sleep(2)
                if cod:
                    os.write(fd, (cod + "\n").encode())
                    sentcod = 1
                    log(b"\n<<SENT_CODE>>\n")
                    try:
                        os.unlink(CODF)
                    except OSError:
                        pass
            if ("continue?" in tail or "continue ?" in tail or "[y/n]" in tail or "revoked" in tail) and ansered < 8:
                ansered += 1
                os.write(fd, b"y\n")
                log(b"\n<<ANSERED y>>\n")
            if "installed" in low or "installing to device" in low:
                pass
            if low.find("verifying") >= 0 and low.find("100%") >= 0 and low.find("verifying") > low.rfind("verifying]") - 2:
                pass
            if low.rfind("verifying] 100") >= 0:
                log(b"\n<<INSTALL_AND_VARIFY_DONE>>\n")
                done = 1
                break
        else:
            try:
                w, st = os.waitpid(pid, os.WNOHANG)
            except ChildProcessError:
                w, st = 0, 0
            if w:
                rc = st
                break
    if rc is None:
        try:
            os.kill(pid, 9)
        except OSError:
            pass
        try:
            os.waitpid(pid, 0)
        except OSError:
            pass
        if abort_reason:
            log(("\n<<KILLED_BY_ABORT:%s>>\n" % abort_reason).encode())
        else:
            log(b"\n<<KILLED_BY_TIMEOUT>>\n")
    else:
        log(("\n<<EXITED %r>>\n" % (rc,)).encode())
    return acc.decode("utf-8", "replace")


t = run([X, "dev", "run", "-u", UDID, "--usb"], "/home/ubuntu/shiying", 2400)
low = t.lower()
if any(p in low for p in HANDSHAKE_PAT):
    log(b"\n<<HINT: device registration TLS handshake failed; do not use XTL_HTTP_PROXY=...:7890, run direct>>\n")
# "Verifying] 100" is the last stage of a successful install-and-verify cycle.
ok = 1 if "installing to device" in low and "verifying] 100" in low else 0
log(b"\n<<DRIVER_DONE>>\n")
site.close()
sys.exit(0 if ok else 1)
