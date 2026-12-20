#!/bin/bash
# Double-click in Finder to share a folder with The Den. Asks for the folder the first time.
cd "$(dirname "$0")" || exit 1
if ! command -v python3 >/dev/null; then
  echo "Python 3 is needed. Get it from https://www.python.org/downloads/, then open this again."
  read -r -p "Press Return to close."
  exit 1
fi
python3 filora_server.py "$@" || read -r -p "Press Return to close."
