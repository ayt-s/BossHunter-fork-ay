"""等待 9229 独立窗口完成 BOSS 登录，登录成功后自动开跑发送。"""
import json
import subprocess
import time
import urllib.request

RT = "http://127.0.0.1:3456"
LOGIN_MARKERS = ("扫码登录", "密码登录", "请登录")


def http(path: str, data: str | None = None, timeout: int = 20):
    req = urllib.request.Request(RT + path, data=(data.encode() if data else None), method="POST" if data else "GET")
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return r.read().decode("utf-8", "replace")


def target_id() -> str | None:
    try:
        items = json.loads(http("/targets"))
    except Exception:
        return None
    for t in items:
        url = t.get("url") or ""
        if "zhipin.com" in url:
            return t["targetId"]
    return None


def page_state(tid: str) -> dict:
    js = ("(() => { const b=document.body?document.body.innerText:''; "
          "return JSON.stringify({url:location.href, head:b.replace(/\\s+/g,' ').slice(0,120)}); })()")
    try:
        raw = http(f"/eval?target={tid}", js)
        return json.loads(json.loads(raw).get("value") or "{}")
    except Exception as exc:
        return {"error": str(exc)}


def main() -> None:
    deadline = time.time() + 25 * 60
    while time.time() < deadline:
        tid = target_id()
        if not tid:
            time.sleep(15)
            continue
        st = page_state(tid)
        head = st.get("head") or ""
        url = st.get("url") or ""
        if "/web/user" not in url and not any(m in head for m in LOGIN_MARKERS):
            print(f"[login-ok] url={url[:70]} head={head[:60]}", flush=True)
            break
        print(f"[waiting] {url[:60]} {head[:50]}", flush=True)
        time.sleep(20)
    else:
        print("[timeout] 25 分钟内未检测到登录，退出", flush=True)
        return

    print("[send] 开始发送", flush=True)
    subprocess.run(["bash", "-lc", "cd /d/cli_ai/boss-hunter && bosshunter send"], check=False)


if __name__ == "__main__":
    main()
