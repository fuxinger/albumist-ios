"""Selects the pinned Xcode on a Mac job and checks it, or stops the job.

Usage: python3 .github/scripts/toolchain.py xcode [--runtime]
       python3 .github/scripts/toolchain.py xcodegen
       python3 .github/scripts/toolchain.py swiftlint
       python3 .github/scripts/toolchain.py periphery

Every Mac job calls this instead of picking "the newest Xcode" (which on image xcode-27-arm64
20261112 is a beta, and a beta build is refused by App Store Connect). It:
  - fails when the pinned Xcode.app (.github/toolchain.json) is not on the runner, listing the
    ones that are;
  - runs `sudo xcode-select -s` on it and checks `xcodebuild -version` for the pinned version
    and build number (a symlink or an updated app with the same path fails here);
  - with --runtime, also checks that the pinned iOS simulator runtime (identifier and build) is
    installed and available, for every job that builds or tests the app (Xcode compiles the asset
    catalogs with it). When the image lacks it, it downloads it from Apple first (fetch_runtime): GitHub
    adds the runtime of a new Xcode weeks after the Xcode itself (27.1 and 27.2: with the first image after
    the release candidate's), and Fuchs did not want to wait for it (E30-215, 29.12.2026). Measured on four
    Macs: 117, 137, 124 and 153 s for 9 GB. An image with the runtime downloads nothing.

`xcodegen` installs the pinned XcodeGen (version, release zip and its sha256 in
.github/toolchain.json) into $RUNNER_TEMP/xcodegen and puts it on $GITHUB_PATH, instead of
`brew install xcodegen` (whatever Homebrew has that day). A download that does not match the
checksum stops the job.

`swiftlint` installs the pinned SwiftLint the same way, from .github/lint-tools.json (a file of
its own: SwiftLint only reads the code, it does not build the app, so a new version must not
count in the app fingerprint of the UI runs the way toolchain.json does). It is the statically
linked Linux binary of the release, run in the swift container of the Linux jobs (ci.yml,
"SwiftLint"), which has the libsourcekitdInProc.so it loads. `periphery` installs the
pinned Periphery (unused code; macOS zip with the libIndexStore.dylib it loads) from the same file
(code-checks.yml).
"""
from __future__ import annotations

import glob
import hashlib
import io
import json
import os
import re
import shutil
import subprocess
import sys
import time
import urllib.request
import zipfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from pick_simulator import pins  # noqa: E402

# One download took 117 to 153 s (four Macs, 29.12.2026); nearly three times that is a server that hangs.
FETCH_SECONDS = 7 * 60
FETCH_ATTEMPTS = 2
# How long CoreSimulator may take to make the simulators of a runtime just downloaded.
SIMULATOR_SECONDS = 60
# simctl answers in a second; right after a download it once more reads every runtime.
SIMCTL_SECONDS = 120
LINT_TOOLS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "lint-tools.json")


def xcode_problem(version_output: str, pin: dict) -> str | None:
    """Why `xcodebuild -version` does not show the pinned Xcode, or None."""
    version = re.search(r"^Xcode (\S+)", version_output, re.M)
    build = re.search(r"^Build version (\S+)", version_output, re.M)
    if not version or not build:
        return f"could not read `xcodebuild -version`: {version_output.strip()[:200]!r}"
    if (version.group(1), build.group(1)) != (pin["version"], pin["build"]):
        return (f"{pin['app']} is Xcode {version.group(1)} ({build.group(1)}), "
                f"pinned is {pin['version']} ({pin['build']})")
    return None


def runtime_problem(runtimes: dict, pin: dict) -> str | None:
    """Why `simctl list runtimes -j` does not offer the pinned runtime, or None."""
    listed = runtimes.get("runtimes", [])
    for r in listed:
        if r.get("identifier") == pin["identifier"]:
            if not r.get("isAvailable", False):
                return f"runtime {pin['identifier']} is installed but not available: {r.get('availabilityError', '?')}"
            if (r.get("version"), r.get("buildversion")) != (pin["version"], pin["build"]):
                return (f"runtime {pin['identifier']} is {r.get('version')} ({r.get('buildversion')}), "
                        f"pinned is {pin['version']} ({pin['build']})")
            return None
    offered = ", ".join(f"{r.get('identifier')} {r.get('buildversion')}" for r in listed) or "none"
    return f"runtime {pin['identifier']} is not installed (installed: {offered})"


