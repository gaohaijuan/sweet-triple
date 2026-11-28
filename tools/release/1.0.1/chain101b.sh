#!/bin/bash
S=/tmp/claude-1100/-home-dev-Color-Pause/8a07d38c-82ef-4d9c-9640-4f6bceb40b8b/scratchpad; F='^\s*+\|CategoryInfo\|FullyQualified\|^所在位置\|^ *$\|ProgressPreference\|^At C:\|name of\|cmdlet, function\|that the path'
for n in qa101b qa101v cand101b cand101v deps101 build101; do /tmp/sweetwin/bin/r9.sh $S/$n.ps1 2400 | grep -v "$F" | cut -c1-260 > /tmp/sweetwin/$n.out.tmp; mv /tmp/sweetwin/$n.out.tmp /tmp/sweetwin/$n.out; echo "== $n"; cat /tmp/sweetwin/$n.out; if grep -q "^STOP" /tmp/sweetwin/$n.out; then echo "CHAIN101 STOP: $n"; exit 1; fi; done
echo CHAIN101 END
