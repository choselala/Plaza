#!/bin/bash
# Double-click: builds and opens Plaza. Log: build.log (last line = EXIT code).
cd "$(dirname "$0")"
./build.sh > build.log 2>&1
echo "EXIT $?" >> build.log
tail -5 build.log
