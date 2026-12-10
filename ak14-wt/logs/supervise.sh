#!/bin/zsh
# supervise.sh <lane> <model>: waits for the running lane, relaunches it on connection death (max 3), prints status lines.
lane=$1; model=$2; L=/Users/soumya/Developer/ak14-wt/logs
cd /Users/soumya/Developer/AK14
for attempt in 0 1 2 3; do
  while pgrep -f "cursor-agent --use.*$model" >/dev/null; do sleep 20; done
  log=$L/cursor-$lane.log; [ $attempt -gt 0 ] && log=$L/cursor-$lane-r$attempt.log
  if grep -q 'RetriableError\|Agent turn stopped\|ECONNRESET\|Connection lost' $log && ! grep -qi 'BUILD SUCCEEDED\|tests passed\|Implemented' <(tail -c 3000 $log); then
    [ $attempt -eq 3 ] && { echo "$lane: died 4 times, giving up"; exit 1; }
    echo "$lane: died (attempt $attempt), relaunching"
    { cat $L/brief-$lane.md; printf '\n\nRESUME: a previous run of this task was interrupted by a network error. Inspect `git status` and `git diff` to see what is already done, then continue and finish the remaining work. Do not redo completed parts.\n'; } > $L/brief-$lane-resume.md
    (cursor-agent -p --force --model $model "$(cat $L/brief-$lane-resume.md)" < /dev/null > $L/cursor-$lane-r$((attempt+1)).log 2>&1 &)
    sleep 15
  else
    echo "$lane: finished"; tail -c 1500 $log; exit 0
  fi
done