def missing_simulators(devices: dict, kinds: dict, toolchain: dict) -> list[tuple[str, str]]:
    """(name, device type) of every pinned simulator the image brings by itself elsewhere (no "create" of its own)
    that the pinned runtime does not have, from `simctl list devices -j` and `simctl list devicetypes -j`.
    Raises ValueError when this Xcode knows no such device."""
    there = {d.get("name") for d in devices.get("devices", {}).get(toolchain["runtime"]["identifier"], [])
             if d.get("isAvailable", True)}
    types = {t.get("name"): t.get("identifier") for t in kinds.get("devicetypes", [])}
    wanted = [pin["name"] for pin in toolchain["simulators"].values() if "create" not in pin and pin["name"] not in there]
    if unknown := [name for name in wanted if not types.get(name)]:
        raise ValueError(f"this Xcode knows no device type {', '.join(unknown)}")
    return [(name, types[name]) for name in wanted]


def simctl(*args: str) -> dict:
    """`simctl list` as JSON. Raises ValueError when it does not answer within SIMCTL_SECONDS or says something else."""
    command = ["xcrun", "simctl", "list", *args, "-j"]
    try:
        return json.loads(subprocess.run(command, capture_output=True, text=True, timeout=SIMCTL_SECONDS).stdout)
    except subprocess.TimeoutExpired as hung:
        raise ValueError(f"`{' '.join(command)}` did not answer within {SIMCTL_SECONDS} s") from hung


def download_runtime(version: str) -> str | None:
    """One try to download the runtime; why it failed, or None."""
    began = time.time()
    command = ["xcodebuild", "-downloadPlatform", "iOS", "-buildVersion", version]
    try:
        done = subprocess.run(command, capture_output=True, text=True, timeout=FETCH_SECONDS)
    except subprocess.TimeoutExpired:
        return f"{' '.join(command)} took more than {FETCH_SECONDS // 60} minutes"
    # xcodebuild writes its progress over one line; what it said last is enough.
    said = [line.strip() for line in re.split(r"[\r\n]+", done.stdout + done.stderr) if line.strip()]
    print("\n".join(said[-4:]))
    print(f"RUNTIME_FETCH iOS {version} status {done.returncode} seconds {round(time.time() - began)}", flush=True)
    if done.returncode == 0:
        return None
    return f"{' '.join(command)} ended with {done.returncode}: {said[-1][:200] if said else 'no output'}"


def note_retry(attempt: int, problem: str) -> None:
    """A second try is counted, never silent (docs/TESTFLIGHT.md, "Erlaubte Wiederholungen"): log, annotation, summary."""
    line = f"CI_INFRA_RETRY runtime: attempt {attempt} of {FETCH_ATTEMPTS} failed ({problem})"
    print(line)
    print(f"::warning title=iOS runtime download::{line}", flush=True)
    with open(os.environ.get("GITHUB_STEP_SUMMARY") or os.devnull, "a", encoding="utf-8") as out:
        out.write(f"- {line}\n")


def fetch_runtime(toolchain: dict) -> str | None:
    """Downloads the pinned runtime when the image lacks it and sees to its simulators; the reason when that fails, else
    None. Whether it is the pinned build says runtime_problem afterwards, as for a runtime of the image."""
    pin = toolchain["runtime"]
    if any(r.get("identifier") == pin["identifier"] for r in simctl("runtimes").get("runtimes", [])):
        return None
    for attempt in range(1, FETCH_ATTEMPTS + 1):
        problem = download_runtime(pin["version"])
        if not problem:
            break
        if attempt == FETCH_ATTEMPTS:
            return f"the image has no {pin['identifier']} and it could not be downloaded, tried {attempt} times: {problem}"
        note_retry(attempt, problem)
    # CoreSimulator makes the usual simulators of a new runtime by itself, some seconds after the download. One made here in the
    # meantime stood twice, and the proof ended with "2 simulators named" (run 52528543012, 29.12.2026): it gets its time first.
    kinds, waited = simctl("devicetypes"), 0
    while (missing := missing_simulators(simctl("devices"), kinds, toolchain)) and waited < SIMULATOR_SECONDS:
        time.sleep(5)
        waited += 5
    print(f"RUNTIME_FETCH waited {waited} s for the simulators, missing: {', '.join(name for name, _ in missing) or 'none'}; "
          f"{shutil.disk_usage('/').free // 10**9} GB free")
    for name, kind in missing:
        made = subprocess.run(["xcrun", "simctl", "create", name, kind, pin["identifier"]], capture_output=True, text=True)
        print(f"RUNTIME_FETCH simulator {name} status {made.returncode}")
        if made.returncode != 0:
            return f"could not create {name} on {pin['identifier']}: {made.stderr.strip()[:200]}"
    return None


def fail(message: str, advice: str = "Update .github/toolchain.json on purpose.") -> int:
    print(f"::error title=Pinned toolchain::{message}. {advice}", flush=True)
    return 1


