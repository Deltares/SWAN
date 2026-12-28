#!/bin/bash
rm -f /tmp/build.log
cmake --build build > /tmp/build.log 2>&1