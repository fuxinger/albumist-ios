"""Power and performance diagnostics of the App Store versions, for asc_feedback.py.

What Apple collects from customers who share analytics with developers, for builds that are live
in the App Store (not TestFlight), a few days after a release and only with enough users:

  GET /v1/apps/{id}/appStoreVersions?include=build      which versions are (or were) live
  GET /v1/builds/{id}/diagnosticSignatures              recurring hangs, disk writes, slow launches
  GET /v1/diagnosticSignatures/{id}/logs                their call stacks
      (Accept: application/vnd.apple.diagnostic-logs+json)
  GET /v1/apps/{id}/perfPowerMetrics?filter[platform]=IOS
      launch time, hang rate, memory, disk writes, battery, terminations, scrolling, storage per
      version (Accept: application/vnd.apple.xcode-metrics+json)

Checked against Apple's OpenAPI specification 4.6.1 on 30.11.2026. diagnosticType is HANGS,
DISK_WRITES or LAUNCHES: the API has NO crash signatures and no crash logs of App Store builds
(Xcode's Organizer shows those; TestFlight crash logs come through betaFeedbackCrashSubmissions
in asc_feedback.py). The terminations metric (TERMINATION) and MetricKit in the app (A58) are
what is left for crashes of live versions.

The job summary only shows counts per version (summaries are public and kept ~90 days). The
signatures, call stacks and metrics go into diagnostics.md and diagnostics/*.json inside the
encrypted file (mode encrypted) or the private artifact (mode full). They hold function names of
Albumist, device models and system versions, no photos and nothing a customer typed; they travel
encrypted anyway, like the feedback.

No live version yet (before the launch): one line saying so, no error. 404 from the metrics
endpoint means Apple has no numbers yet: a note, no error. 401/403 end the diagnostics with an
error naming the key's role (the rest of the run is unaffected).
"""
import json
import os
import re
import urllib.parse

from asc_feedback import AccessError, md_inline, no_surrogates, one_line, safe_id  # noqa: E402

DIAGNOSTIC_TYPES = ("HANGS", "DISK_WRITES", "LAUNCHES")
TYPE_NAMES = {"HANGS": "Hänger", "DISK_WRITES": "Schreiben", "LAUNCHES": "Start"}
# appVersionState (current) and appStoreState (deprecated, still sent) of a version that is or was
# in the App Store. PENDING_DEVELOPER_RELEASE and earlier states have no customers yet.
LIVE_VERSION_STATES = {"READY_FOR_DISTRIBUTION", "PROCESSING_FOR_DISTRIBUTION", "REPLACED_WITH_NEW_VERSION"}
LIVE_STORE_STATES = {"READY_FOR_SALE", "PROCESSING_FOR_APP_STORE", "REPLACED_WITH_NEW_VERSION",
                     "DEVELOPER_REMOVED_FROM_SALE", "REMOVED_FROM_SALE", "PREORDER_READY_FOR_SALE"}
METRICS_ACCEPT = "application/vnd.apple.xcode-metrics+json"
LOGS_ACCEPT = "application/vnd.apple.diagnostic-logs+json"
MAX_VERSIONS = 3          # the live version and the two before it: enough to compare a phased release
MAX_LOGS = 10             # call stacks for the heaviest signatures of each version
MAX_SIGNATURES = 1000
FRAMES = 6
PERCENTILES = {"percentile.fifty": "p50", "percentile.ninety": "p90"}
ROLE_HINT = ("Power and performance data need a team key whose role may read App Store "
             "analytics (Admin, App Manager or Developer according to Apple's role table; if 403 stays, "
             "App Store Connect > Users and Access > Integrations: check the key's Access column).")
FILE_NAME = re.compile(r"[^A-Za-z0-9_.-]")


def file_part(value):
    """A file name piece from a version or build number (letters, digits, dot, dash, underscore)."""
    return FILE_NAME.sub("_", str(value or "x"))[:60] or "x"


def access_text(error):
    """The HTTP part of a 401/403 from asc_feedback.Client, without its hint for the TestFlight feedback."""
    return one_line(str(error).split(" TestFlight feedback and crash logs need")[0], 300)


def _attributes(item):
    return (item or {}).get("attributes") or {}


