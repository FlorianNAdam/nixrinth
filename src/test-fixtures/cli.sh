#!/bin/sh
dir=${0%/*}
printf '%s\n' "$*" >> "$dir/calls"
if [ -f "$dir/launcher-running" ]; then
  printf '%s\n' '{"schemaVersion":1,"error":{"code":"launcher_running","message":"Modrinth App is using this application directory; close the launcher and try again"}}' >&2
  exit 1
fi
if [ -f "$dir/noise" ]; then
  printf '%s\n' 'Discord is disabled, clearing activity'
fi
if [ -f "$dir/fail" ]; then
  needle=$(cat "$dir/fail")
  case "$*" in
    *"$needle"*) exit 1 ;;
  esac
fi
instance="$dir/instances/id-1"
if [ "$2" = list ]; then
  if [ -d "$instance" ]; then
    printf '{"schemaVersion":1,"data":[{"id":"id-1","name":"Fabric Nix","path":"%s"}]}\n' "$instance"
  else
    printf '%s\n' '{"schemaVersion":1,"data":[]}'
  fi
elif [ "$2" = delete ]; then
  rm -rf "$instance"
  printf '{"schemaVersion":1,"data":{"instanceId":"%s","deleted":true}}\n' "$3"
else
  mkdir -p "$instance"
  printf '{"schemaVersion":1,"data":{"instanceId":"id-1","path":"%s"}}\n' "$instance"
fi
