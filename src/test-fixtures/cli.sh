#!/bin/sh
dir=${0%/*}
printf '%s\n' "$*" >> "$dir/calls"
if [ -f "$dir/launcher-running" ]; then
  attempts=0
  if [ -f "$dir/lock-attempts" ]; then
    attempts=$(cat "$dir/lock-attempts")
  fi
  attempts=$((attempts + 1))
  printf '%s' "$attempts" > "$dir/lock-attempts"
  if [ "$attempts" -ge 2 ]; then
    rm "$dir/launcher-running"
  fi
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
name="Fabric Nix"
if [ -f "$dir/instance-name" ]; then
  name=$(cat "$dir/instance-name")
fi
if [ "$2" = list ]; then
  if [ -d "$instance" ]; then
    printf '{"schemaVersion":1,"data":[{"id":"id-1","name":"%s","path":"%s"}]}\n' "$name" "$instance"
  else
    printf '%s\n' '{"schemaVersion":1,"data":[]}'
  fi
elif [ "$2" = delete ]; then
  rm -rf "$instance"
  printf '{"schemaVersion":1,"data":{"instanceId":"%s","deleted":true}}\n' "$3"
elif [ "$2" = edit ]; then
  previous=
  for argument in "$@"; do
    if [ "$previous" = "--name" ]; then
      printf '%s' "$argument" > "$dir/instance-name"
      name=$argument
    fi
    previous=$argument
  done
  printf '{"schemaVersion":1,"data":{"instanceId":"%s","name":"%s"}}\n' "$3" "$name"
elif [ "$2" = update ]; then
  mkdir -p "$instance"
  printf '%s' "Nixrinth | $name" > "$dir/instance-name"
  printf '{"schemaVersion":1,"data":{"instanceId":"id-1","path":"%s"}}\n' "$instance"
else
  mkdir -p "$instance"
  previous=
  for argument in "$@"; do
    if [ "$previous" = "--name" ]; then
      printf '%s' "$argument" > "$dir/instance-name"
      name=$argument
    fi
    previous=$argument
  done
  printf '{"schemaVersion":1,"data":{"instanceId":"id-1","path":"%s"}}\n' "$instance"
fi
