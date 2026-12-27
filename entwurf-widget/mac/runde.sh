#!/bin/bash
# Round N of the widget proof: waits for entwurf-widget/mac/N.sh on this branch and runs it, so that one Mac serves all rounds.
N=$1
mkdir -p /tmp/probe/out
if [ -f /tmp/probe/ende ]; then exit 0; fi
limit=$(( $(date +%s) + ${WARTE:-540} ))
while :; do
  git fetch --quiet --depth 1 origin "$GITHUB_REF_NAME" && git checkout --quiet --force FETCH_HEAD
  if [ -f entwurf-widget/mac/ende ]; then touch /tmp/probe/ende; echo "Ende"; exit 0; fi
  if [ -f "entwurf-widget/mac/$N.sh" ]; then break; fi
  if [ "$(date +%s)" -ge "$limit" ]; then touch /tmp/probe/ende; echo "Keine Runde $N mehr"; exit 0; fi
  sleep 5
done
git log -1 --oneline
rm -rf /tmp/probe/out; mkdir -p /tmp/probe/out
start=$(date +%s)
python3 -c 'import subprocess, sys; sys.exit(subprocess.run(["bash", sys.argv[1]], timeout=int(sys.argv[2])).returncode)' \
  "entwurf-widget/mac/$N.sh" "${LANG_RUNDE:-900}" > /tmp/probe/out/runde.log 2>&1
echo "Runde $N: $(( $(date +%s) - start )) s, Ende mit $?" | tee -a /tmp/probe/out/runde.log
tail -60 /tmp/probe/out/runde.log
exit 0
