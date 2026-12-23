"""장애 테스트 측정(T-I13). 표준 라이브러리만 쓴다.

    python scripts/probe.py pod-delete --login --tutor

web과 api를 1초마다, 튜터 고정 질문을 5초마다 호출해 docs/failure-test/<이름>-<시각>.csv에 남긴다.
Enter를 누르면 그 시각을 mark로 남기고(파드를 지운 순간 등), Ctrl+C로 끝내면 요약을 출력하고 .txt로 저장한다.
--login은 데모 수강생 계정을 물어본다. 비밀번호와 토큰은 저장하지 않는다.
"""
import argparse
import csv
import getpass
import json
import pathlib
import threading
import time
import urllib.error
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime

QUESTION = "S3가 무엇인지 한 문장으로 알려줘"


def call(url, token=None, body=None, timeout=5):
    """(상태, 응답 시간, request_id, 본문). 연결 실패와 시간 초과의 상태는 오류 이름이다."""
    headers = {"User-Agent": "lms-probe", "Content-Type": "application/json"}
    if token:
        headers["Authorization"] = f"Bearer {token}"
    request = urllib.request.Request(url, json.dumps(body).encode() if body else None, headers)
    started = time.monotonic()
    try:
        with urllib.request.urlopen(request, timeout=timeout) as response:
            status, request_id, data = response.status, response.headers.get("X-Request-Id"), response.read()
    except urllib.error.HTTPError as error:
        status, request_id, data = error.code, error.headers.get("X-Request-Id"), b""
    except OSError as error:
        status, request_id, data = type(getattr(error, "reason", error)).__name__, None, b""
    return status, round(time.monotonic() - started, 3), request_id or "", data


def summarize(rows):
    lines = []
    for target in dict.fromkeys(r["target"] for r in rows if r["target"] != "mark"):
        mine = sorted((r for r in rows if r["target"] == target), key=lambda r: r["time"])
        bad = [r for r in mine if not r["ok"]]
        line = f"{target}: 요청 {len(mine)}, 실패 {len(bad)}"
        if bad:
            first, last = (datetime.fromisoformat(r["time"]) for r in (bad[0], bad[-1]))
            line += f", 중단 {(last - first).total_seconds():.0f}초({first:%H:%M:%S}~{last:%H:%M:%S})"
            line += f", 상태 {sorted({str(r['status']) for r in bad})}"
        else:
            line += ", 중단 0초"
        lines.append(line)
    return lines


def main():
    parser = argparse.ArgumentParser(description="장애 테스트 측정")
    parser.add_argument("name", help="테스트 이름(파일 이름에 쓴다)")
    parser.add_argument("--base", default="https://sjinfra.kr")
    parser.add_argument("--login", action="store_true", help="로그인해 api를 DB 조회까지 확인한다")
    parser.add_argument("--tutor", action="store_true", help="튜터 질문도 보낸다(--login 필요, 모델 비용 발생)")
    parser.add_argument("--seconds", type=float, help="이 시간이 지나면 끝낸다")
    args = parser.parse_args()
    if args.tutor and not args.login:
        parser.error("--tutor는 --login과 함께 쓴다")

    api, token, course, expected = f"{args.base}/api/v1", None, None, 401
    if args.login:
        body = {"email": input("데모 수강생 이메일: "), "password": getpass.getpass("비밀번호: ")}
        status, _, _, data = call(f"{api}/auth/login", body=body, timeout=15)
        if status != 200:
            raise SystemExit(f"로그인 실패: {status}")
        token, expected = json.loads(data)["token"], 200
        status, _, _, data = call(f"{api}/courses", token, timeout=15)
        if status != 200 or not json.loads(data):
            raise SystemExit(f"과목을 읽지 못했다: {status}")
        course = json.loads(data)[0]["id"]

    folder = pathlib.Path(__file__).resolve().parent.parent / "docs" / "failure-test"
    folder.mkdir(parents=True, exist_ok=True)
    path = folder / f"{args.name}-{datetime.now():%m%d-%H%M%S}.csv"
    rows, lock, stop = [], threading.Lock(), threading.Event()
    file = path.open("w", newline="", encoding="utf-8")
    writer = csv.DictWriter(file, ["time", "target", "status", "ok", "seconds", "request_id"])
    writer.writeheader()

    def record(target, started, status, ok, seconds="", request_id=""):
        row = {"time": started.isoformat(timespec="milliseconds"), "target": target, "status": status,
               "ok": ok, "seconds": seconds, "request_id": request_id}
        with lock:
            if file.closed:
                return
            rows.append(row)
            writer.writerow(row)
            file.flush()
        if not ok or target == "mark":
            print(f"{started:%H:%M:%S} {target} {status} {seconds}", flush=True)

    def probe(target, url, want, **kwargs):
        started = datetime.now()
        status, seconds, request_id, _ = call(url, **kwargs)
        record(target, started, status, status == want, seconds, request_id)

    def ask():
        while not stop.is_set():
            started = time.monotonic()
            probe("tutor", f"{api}/tutor/ask", 200, token=token, timeout=60,
                  body={"courseId": course, "message": QUESTION, "mode": "study"})
            stop.wait(max(0, 5 - (time.monotonic() - started)))

    def marks():
        try:
            while True:
                input()
                record("mark", datetime.now(), "mark", True)
        except EOFError:
            pass

    print(f"기록: {path}\nEnter = 시각 표시, Ctrl+C = 끝. 실패한 요청만 화면에 나온다.", flush=True)
    threading.Thread(target=marks, daemon=True).start()
    if args.tutor:
        threading.Thread(target=ask, daemon=True).start()
    pool = ThreadPoolExecutor(20)  # 응답이 늦어도 1초 간격을 지킨다
    began, tick = time.monotonic(), 0
    try:
        while args.seconds is None or time.monotonic() - began < args.seconds:
            pool.submit(probe, "web", f"{args.base}/", 200)
            pool.submit(probe, "api", f"{api}/courses", expected, token=token)
            tick += 1
            time.sleep(max(0, began + tick - time.monotonic()))
    except KeyboardInterrupt:
        pass
    stop.set()
    pool.shutdown(wait=True)
    with lock:
        file.close()
    lines = [f"{args.name} {rows[0]['time'][:19]} ~ {rows[-1]['time'][:19]}"] if rows else []
    lines += summarize(rows) + [f"mark: {r['time'][11:19]}" for r in rows if r["target"] == "mark"]
    path.with_suffix(".txt").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print("\n" + "\n".join(lines))


if __name__ == "__main__":
    main()
