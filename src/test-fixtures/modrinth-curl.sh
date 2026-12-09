#!/bin/sh
dir=${0%/*}
case "$*" in
  *project/sodium/version*) printf '%s' '[{"id":"new","version_number":"new"},{"id":"root","version_number":"1.0"}]' ;;
  *project/fabric-api/version*) printf '%s' '[{"id":"dep","version_number":"2.0"}]' ;;
  *project/1vrSzlao/version*) printf '%s' '[]' ;;
  *project/1vrSzlao*)
    if [ -f "$dir/supports-fabric" ]; then
      printf '%s' '{"loaders":["fabric"]}'
    else
      printf '%s' '{"loaders":["forge","neoforge"]}'
    fi ;;
  *version/root*) printf '%s' '{"project_id":"sodium","files":[],"dependencies":[{"project_id":"fabric-api","dependency_type":"required"},{"project_id":"1vrSzlao","dependency_type":"required"},{"project_id":"optional","dependency_type":"optional"}]}' ;;
  *version/dep*) printf '%s' '{"project_id":"fabric-api","files":[],"dependencies":[]}' ;;
  *) exit 1 ;;
esac