def install_zip(pin: dict, dest: str, binary: str, name: str, fetch=None) -> str:
    """Downloads the pinned release zip, checks its sha256, unpacks it into dest and returns the
    directory of `binary` (its path inside the zip). Raises ValueError on a wrong checksum or a
    path that would leave dest."""
    def download(url):
        last = None
        for attempt in range(3):
            try:
                with urllib.request.urlopen(url, timeout=120) as response:
                    return response.read()
            except OSError as error:
                last = error
                time.sleep(5 * (attempt + 1))
        raise OSError(f"{url}: {last}")
    data = (fetch or download)(pin["url"])
    digest = hashlib.sha256(data).hexdigest()
    if digest != pin["sha256"]:
        raise ValueError(f"{name} {pin['version']} download has sha256 {digest}, pinned is {pin['sha256']}")
    with zipfile.ZipFile(io.BytesIO(data)) as archive:
        for member in archive.namelist():
            target = os.path.realpath(os.path.join(dest, member))
            if not target.startswith(os.path.realpath(dest) + os.sep):
                raise ValueError(f"unexpected path in the {name} zip: {member}")
        archive.extractall(dest)
    path = os.path.join(dest, binary)
    if not os.path.isfile(path):
        raise ValueError(f"the {name} zip has no {binary}")
    os.chmod(path, 0o755)
    return os.path.dirname(path)


def install_xcodegen(pin: dict, dest: str, fetch=None) -> str:
    """The pinned XcodeGen; returns the directory of the xcodegen binary."""
    return install_zip(pin, dest, "xcodegen/bin/xcodegen", "XcodeGen", fetch)


def install_swiftlint(pin: dict, dest: str, fetch=None) -> str:
    """The pinned SwiftLint; returns the directory of its binary (pin["binary"])."""
    return install_zip(pin, dest, pin["binary"], "SwiftLint", fetch)


def install_periphery(pin: dict, dest: str, fetch=None) -> str:
    """The pinned Periphery; returns the directory of its binary (pin["binary"])."""
    return install_zip(pin, dest, pin["binary"], "Periphery", fetch)


def lint_pins(path: str = LINT_TOOLS) -> dict:
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def install_and_check(pin: dict, install, folder: str, command: str, name: str, version_args=("--version",)) -> int:
    """Installs, checks `<command> --version` (or version_args) against the pin and puts the folder
    on GITHUB_PATH."""
    try:
        folder = install(pin, folder)
    except ValueError as error:
        return fail(str(error))
    version = subprocess.run([os.path.join(folder, command), *version_args], capture_output=True, text=True).stdout
    print(version.strip())
    if pin["version"] not in version:
        return fail(f"{command} {' '.join(version_args)} says {version.strip()!r}, pinned {name} is {pin['version']}")
    with open(os.environ.get("GITHUB_PATH", os.devnull), "a", encoding="utf-8") as out:
        out.write(folder + "\n")
    return 0


def main(argv: list[str]) -> int:
    temp = os.environ.get("RUNNER_TEMP", "/tmp")
    if argv and argv[0] == "xcodegen":
        return install_and_check(pins()["xcodegen"], install_xcodegen, os.path.join(temp, "xcodegen"), "xcodegen", "XcodeGen")
    if argv and argv[0] == "swiftlint":
        pin = lint_pins()["swiftlint"]
        return install_and_check(pin, install_swiftlint, os.path.join(temp, "swiftlint"), os.path.basename(pin["binary"]),
                                 "SwiftLint")
    if argv and argv[0] == "periphery":
        pin = lint_pins()["periphery"]
        return install_and_check(pin, install_periphery, os.path.join(temp, "periphery"), pin["binary"], "Periphery",
                                 version_args=("version",))
    if not argv or argv[0] != "xcode":
        print(__doc__)
        return 2
    toolchain = pins()
    pin = toolchain["xcode"]
    if not os.path.isdir(pin["app"]):
        installed = ", ".join(sorted(glob.glob("/Applications/Xcode*.app"))) or "none"
        return fail(f"Xcode {pin['version']} ({pin['build']}) is not at {pin['app']} (installed: {installed})")
    subprocess.run(["sudo", "xcode-select", "-s", pin["app"]], check=True)
    output = subprocess.run(["xcodebuild", "-version"], capture_output=True, text=True).stdout
    print(output.strip())
    problem = xcode_problem(output, pin)
    if problem:
        return fail(problem)
    if "--runtime" in argv:
        try:
            problem = fetch_runtime(toolchain)
        except ValueError as error:
            problem = f"could not see to the runtime: {str(error)[:200]}"
        if problem:
            return fail(problem, "No test ran, nothing is known about the app: re-run the failed jobs, or start a new run.")
        try:
            problem = runtime_problem(simctl("runtimes"), toolchain["runtime"])
        except ValueError as error:
            problem = f"could not read `simctl list runtimes -j`: {str(error)[:200]}"
        if problem:
            return fail(problem)
        print(f"iOS simulator runtime {toolchain['runtime']['identifier']} {toolchain['runtime']['build']}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
