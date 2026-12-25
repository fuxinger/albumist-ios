#!/usr/bin/env python3
"""The Mac beside ReviewTourUITests (A219, only on this branch): answers its requests in the tour's folder.
rec <name> starts a recording, stop ends it; appearance light|dark; size <content size>; open <url>."""
import os, signal, subprocess, sys, time

udid, folder = sys.argv[1], sys.argv[2]
recording = None


def sh(*command, timeout=60):
    try:
        done = subprocess.run(command, capture_output=True, text=True, timeout=timeout)
        return f"{done.returncode} {(done.stdout + done.stderr).strip()[-200:]}"
    except subprocess.TimeoutExpired:
        return "timeout"


def stop():
    global recording
    if recording is None:
        return "no recording"
    process, name = recording
    recording = None
    process.send_signal(signal.SIGINT)
    try:
        process.wait(timeout=70)
    except subprocess.TimeoutExpired:
        process.kill()
        return f"killed {name}"
    path = os.path.join(folder, name + ".mov")
    return f"stopped {name} {os.path.getsize(path) if os.path.exists(path) else 0} bytes"


def record(name):
    global recording
    if recording is not None:
        stop()
    log = os.path.join(folder, name + ".reclog")
    with open(log, "w") as out:
        process = subprocess.Popen(["xcrun", "simctl", "io", udid, "recordVideo", "--codec=h264", "--force",
                                    os.path.join(folder, name + ".mov")], stdout=out, stderr=subprocess.STDOUT)
    recording = (process, name)
    for _ in range(80):
        if "Recording started" in open(log).read():
            return f"recording {name}"
        time.sleep(0.25)
    return f"recording {name}, start not confirmed"


def answer(request):
    word, _, rest = request.strip().partition(" ")
    if word == "rec":
        return record(rest)
    if word == "stop":
        return stop()
    if word == "appearance":
        return sh("xcrun", "simctl", "ui", udid, "appearance", rest)
    if word == "size":
        return sh("xcrun", "simctl", "ui", udid, "content_size", rest)
    if word == "open":
        return sh("xcrun", "simctl", "openurl", udid, rest)
    return "unknown"


os.makedirs(folder, exist_ok=True)
number = 1
while not os.path.exists(os.path.join(folder, "tour-over")):
    path = os.path.join(folder, f"request-{number}.txt")
    if not os.path.exists(path):
        time.sleep(0.1)
        continue
    text = answer(open(path).read())
    print(f"HOST {number} {open(path).read().strip()} -> {text}", flush=True)
    with open(os.path.join(folder, "answer.tmp"), "w") as out:
        out.write(text)
    os.rename(os.path.join(folder, "answer.tmp"), os.path.join(folder, f"answer-{number}.txt"))
    number += 1
print("HOST over", stop(), flush=True)
