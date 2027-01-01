#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
packages="${1:?pass output directory of build.py}"
scratch="$(mktemp -d)"
trap 'rm -f "$scratch/proof"; rmdir "$scratch"' EXIT
swiftc -O -swift-version 6 -parse-as-library \
    Sources/SuisuiCore/Products/ProductWire.swift Sources/SuisuiCore/Products/*/*.swift \
    Sources/SuisuiCore/App/MeetingReview.swift Sources/SuisuiCore/App/MeetingReview+Workflow.swift \
    Tests/SuisuiCoreTests/MeetingReviewExample.swift \
    script/products/Proof.swift -o "$scratch/proof"
replies="$("$scratch/proof" "$packages")"
printf '%s\n' "$replies"
products=(agents evaluation graph harness loop model-router ontology orchestrator integrated)
for product in "${products[@]:0:8}"; do
    # Include the historical, pending, changed-source and replan scenarios.
    case "$product" in
        graph) count=9 ;;
        loop) count=8 ;;
        orchestrator) count=7 ;;
        ontology) count=5 ;;
        evaluation) count=4 ;;
        harness) count=3 ;;
        *) count=2 ;;
    esac
    [[ $(grep -c "^called $product$" <<<"$replies") == "$count" ]]
done
"$scratch/proof" workflow "$packages"
echo 'product,first_ns,p50_ns,p95_ns,p99_ns,ops_per_sec,max_rss_bytes'
for offset in 0 2 4 6 8; do
    for ((i=0; i<9; i++)); do
        product="${products[$(((i + offset) % 9))]}"
        "$scratch/proof" "$product"
        if [[ "$product" != integrated ]]; then
            python3 script/products/bench.py "$packages/$product/.build/release/$product" "contracts/$product/v1"
        fi
    done
done