def live_versions(client, app_id, max_versions=MAX_VERSIONS):
    """The newest versions that are or were in the App Store and have a build, newest first:
    [{"version", "state", "created", "build_id", "build"}]."""
    items, included = client.pages(
        f"/v1/apps/{urllib.parse.quote(str(app_id), safe='')}/appStoreVersions",
        {"filter[platform]": "IOS", "include": "build",
         "fields[appStoreVersions]": "versionString,appVersionState,appStoreState,createdDate,build",
         "fields[builds]": "version,uploadedDate", "limit": "50"},
        "appStoreVersions", 200)
    found = []
    for item in items:
        a = _attributes(item)
        state = a.get("appVersionState") or ""
        store = a.get("appStoreState") or ""
        if state not in LIVE_VERSION_STATES and store not in LIVE_STORE_STATES:
            continue
        build_ref = (((item.get("relationships") or {}).get("build") or {}).get("data") or {})
        build_id = build_ref.get("id")
        if not build_id:
            continue
        build = _attributes(included.get(("builds", build_id))).get("version") or "?"
        found.append({"version": str(a.get("versionString") or "?"), "state": state or store,
                      "created": str(a.get("createdDate") or ""), "build_id": str(build_id), "build": str(build)})
    found.sort(key=lambda v: v["created"], reverse=True)
    return found[:max_versions]


def call_stack_lines(log_document, limit=FRAMES):
    """The blamed frames of the first log (else its first frames), one line each:
    "binary  symbol (file:line)". Plain strings from Apple's JSON, not escaped here."""
    lines = []

    def frame_text(frame):
        where = ""
        if frame.get("fileName"):
            where = f" ({frame.get('fileName')}:{frame.get('lineNumber', '?')})"
        symbol = frame.get("symbolName") or frame.get("rawFrame") or frame.get("address") or "?"
        return f"{frame.get('binaryName') or '?'}  {symbol}{where}"

    def walk(frames, blamed_only, depth=0):
        for frame in frames or []:
            if len(lines) >= limit or depth > 200:
                return
            if not blamed_only or frame.get("isBlameFrame"):
                lines.append(frame_text(frame))
            walk(frame.get("subFrames"), blamed_only, depth + 1)

    for product in (log_document or {}).get("productData") or []:
        for log in product.get("diagnosticLogs") or []:
            stacks = [s for tree in log.get("callStackTree") or [] for s in tree.get("callStacks") or []]
            for blamed_only in (True, False):
                for stack in stacks:
                    walk(stack.get("callStackRootFrames"), blamed_only)
                if lines:
                    return [no_surrogates(line) for line in lines[:limit]]
            return []
    return []


def log_meta(log_document):
    """event, os, device, app version of the first log, for the report."""
    for product in (log_document or {}).get("productData") or []:
        for log in product.get("diagnosticLogs") or []:
            meta = log.get("diagnosticMetaData") or {}
            return {k: str(meta.get(k) or "") for k in ("event", "eventDetail", "osVersion", "deviceType",
                                                        "appVersion", "buildVersion", "writesCaused")}
    return {}


def metric_rows(metrics):
    """[(category, metric, unit, device, percentile, [(version, value, goal), ...])] from the
    xcode-metrics document, points in the order Apple sends them (oldest first)."""
    rows = []
    for product in (metrics or {}).get("productData") or []:
        for category in product.get("metricCategories") or []:
            for metric in category.get("metrics") or []:
                unit = (metric.get("unit") or {}).get("displayName") or (metric.get("unit") or {}).get("identifier") or ""
                for dataset in metric.get("datasets") or []:
                    criteria = dataset.get("filterCriteria") or {}
                    points = [(str(p.get("version") or "?"), p.get("value"), str(p.get("goal") or ""))
                              for p in dataset.get("points") or []]
                    rows.append((str(category.get("identifier") or "?"), str(metric.get("identifier") or "?"),
                                 str(unit), str(criteria.get("deviceMarketingName") or criteria.get("device") or ""),
                                 str(criteria.get("percentile") or ""), points))
    return rows


def regressions(metrics):
    """Apple's regression insights: [(category, metric, latest version, summary)]."""
    out = []
    for insight in ((metrics or {}).get("insights") or {}).get("regressions") or []:
        out.append((str(insight.get("metricCategory") or "?"), str(insight.get("metric") or "?"),
                    str(insight.get("latestVersion") or "?"), str(insight.get("summaryString") or "")))
    return out


