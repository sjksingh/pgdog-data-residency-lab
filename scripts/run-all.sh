#!/usr/bin/env bash
# Run every test and save the output under results/. Assumes `docker compose up -d` is done.
source "$(dirname "$0")/lib.sh"
mkdir -p results
for s in 01-routing 02-data-model 03-update-bug 04-region-down 05-load; do
  echo ">> $s"; bash "scripts/$s.sh" | tee "results/$s.txt"
done
