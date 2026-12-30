#!/usr/bin/env bash

mix run --no-start bin/changelogs/urls.exs

echo ""
echo "== Other useful commands:"
echo "  mix hex.audit"
echo "  mix hex.outdated --all"
