#!/bin/sh
dir=${0%/*}
printf '%s\n' "$*" >> "$dir/calls"
if [ "$2" = list ]; then
  if [ -f "$dir/state.json" ]; then
    printf '%s\n' '{"schemaVersion":1,"data":[{"id":"id-1","name":"Fabric Nix"}]}'
  else
    printf '%s\n' '{"schemaVersion":1,"data":[]}'
  fi
elif [ "$2" = update ] && [ -f "$dir/fail" ]; then
  exit 1
else
  printf '%s\n' '{"schemaVersion":1,"data":{"instanceId":"id-1"}}'
fi