def fetch_diagnostics(client, app_id, out_dir=None, details=False, max_versions=MAX_VERSIONS, max_logs=MAX_LOGS):
    """Returns {"versions": [...], "metrics": dict|None, "metrics_note": str, "errors": [...],
    "note": str}. With details, also writes diagnostics/*.json under out_dir and fetches call
    stacks and metrics; without, only the signatures are counted and nothing is written."""
    result = {"versions": [], "metrics": None, "metrics_note": "", "errors": [], "note": ""}
    failures = (LookupError, RuntimeError, ValueError, OSError)
    folder = os.path.join(out_dir, "diagnostics") if details and out_dir else None
    if folder:
        os.makedirs(folder, exist_ok=True)
    try:
        versions = live_versions(client, app_id, max_versions)
    except AccessError as error:
        result["errors"].append(f"Diagnose: {access_text(error)} {ROLE_HINT}")
        return result
    except failures as error:
        result["errors"].append(f"Diagnose (appStoreVersions): {one_line(error, 400)}")
        return result
    if not versions:
        result["note"] = "Noch keine Version im App Store: Apple liefert Diagnosedaten erst für live Versionen."
        return result
    for version in versions:
        entry = dict(version, counts={t: 0 for t in DIAGNOSTIC_TYPES}, signatures=[], logs={}, problems=[])
        result["versions"].append(entry)
        try:
            items, _ = client.pages(
                f"/v1/builds/{urllib.parse.quote(version['build_id'], safe='')}/diagnosticSignatures",
                {"fields[diagnosticSignatures]": "diagnosticType,signature,weight,insight", "limit": "200"},
                "diagnosticSignatures", MAX_SIGNATURES)
        except AccessError as error:
            result["errors"].append(f"Diagnose: {access_text(error)} {ROLE_HINT}")
            return result
        except failures as error:
            entry["problems"].append(f"Signaturen: {one_line(error, 300)}")
            result["errors"].append(f"Diagnose {version['version']} ({version['build']}): {one_line(error, 300)}")
            continue
        for item in items:
            a = _attributes(item)
            kind = str(a.get("diagnosticType") or "?")
            entry["counts"][kind] = entry["counts"].get(kind, 0) + 1
            weight = a.get("weight")
            insight = a.get("insight") or {}
            entry["signatures"].append({"id": str(item.get("id") or ""), "type": kind,
                                        "signature": no_surrogates(a.get("signature") or ""),
                                        "weight": weight if isinstance(weight, (int, float)) else 0,
                                        "direction": str(insight.get("direction") or "")})
        entry["signatures"].sort(key=lambda s: s["weight"], reverse=True)
        if not folder:
            continue
        stem = f"{file_part(version['version'])}-{file_part(version['build'])}"
        with open(os.path.join(folder, f"signatures-{stem}.json"), "w", encoding="utf-8") as handle:
            json.dump(items, handle, ensure_ascii=True, indent=1)
        for signature in entry["signatures"][:max_logs]:
            if not signature["id"]:
                continue
            try:
                document = client.get(
                    f"/v1/diagnosticSignatures/{urllib.parse.quote(signature['id'], safe='')}/logs",
                    {"limit": "10"}, "diagnosticLogs", accept=LOGS_ACCEPT)
            except AccessError as error:
                result["errors"].append(f"Diagnose: {access_text(error)} {ROLE_HINT}")
                return result
            except failures as error:
                entry["problems"].append(f"Protokoll {signature['id']}: {one_line(error, 300)}")
                continue
            name = f"log-{safe_id(signature['id'])}.json"
            with open(os.path.join(folder, name), "w", encoding="utf-8") as handle:
                json.dump(document, handle, ensure_ascii=True, indent=1)
            entry["logs"][signature["id"]] = {"file": f"diagnostics/{name}", "frames": call_stack_lines(document),
                                              "meta": log_meta(document)}
    if folder:
        try:
            metrics = client.get(f"/v1/apps/{urllib.parse.quote(str(app_id), safe='')}/perfPowerMetrics",
                                 {"filter[platform]": "IOS"}, "perfPowerMetrics", accept=METRICS_ACCEPT)
            result["metrics"] = metrics
            with open(os.path.join(folder, "metrics.json"), "w", encoding="utf-8") as handle:
                json.dump(metrics, handle, ensure_ascii=True, indent=1)
            if not metric_rows(metrics):
                result["metrics_note"] = "Apple hat noch keine Kennzahlen (braucht einige Tage und genug Nutzer)."
        except AccessError as error:
            result["errors"].append(f"Kennzahlen: {access_text(error)} {ROLE_HINT}")
        except LookupError:
            result["metrics_note"] = "Apple hat noch keine Kennzahlen (braucht einige Tage und genug Nutzer)."
        except failures as error:
            result["errors"].append(f"Kennzahlen: {one_line(error, 400)}")
    return result


