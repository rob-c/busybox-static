#!/usr/bin/env bash
# End-to-end complex LLM developer workflow test using ONLY busybox-static
# (zero host git, rg, fd, jq, yq, duckdb, mlr, just, ninja, difft, ast-grep).
set -euo pipefail

BB="${1:-./dist/darwin-arm64/bin/busybox}"
BB="$(cd "$(dirname "$BB")" && pwd)/$(basename "$BB")"
PASS=0
FAIL=0
TMP="$("$BB" mktemp -d /tmp/bb-e2e-wf.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

check_eq() {
	local name="$1" got="$2" want="$3"
	if [[ "$got" == "$want" ]]; then
		PASS=$((PASS + 1))
	else
		printf 'FAIL: %s: got [%s] want [%s]\n' "$name" "$got" "$want" >&2
		FAIL=$((FAIL + 1))
	fi
}

check_has() {
	local name="$1" got="$2" sub="$3"
	if [[ "$got" == *"$sub"* ]]; then
		PASS=$((PASS + 1))
	else
		printf 'FAIL: %s: missing [%s] in [%s]\n' "$name" "$sub" "$got" >&2
		FAIL=$((FAIL + 1))
	fi
}

echo "=== Complex LLM Dev Workflow E2E ($BB) ==="

# 1. Seed a polyglot repository (C, TS, Python, Protobuf, SQL, YAML, CSV, Justfile, Ninja)
mkdir -p "$TMP/repo/src" "$TMP/repo/api" "$TMP/repo/data" "$TMP/repo/config" "$TMP/repo/rules" "$TMP/repo/tests"
cat > "$TMP/repo/src/calc.c" <<'EOF'
#include <stdio.h>
int add(int a, int b) { return a + b; }
int mul(int a, int b) { return a * b; }
int main(void) { printf("%d\n", add(2, mul(3, 4))); return 0; }
EOF
cat > "$TMP/repo/src/app.ts" <<'EOF'
export interface Metric { name: string; value: number; }
export const normalize = (v: number) => v / 100;
export function summarize(ms: Metric[]): number { return ms.reduce((a, m) => a + m.value, 0); }
EOF
cat > "$TMP/repo/api/service.proto" <<'EOF'
syntax = "proto3";
message JobReq { string id = 1; }
service Worker { rpc RunJob (JobReq) returns (JobReq); }
EOF
cat > "$TMP/repo/api/schema.sql" <<'EOF'
CREATE TABLE jobs (id INT PRIMARY KEY, status TEXT);
CREATE VIEW failed_jobs AS SELECT * FROM jobs WHERE status = 'failed';
EOF
cat > "$TMP/repo/data/metrics.csv" <<'EOF'
service,latency_ms,status
auth,12.5,200
auth,45.0,500
search,8.2,200
search,11.4,200
billing,95.1,500
EOF
cat > "$TMP/repo/config/base.yml" <<'EOF'
# base config
defaults: &def
  retries: 3
  timeout: 30
service:
  <<: *def
  name: worker
  timeout: 15 # override
  tags:
    - core
    - v1
EOF
cat > "$TMP/repo/config/override.yml" <<'EOF'
service:
  timeout: 25
  region: us-east
EOF
cat > "$TMP/repo/justfile" <<'EOF'
set positional-arguments
build:
    @echo "build:ok"
test target="unit":
    @echo "test:{{target}}:$1"
EOF
cat > "$TMP/repo/build.ninja" <<'EOF'
rule copy
  command = cp $in $out
build out.txt: copy in.txt
EOF
printf 'hello-ninja\n' > "$TMP/repo/in.txt"

# 2. Hermetic Git init & commit (embedded libgit2)
(
	cd "$TMP/repo"
	"$BB" git init -q
	"$BB" git config user.name "Agent"
	"$BB" git config user.email "agent@local"
	"$BB" git add .
	"$BB" git commit -q -m "initial polyglot repo"
)
check_has "wf.git_log" "$("$BB" git -C "$TMP/repo" log --oneline)" "initial polyglot repo"

# 3. Discovery, Code Search, Symbol Indexing (fd, rg --json/--passthru, scc, outline, index, ast)
check_eq "wf.fd_count" "$("$BB" fd -t f . "$TMP/repo" | "$BB" wc -l | "$BB" tr -d ' ')" "10"
check_eq "wf.rg_json_jq" "$("$BB" rg --json 'normalize|RunJob' "$TMP/repo" | "$BB" jq -s '[.[] | select(.type=="match")] | length')" "2"
check_has "wf.rg_passthru" "$("$BB" rg --passthru 'mul' "$TMP/repo/src/calc.c")" "int add("
check_has "wf.rg_replace_braced" "$("$BB" rg -r '${2}+${1}' '([a-z]+) \+ ([a-z]+)' "$TMP/repo/src/calc.c")" "b+a"
check_has "wf.scc_ci" "$("$BB" scc --ci "$TMP/repo")" "TypeScript"
check_has "wf.outline_proto" "$("$BB" outline "$TMP/repo/api/service.proto")" "RunJob"
check_has "wf.outline_sql" "$("$BB" outline "$TMP/repo/api/schema.sql")" "failed_jobs"
"$BB" index -d "$TMP/repo.idx" build "$TMP/repo" >/dev/null
check_has "wf.index_sym_proto" "$("$BB" index -d "$TMP/repo.idx" sym Worker)" "service.proto"
check_has "wf.index_sym_sql" "$("$BB" index -d "$TMP/repo.idx" sym jobs)" "schema.sql"
check_has "wf.ast_def_ts" "$("$BB" ast def "$TMP/repo/src/app.ts" summarize)" "reduce"

