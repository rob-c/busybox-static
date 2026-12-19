#!/bin/sh
# Wrapper so the ledger self-test runs in the same sweep as every other suite
# (scripts/coverage.sh runs tests/*.sh and hands each one the binary; this test
# needs no binary at all, and ignores the argument).
#   ./tests/cov-ledger-selftest.sh [ignored-busybox]
exec python3 "$(dirname "$0")/cov-ledger-selftest.py"