def render_summary(result):
    """Counts only (the job summary is public): signatures per version and type, number of
    Apple's metric regressions. No signature text, no call stack."""
    out = ["## Diagnose der App-Store-Versionen", ""]
    if result.get("note"):
        out += [md_inline(result["note"], 300), ""]
    for message in result.get("errors") or []:
        out += [f"**Fehler:** {md_inline(message, 600)}", ""]
    if result.get("versions"):
        out += ["| Version | Build | Hänger | Schreiben | Start | Mehr Last |", "|---|---|---|---|---|---|"]
        for v in result["versions"]:
            rising = sum(1 for s in v["signatures"] if s["direction"] == "UP")
            out.append(f"| {md_inline(v['version'], 20)} | {md_inline(v['build'], 20)} | {v['counts'].get('HANGS', 0)} | "
                       f"{v['counts'].get('DISK_WRITES', 0)} | {v['counts'].get('LAUNCHES', 0)} | {rising} |")
        out.append("")
        out += ["Zahlen = wiederkehrende Muster (Signaturen), die Apple bei Nutzern gefunden hat; "
                "„Mehr Last“ = Muster, die laut Apple zunehmen. Abstürze liefert diese Schnittstelle nicht.", ""]
    if result.get("metrics") is not None:
        count = len(regressions(result["metrics"]))
        out += [f"Kennzahlen: {count} Verschlechterung(en) laut Apple." if count else "Kennzahlen: keine Verschlechterung laut Apple.", ""]
    elif result.get("metrics_note"):
        out += [md_inline(result["metrics_note"], 300), ""]
    return "\n".join(out)


def _number(value):
    if isinstance(value, (int, float)):
        return f"{value:.4g}"
    return "?"


def render_report(result):
    """diagnostics.md: everything, escaped (inside the encrypted file or the private artifact)."""
    out = ["# Diagnose der App-Store-Versionen", ""]
    if result.get("note"):
        out += [md_inline(result["note"], 300), ""]
    for message in result.get("errors") or []:
        out += [f"**Fehler:** {md_inline(message, 600)}", ""]
    for v in result.get("versions") or []:
        out += [f"## Version {md_inline(v['version'], 30)} (Build {md_inline(v['build'], 30)}, {md_inline(v['state'], 40)})", ""]
        out += ["Muster: " + ", ".join(f"{TYPE_NAMES.get(t, t)} {v['counts'].get(t, 0)}" for t in DIAGNOSTIC_TYPES), ""]
        for problem in v["problems"]:
            out += [f"- {md_inline(problem, 300)}"]
        for s in v["signatures"]:
            trend = {"UP": " · nimmt zu", "DOWN": " · nimmt ab"}.get(s["direction"], "")
            out += [f"### {TYPE_NAMES.get(s['type'], md_inline(s['type'], 30))} · Gewicht {_number(s['weight'])}{trend}", "",
                    md_inline(s["signature"], 300), ""]
            log = v["logs"].get(s["id"])
            if log:
                meta = log["meta"]
                facts = " · ".join(md_inline(f"{k} {meta[k]}", 80) for k in ("event", "osVersion", "deviceType",
                                                                                "writesCaused") if meta.get(k))
                if facts:
                    out += [facts, ""]
                if log["frames"]:
                    out += ["```"] + [line.replace("```", "'''")[:300] for line in log["frames"]] + ["```", ""]
                out += [f"Protokoll: `{log['file']}`", ""]
    if result.get("metrics") is not None:
        out += ["## Kennzahlen (Apple, Nutzer mit geteilten Analysedaten)", ""]
        found = regressions(result["metrics"])
        if found:
            out += ["Verschlechterungen laut Apple:", ""]
            out += [f"- {md_inline(c, 20)} / {md_inline(m, 60)} in {md_inline(ver, 20)}: {md_inline(text, 300)}"
                    for c, m, ver, text in found]
            out.append("")
        rows = metric_rows(result["metrics"])
        if rows:
            out += ["| Bereich | Kennzahl | Gerät | Perzentil | Vorversion | Neueste | Ziel |", "|---|---|---|---|---|---|---|"]
            for category, metric, unit, device, percentile, points in rows:
                latest = points[-1] if points else ("?", None, "")
                before = points[-2] if len(points) > 1 else ("–", None, "")
                out.append(f"| {md_inline(category, 20)} | {md_inline(metric, 60)} ({md_inline(unit, 20)}) | "
                           f"{md_inline(device, 40)} | {md_inline(PERCENTILES.get(percentile, percentile), 20)} | "
                           f"{md_inline(before[0], 20)}: {_number(before[1])} | {md_inline(latest[0], 20)}: "
                           f"{_number(latest[1])} | {md_inline(latest[2], 20)} |")
            out.append("")
    if result.get("metrics_note"):
        out += [md_inline(result["metrics_note"], 300), ""]
    return "\n".join(out)
