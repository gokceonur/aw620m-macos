#!/bin/zsh
# Forgets the Input Monitoring decision for the app so the prompt appears again on next launch.
set -euo pipefail
tccutil reset ListenEvent com.gokce.aw620m
echo "Input Monitoring entry for com.gokce.aw620m reset"
