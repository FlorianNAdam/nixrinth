#!/bin/sh
dir=${0%/*}
printf '%s\n' "$*" >> "$dir/calls"
if [ -f "$dir/noise" ]; then
  printf '%s\n' 'Discord is disabled, clearing activity'
fi
if [ -f "$dir/fail" ]; then
  needle=$(cat "$dir/fail")
  case "$*" in
    *"$needle"*) exit 1 ;;
  esac
fi
if [ "$2" = list ]; then
  if [ -f "$dir/state.json" ]; then
    printf '%s\n' '{"schemaVersion":1,"data":[{"id":"id-1","name":"Fabric Nix"}]}'
  else
    printf '%s\n' '{"schemaVersion":1,"data":[]}'
  fi
else
  printf '%s\n' '{"schemaVersion":1,"data":{"instanceId":"id-1"}}'
fi
