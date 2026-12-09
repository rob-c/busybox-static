#!/bin/bash
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CACHE="$ROOT/.cache"
mkdir -p "$CACHE"
while IFS='|' read -r name url subdir; do
	[[ -z "$name" || "$name" == \#* ]] && continue
	out="$CACHE/ts-${name}.tar.gz"
	if [[ -f "$out" ]]; then
		echo "cached $name"
		continue
	fi
	(
		if curl -fsSL --retry 2 -o "$out.tmp" "$url" 2>/dev/null; then
			mv "$out.tmp" "$out"
			echo "ok     $name"
		else
			rm -f "$out.tmp"
			echo "MISS   $name ($url)"
		fi
	) &
done < "$ROOT/grammar-manifest.txt"
wait
