#!/bin/sh
case "$*" in
  *project/sodium/version*) printf '%s' '[{"id":"v1","version_number":"1"}]' ;;
  *version/v1*) printf '%s' '{"project_id":"AANobbMI","files":[{"filename":"sodium.jar","url":"https://example.test/sodium.jar","hashes":{"sha512":"abc","sha1":"def"},"size":3,"primary":true}],"dependencies":[]}' ;;
  *) exit 1 ;;
esac