# 4. Data, Config & Multi-Stage Lua Orchestration (yq, duckdb, mlr, gron, lua)
check_eq "wf.yq_merge" "$("$BB" yq '.service.retries' "$TMP/repo/config/base.yml")" "3"
check_eq "wf.yq_eval_all" "$("$BB" yq eval-all 'select(fileIndex == 0) * select(fileIndex == 1) | .service.region' "$TMP/repo/config/base.yml" "$TMP/repo/config/override.yml")" "us-east"
check_has "wf.duckdb_sql" "$("$BB" duckdb -csv -noheader -c "SELECT service, ROUND(AVG(latency_ms),1) FROM '$TMP/repo/data/metrics.csv' WHERE status=500 GROUP BY ALL ORDER BY service")" "billing,95.1"
check_has "wf.mlr_dsl" "$("$BB" mlr --c2j put 'begin { @n = 0 }; @n = @n + 1; $seq = @n; $svc = gsub($service, "auth", "authn")' "$TMP/repo/data/metrics.csv")" '"svc":"authn"'
check_has "wf.lua_multi" "$("$BB" lua -e '
  local s = bb.readfile("'"$TMP/repo/src/calc.c"'")
  local ast = bb.treesitter_sexp("c", s)
  local j = bb.jq(".service", "{\"service\":\"worker\"}")
  print((ast:find("function_definition") and "ok" or "bad") .. ":" .. j[1])
')" "ok:worker"

# 5. Checkpoint + Structural Refactor + Comment-Preserving YAML + Semantic Diff + Git Status
"$BB" checkpoint save --dir "$TMP/cp" "$TMP/repo/src/calc.c" >/dev/null
cp "$TMP/repo/src/calc.c" "$TMP/calc.orig.c"
"$BB" ast-grep run -l c -p 'add($A, $B)' -r 'add($B, $A)' -U "$TMP/repo/src/calc.c"
"$BB" yq -i '.service.tags += ["prod"]' "$TMP/repo/config/base.yml"
check_has "wf.yq_list_append_val" "$("$BB" yq -o json '.service.tags' "$TMP/repo/config/base.yml")" '"prod"'
check_has "wf.yq_list_append_cmt" "$(cat "$TMP/repo/config/base.yml")" "# base config"
check_has "wf.difft_changed" "$("$BB" difft --color=never "$TMP/calc.orig.c" "$TMP/repo/src/calc.c")" "add(mul(3, 4), 2)"
# Reformat-only copy should produce 0 syntactic changes via subtree hash fast-path
printf '#include <stdio.h>\nint add(int a,int b){\n  return a+b;\n}\nint mul(int a,int b){return a*b;}\nint main(void){printf("%%d\\n",add(2,mul(3,4)));return 0;}\n' > "$TMP/calc.reformat.c"
check_has "wf.difft_reformat_same" "$("$BB" difft --check-only "$TMP/calc.orig.c" "$TMP/calc.reformat.c")" "No syntactic changes"
check_eq "wf.git_status_dirty" "$("$BB" git -C "$TMP/repo" status --porcelain | "$BB" wc -l | "$BB" tr -d ' ')" "2"

# 6. Build/Task Runners + Ash Bashisms (just, ninja, ash arrays/maps/regex)
check_eq "wf.just_pos" "$("$BB" just -f "$TMP/repo/justfile" test e2e)" "test:e2e:e2e"
"$BB" ninja -C "$TMP/repo" >/dev/null
check_eq "wf.ninja_out" "$(cat "$TMP/repo/out.txt")" "hello-ninja"
check_eq "wf.ash_maps_arrays" "$("$BB" sh -c '
  declare -A cfg
  cfg[env]=prod
  cfg[ver]=2
  arr=(a b)
  arr+=(c d)
  [[ "rel-12-ok" =~ ^rel-([0-9]+)-([a-z]+)$ ]]
  echo "${cfg[env]}:${cfg[ver]}:${#cfg[@]}:${!cfg[@]}|${arr[3]}:${#arr[@]}|${BASH_REMATCH[1]}-${BASH_REMATCH[2]}"
')" "prod:2:2:env ver|d:4|12-ok"

echo "=== E2E SUMMARY: PASS=$PASS FAIL=$FAIL ==="
[[ "$FAIL" -eq 0 ]]
