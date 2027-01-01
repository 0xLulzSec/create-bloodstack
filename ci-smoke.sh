#!/usr/bin/env bash
# CI smoke for create-bloodstack: this package is a CLI scaffolder,
# not a library, so the smoke builds the binary, scaffolds every
# template into a temp directory, and proves each generated app
# checks, tests, and runs. Negative cases pin the safety contract:
# traversal names, a symlinked target, an occupied target, a root
# --dir spelling, and a dry run that writes nothing.
set -u
export PATH="$HOME/.blood/bin:$PATH"
BLOOD_BIN="${BLOOD_BIN:-blood}"
cd "$(dirname "$0")" || exit 1
TMP="$(mktemp -d /tmp/create-bloodstack-smoke.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT
fails=0
executed=0
expect_rc() { # wanted label command...
  local want="$1" label="$2"; shift 2
  executed=$((executed+1))
  "$@" > "$TMP/out.txt" 2> "$TMP/err.txt"
  local rc=$?
  if [ "$rc" -ne "$want" ]; then
    echo "SMOKE FAIL: $label: exit $rc, want $want"
    cat "$TMP/out.txt" "$TMP/err.txt"
    fails=$((fails+1))
  else
    echo "ok: $label (exit $rc)"
  fi
}
assert_file() { # path label
  executed=$((executed+1))
  if [ ! -f "$1" ]; then
    echo "SMOKE FAIL: $2: missing $1"
    fails=$((fails+1))
  fi
}

# Start a generated full app as a real HTTP server on $2 (extra env
# assignments in $3..), curl the routes, then kill the whole
# process group. CREATE01: "full" must serve, not just print.
serve_and_probe() { # appdir port [env assignments...]
  local appdir="$1" port="$2"; shift 2
  (cd "$appdir" && exec setsid env "$@" PORT="$port" \
    timeout 120 "$BLOOD_BIN" run) > "$TMP/server.log" 2>&1 &
  local pid=$!
  local i=0
  while [ $i -lt 100 ]; do
    curl -s -o /dev/null "http://127.0.0.1:$port/health" && break
    sleep 0.5; i=$((i+1))
  done
  local rc=0
  probe() { # label url want_substring [curl args...]
    local label="$1" url="$2" want="$3"; shift 3
    executed=$((executed+1))
    if ! curl -s -i "$@" "$url" > "$TMP/probe.txt" \
        || ! grep -q "$want" "$TMP/probe.txt"; then
      echo "SMOKE FAIL: http probe $label"
      cat "$TMP/probe.txt" "$TMP/server.log"
      fails=$((fails+1)); rc=1
    else
      echo "ok: http probe $label"
    fi
  }
  probe "health 200" "http://127.0.0.1:$port/health" 'HTTP/1.1 200 OK'
  probe "health json" "http://127.0.0.1:$port/health" '"ok":true'
  probe "security header sent" "http://127.0.0.1:$port/health" \
    'x-content-type-options: nosniff'
  probe "home page" "http://127.0.0.1:$port/" 'Your new application is running'
  probe "items json" "http://127.0.0.1:$port/api/items" 'First item'
  probe "static css" "http://127.0.0.1:$port/public/style.css" \
    'content-type: text/css'
  probe "unknown 404" "http://127.0.0.1:$port/nope" 'HTTP/1.1 404'
  probe "post 405" "http://127.0.0.1:$port/health" 'HTTP/1.1 405' -X POST
  probe "encoded script path escaped" \
    "http://127.0.0.1:$port/%3Cscript%3Ealert(1)%3C/script%3E" 'HTTP/1.1 404'
  executed=$((executed+1))
  if grep -q '<script>alert' "$TMP/probe.txt"; then
    echo "SMOKE FAIL: reflected script unescaped over HTTP"
    fails=$((fails+1)); rc=1
  fi
  probe "traversal not served" \
    "http://127.0.0.1:$port/public/../.env" 'HTTP/1.1 404' --path-as-is
  kill -TERM -- "-$pid" 2>/dev/null || kill "$pid" 2>/dev/null
  wait "$pid" 2>/dev/null
  grep -q 'listening on http://127.0.0.1:' "$TMP/server.log" || rc=1
  cat "$TMP/server.log" > "$TMP/out.txt"
  return $rc
}

# Build the CLI the way the README describes.
build_cli() { timeout 300 "$BLOOD_BIN" build --release -o "$TMP/create-bloodstack"; }
expect_rc 0 "blood build --release" build_cli
BIN="$TMP/create-bloodstack"

expect_rc 0 "--version" "$BIN" --version
grep -qx 'create-bloodstack 0.2.0' "$TMP/out.txt" \
  || { echo "SMOKE FAIL: --version output"; cat "$TMP/out.txt"; fails=$((fails+1)); }
expect_rc 0 "--list-templates" "$BIN" --list-templates
grep -q 'minimal' "$TMP/out.txt" && grep -q 'api' "$TMP/out.txt" \
  && grep -q 'full' "$TMP/out.txt" \
  || { echo "SMOKE FAIL: --list-templates output"; cat "$TMP/out.txt"; fails=$((fails+1)); }

# Scaffold every template and prove the generated app is green:
# blood check, blood test (with at least one executed test), and
# blood run. This is the README promise, pinned.
for template in minimal api full; do
  app="smoke-$template"
  expect_rc 0 "scaffold $template" \
    "$BIN" "$app" --template "$template" --dir "$TMP/apps"
  assert_file "$TMP/apps/$app/package.blood" "$template package.blood"
  assert_file "$TMP/apps/$app/main.blood" "$template main.blood"
  assert_file "$TMP/apps/$app/.env.example" "$template .env.example"
  executed=$((executed+1))
  if grep -rq '__NAME__\|__PKG__\|__TEMPLATE__' "$TMP/apps/$app"; then
    echo "SMOKE FAIL: $template left a placeholder unsubstituted"
    grep -rn '__NAME__\|__PKG__\|__TEMPLATE__' "$TMP/apps/$app"
    fails=$((fails+1))
  fi
  run_check() { (cd "$TMP/apps/$app" && timeout 300 "$BLOOD_BIN" check); }
  expect_rc 0 "generated $template blood check" run_check
  run_test() { (cd "$TMP/apps/$app" && timeout 300 "$BLOOD_BIN" test); }
  expect_rc 0 "generated $template blood test" run_test
  executed=$((executed+1))
  grep -Eq 'executed=[1-9][0-9]* passed=[1-9][0-9]* failed=0' "$TMP/out.txt" \
    || { echo "SMOKE FAIL: generated $template test summary"; cat "$TMP/out.txt"; fails=$((fails+1)); }
  if [ "$template" = full ]; then
    # Full is a server now: it must answer HTTP, not exit.
    expect_rc 0 "generated full blood run serves http" \
      serve_and_probe "$TMP/apps/$app" 18099
  else
    run_app() { (cd "$TMP/apps/$app" && timeout 300 "$BLOOD_BIN" run); }
    expect_rc 0 "generated $template blood run" run_app
  fi
  grep -q "$app" "$TMP/out.txt" \
    || { echo "SMOKE FAIL: generated $template run output"; cat "$TMP/out.txt"; fails=$((fails+1)); }
done
assert_file "$TMP/apps/smoke-full/public/style.css" "full public/style.css"
assert_file "$TMP/apps/smoke-api/handlers.blood" "api handlers.blood"

# Dry run writes nothing.
expect_rc 0 "dry-run" "$BIN" ghost-app --template full --dir "$TMP/apps" --dry-run
executed=$((executed+1))
[ ! -e "$TMP/apps/ghost-app" ] \
  || { echo "SMOKE FAIL: dry-run wrote ghost-app"; fails=$((fails+1)); }

# Full template secret handling: a real random secret in the
# gitignored .env (mode 0600), a loud placeholder in .env.example,
# the secret never printed, and a different secret per scaffold.
assert_file "$TMP/apps/smoke-full/.env" "full .env generated"
executed=$((executed+1))
[ "$(stat -c %a "$TMP/apps/smoke-full/.env")" = "600" ] \
  || { echo "SMOKE FAIL: full .env mode is not 600"; fails=$((fails+1)); }
grep -qx '.env' "$TMP/apps/smoke-full/.gitignore" \
  || { echo "SMOKE FAIL: .env not gitignored"; fails=$((fails+1)); }
grep -q 'WARNING' "$TMP/apps/smoke-full/.env.example" \
  && grep -q 'change-me-in-production' "$TMP/apps/smoke-full/.env.example" \
  || { echo "SMOKE FAIL: .env.example placeholder warning"; fails=$((fails+1)); }
secret1="$(sed -n 's/^SESSION_SECRET=//p' "$TMP/apps/smoke-full/.env")"
executed=$((executed+1))
[ "${#secret1}" -eq 64 ] && [ "$secret1" != "change-me-in-production" ] \
  || { echo "SMOKE FAIL: generated secret shape"; fails=$((fails+1)); }
expect_rc 0 "scaffold full again for secret comparison" \
  "$BIN" smoke-full2 --template full --dir "$TMP/apps"
executed=$((executed+1))
if grep -q "$secret1" "$TMP/out.txt" "$TMP/err.txt"; then
  echo "SMOKE FAIL: secret printed by scaffold"
  fails=$((fails+1))
fi
secret2="$(sed -n 's/^SESSION_SECRET=//p' "$TMP/apps/smoke-full2/.env")"
executed=$((executed+1))
[ "${#secret2}" -eq 64 ] && [ "$secret1" != "$secret2" ] \
  || { echo "SMOKE FAIL: secrets not unique per scaffold"; fails=$((fails+1)); }
unset secret1 secret2
# The production sqlite DATABASE_URL default is a documented
# decision in the generated app, not a silent one.
executed=$((executed+1))
grep -q 'sqlite' "$TMP/apps/smoke-full/README.md" \
  && grep -q 'DATABASE_URL' "$TMP/apps/smoke-full/README.md" \
  && grep -q 'deliberate' "$TMP/apps/smoke-full/config.blood" \
  && grep -q 'set a real DATABASE_URL' "$TMP/apps/smoke-full/.env.example" \
  || { echo "SMOKE FAIL: sqlite production decision not documented"; fails=$((fails+1)); }
# Generated full config: production refuses the placeholder even
# though .env holds a real secret (process env wins), and runs
# with the generated .env secret.
run_prod_placeholder() {
  (cd "$TMP/apps/smoke-full" && APP_ENV=production \
    SESSION_SECRET=change-me-in-production timeout 300 "$BLOOD_BIN" run)
}
expect_rc 1 "generated full production placeholder refused" run_prod_placeholder
expect_rc 0 "generated full production with generated secret serves" \
  serve_and_probe "$TMP/apps/smoke-full" 18100 APP_ENV=production
# Production detection fails closed on spelling variants, and
# weak-secret shapes (uppercase placeholder, exact repetition)
# are refused, not merely warned about.
run_prod_case() {
  (cd "$TMP/apps/smoke-full" && APP_ENV=Production \
    SESSION_SECRET=change-me-in-production timeout 300 "$BLOOD_BIN" run)
}
expect_rc 1 "generated full Production placeholder refused" run_prod_case
run_prod_alias() {
  (cd "$TMP/apps/smoke-full" && APP_ENV=prod \
    SESSION_SECRET=change-me-in-production timeout 300 "$BLOOD_BIN" run)
}
expect_rc 1 "generated full prod placeholder refused" run_prod_alias
run_weak_upper() {
  (cd "$TMP/apps/smoke-full" && APP_ENV=production \
    SESSION_SECRET=CHANGE-ME-IN-PRODUCTION-0123456789 timeout 300 "$BLOOD_BIN" run)
}
expect_rc 1 "generated full uppercase placeholder refused" run_weak_upper
run_weak_repeat() {
  (cd "$TMP/apps/smoke-full" && APP_ENV=production \
    SESSION_SECRET=0123456789abcdef0123456789abcdef timeout 300 "$BLOOD_BIN" run)
}
expect_rc 1 "generated full repetitive secret refused" run_weak_repeat

# Argument parsing: duplicates and flag-swallowing are errors,
# -- ends options, action flags validate in any order.
# The dry-run flag after -- is positional, so this is an error:
expect_rc 1 "flag after double dash is positional" "$BIN" -- dash-app --dry-run
expect_rc 0 "dashdash before name only" "$BIN" dash-app --dry-run --
expect_rc 0 "-t= form dry-run" "$BIN" eq-app -t=api --dry-run
expect_rc 1 "duplicate template refused" \
  "$BIN" app1 --template api --template full --dry-run
expect_rc 1 "duplicate dir refused" "$BIN" app1 --dir a --dir b --dry-run
expect_rc 1 "dir does not swallow flag" "$BIN" app1 --dir --dry-run
expect_rc 1 "help with unknown after refused" "$BIN" --help --unknown
expect_rc 1 "help with unknown before refused" "$BIN" --unknown --help
expect_rc 1 "conflicting actions refused" "$BIN" --version --help
expect_rc 1 "double dash help is a name" "$BIN" -- --help

# Negative cases: every one must exit nonzero and write nothing new.
expect_rc 1 "traversal name refused" "$BIN" ../evil --dir "$TMP/apps"
expect_rc 1 "absolute name refused" "$BIN" /abs/path --dir "$TMP/apps"
expect_rc 1 "template traversal refused" \
  "$BIN" app1 --template ../full --dir "$TMP/apps"
expect_rc 1 "reserved name refused" "$BIN" loop --dir "$TMP/apps"
expect_rc 1 "windows device name refused" "$BIN" con --dir "$TMP/apps"
expect_rc 1 "root --dir spelling refused" "$BIN" app1 --dir // --dry-run
expect_rc 1 "second scaffold refused (occupied)" \
  "$BIN" smoke-api --template api --dir "$TMP/apps"

# A symlinked target pointing at an empty directory outside the
# chosen parent must be refused, and the outside stays empty.
mkdir -p "$TMP/parent" "$TMP/outside-empty"
ln -s "$TMP/outside-empty" "$TMP/parent/link-app"
expect_rc 1 "symlinked target refused" "$BIN" link-app --dir "$TMP/parent"
executed=$((executed+1))
[ -z "$(ls -A "$TMP/outside-empty")" ] \
  || { echo "SMOKE FAIL: scaffold wrote through the symlink"; ls -la "$TMP/outside-empty"; fails=$((fails+1)); }

# A symlinked ancestor in the --dir chain is refused too: the
# parent itself, and a mid-chain component with nonexistent
# components below it that must not be created through the link.
ln -s "$TMP/outside-empty" "$TMP/linkdir"
expect_rc 1 "symlinked parent refused" "$BIN" anc-app --dir "$TMP/linkdir"
expect_rc 1 "symlinked mid-chain ancestor refused" \
  "$BIN" anc-app --dir "$TMP/linkdir/deep/deeper"
expect_rc 1 "symlinked parent dry-run refused" \
  "$BIN" anc-app --dir "$TMP/linkdir" --dry-run
executed=$((executed+1))
[ -z "$(ls -A "$TMP/outside-empty")" ] \
  || { echo "SMOKE FAIL: scaffold wrote through ancestor symlink"; ls -la "$TMP/outside-empty"; fails=$((fails+1)); }
expect_rc 1 "literal tilde parent refused" "$BIN" app1 --dir '~/apps' --dry-run

# A dry run validates the target exactly like a real run: a
# symlinked or occupied target is refused, not previewed.
expect_rc 1 "symlinked target dry-run refused" \
  "$BIN" link-app --dir "$TMP/parent" --dry-run
expect_rc 1 "occupied target dry-run refused" \
  "$BIN" smoke-api --template api --dir "$TMP/apps" --dry-run
long_dir="$(printf 'a/%.0s' $(seq 1 2100))"
expect_rc 1 "overlong dir refused" "$BIN" app1 --dir "$long_dir" --dry-run
unset long_dir

# A staging leftover from a killed run is stepped around: the
# retry succeeds, the leftover is neither reused nor deleted,
# and no new staging directory remains.
mkdir -p "$TMP/apps/.retry-app.create-bloodstack-staging"
printf 'SESSION_SECRET=fake-fragment-not-a-real-secret\n' \
  > "$TMP/apps/.retry-app.create-bloodstack-staging/.env"
expect_rc 0 "scaffold steps around staging leftover" \
  "$BIN" retry-app --template full --dir "$TMP/apps"
assert_file "$TMP/apps/retry-app/.env" "retry-app .env generated"
assert_file "$TMP/apps/.retry-app.create-bloodstack-staging/.env" \
  "staging leftover untouched"
executed=$((executed+1))
[ ! -e "$TMP/apps/.retry-app.create-bloodstack-staging-1" ] \
  || { echo "SMOKE FAIL: staging directory left behind"; fails=$((fails+1)); }

# Round 6 mode/ancestor/root residuals. A permissive umask must
# not leave group/other-writable directories around the secret:
# created parents, the app directory, and its subdirectories
# are capped at 0755.
assert_no_shared_write() { # path label
  executed=$((executed+1))
  local m
  m="$(stat -c %a "$1")"
  if [ $((8#$m & 18)) -ne 0 ]; then
    echo "SMOKE FAIL: $2: mode $m is group/other-writable"
    fails=$((fails+1))
  fi
}
scaffold_umask0() {
  (umask 000; "$BIN" umask-app --template full --dir "$TMP/umask-parent/sub")
}
expect_rc 0 "scaffold under umask 0" scaffold_umask0
assert_no_shared_write "$TMP/umask-parent" "umask0 parent"
assert_no_shared_write "$TMP/umask-parent/sub" "umask0 sub-parent"
assert_no_shared_write "$TMP/umask-parent/sub/umask-app" "umask0 app dir"
assert_no_shared_write "$TMP/umask-parent/sub/umask-app/public" "umask0 public dir"
executed=$((executed+1))
[ "$(stat -c %a "$TMP/umask-parent/sub/umask-app/.env")" = "600" ] \
  || { echo "SMOKE FAIL: umask0 .env mode is not 600"; fails=$((fails+1)); }

# A pre-existing empty target keeps its stricter mode through
# the staging rename; a looser one is capped, never widened.
mkdir -p "$TMP/pre700/private-app" "$TMP/pre777/loose-app"
chmod 700 "$TMP/pre700/private-app"
chmod 777 "$TMP/pre777/loose-app"
expect_rc 0 "scaffold into pre-existing 0700 target" \
  "$BIN" private-app --template full --dir "$TMP/pre700"
executed=$((executed+1))
[ "$(stat -c %a "$TMP/pre700/private-app")" = "700" ] \
  || { echo "SMOKE FAIL: pre-existing 0700 target widened to $(stat -c %a "$TMP/pre700/private-app")"; fails=$((fails+1)); }
expect_rc 0 "scaffold into pre-existing 0777 target" \
  "$BIN" loose-app --dir "$TMP/pre777"
assert_no_shared_write "$TMP/pre777/loose-app" "pre-existing 0777 target capped"

# A world-writable ancestor without the sticky bit is refused
# (anyone could swap staging/target entries in it), in a dry
# run too; a sticky world-writable ancestor stays usable. The
# implicit working directory is checked the same way.
mkdir -p "$TMP/ww-parent" "$TMP/sticky-parent"
chmod 777 "$TMP/ww-parent"
chmod 1777 "$TMP/sticky-parent"
expect_rc 1 "world-writable parent refused" \
  "$BIN" ww-app --template full --dir "$TMP/ww-parent"
expect_rc 1 "world-writable parent dry-run refused" \
  "$BIN" ww-app --dir "$TMP/ww-parent" --dry-run
executed=$((executed+1))
[ -z "$(ls -A "$TMP/ww-parent")" ] \
  || { echo "SMOKE FAIL: scaffold wrote into world-writable parent"; ls -la "$TMP/ww-parent"; fails=$((fails+1)); }
expect_rc 0 "sticky world-writable parent accepted" \
  "$BIN" sticky-app --template full --dir "$TMP/sticky-parent"
scaffold_ww_cwd() { (cd "$TMP/ww-parent" && "$BIN" cwd-app --dir .); }
expect_rc 1 "world-writable cwd refused" scaffold_ww_cwd
scaffold_sticky_cwd() { (cd "$TMP/sticky-parent" && "$BIN" cwd-app --dir .); }
expect_rc 0 "sticky cwd accepted" scaffold_sticky_cwd

# The root guard is physical: a relative parent landing on the
# filesystem root through the cwd is refused like a spelling.
dry_root_cwd() { (cd / && "$BIN" r6-root-app --dir . --dry-run); }
expect_rc 1 "root via cwd dry-run refused" dry_root_cwd
dry_root_parent() { (cd /tmp && "$BIN" r6-root-app --dir .. --dry-run); }
expect_rc 1 "root via dotdot dry-run refused" dry_root_parent
dry_tmp_control() { (cd /tmp && "$BIN" r6-root-control-app --dir ../tmp --dry-run); }
expect_rc 0 "dotdot back into tmp dry-run accepted" dry_tmp_control

# Dry-run divergence guards: a missing component plus ".."
# landing on a symlink is refused in preview exactly like the
# real run, every staging candidate taken fails the preview,
# and a bidi formatting control in --dir is refused.
mkdir -p "$TMP/r7-real"
ln -s "$TMP/r7-real" "$TMP/r7-link"
expect_rc 1 "dry-run missing dotdot symlink refused" \
  "$BIN" r7-app --dir "$TMP/r7-missing/../r7-link" --dry-run
executed=$((executed+1))
[ ! -e "$TMP/r7-missing" ] \
  || { echo "SMOKE FAIL: dry run created the missing component"; fails=$((fails+1)); }
mkdir -p "$TMP/r7-parent"
for i in $(seq 0 99); do
  if [ "$i" -eq 0 ]; then
    mkdir "$TMP/r7-parent/.r7-app.create-bloodstack-staging"
  else
    mkdir "$TMP/r7-parent/.r7-app.create-bloodstack-staging-$i"
  fi
done
expect_rc 1 "dry-run staging exhausted refused" \
  "$BIN" r7-app --dir "$TMP/r7-parent" --dry-run
expect_rc 1 "bidi control in dir refused" \
  "$BIN" r7-app --dir "$(printf '%s/p\342\200\256gnp' "$TMP")" --dry-run

# Round 8: the target and staging candidates fold through a
# missing component plus ".." in a dry run too (an occupied
# landing spot and exhausted staging refuse the preview), an
# overlong component hidden behind a missing prefix and an
# invisible format control in --dir are refused.
mkdir -p "$TMP/r8-cwd/r8-app"
touch "$TMP/r8-cwd/r8-app/keep.txt"
dry_r8_occupied() { (cd "$TMP/r8-cwd" && "$BIN" r8-app --dir "missing/.." --dry-run); }
expect_rc 1 "dry-run missing dotdot occupied target refused" dry_r8_occupied
mkdir -p "$TMP/r8-staging"
for i in $(seq 0 99); do
  if [ "$i" -eq 0 ]; then
    mkdir "$TMP/r8-staging/.r8-app.create-bloodstack-staging"
  else
    mkdir "$TMP/r8-staging/.r8-app.create-bloodstack-staging-$i"
  fi
done
dry_r8_staging() { (cd "$TMP/r8-staging" && "$BIN" r8-app --dir "missing/.." --dry-run); }
expect_rc 1 "dry-run missing dotdot staging exhausted refused" dry_r8_staging
executed=$((executed+1))
[ ! -e "$TMP/r8-cwd/missing" ] && [ ! -e "$TMP/r8-staging/missing" ] \
  || { echo "SMOKE FAIL: dry run created the missing component"; fails=$((fails+1)); }
LONG_SEGMENT="$(printf 'b%.0s' $(seq 1 300))"
expect_rc 1 "overlong dir segment behind missing refused" \
  "$BIN" r8-app --dir "missing/$LONG_SEGMENT" --dry-run
expect_rc 1 "invisible format control in dir refused" \
  "$BIN" r8-app --dir "$(printf '%s/p\342\200\213x' "$TMP")" --dry-run
expect_rc 1 "line separator in dir refused" \
  "$BIN" r8-app --dir "$(printf '%s/p\342\200\250x' "$TMP")" --dry-run

# Round 9: a creation parent with no write bit for anyone
# (0555, like /proc and /sys) refuses the dry-run preview
# exactly like the real run, instead of previewing a scaffold
# that cannot be created there; nothing is written either way.
mkdir -p "$TMP/r9-ro"
chmod 555 "$TMP/r9-ro"
expect_rc 1 "dry-run read-only parent refused" \
  "$BIN" r9-app --dir "$TMP/r9-ro" --dry-run
expect_rc 1 "real read-only parent refused" \
  "$BIN" r9-app --dir "$TMP/r9-ro"
expect_rc 1 "dry-run missing chain under read-only parent refused" \
  "$BIN" r9-app --dir "$TMP/r9-ro/sub" --dry-run
executed=$((executed+1))
[ -z "$(ls -A "$TMP/r9-ro")" ] \
  || { echo "SMOKE FAIL: read-only parent was written into"; ls -la "$TMP/r9-ro"; fails=$((fails+1)); }
chmod 755 "$TMP/r9-ro"

# Round 10: a creation parent where write and execute never
# share a permission class (0120: owner execute, group write)
# cannot hold the staging sibling for anyone, yet inspection
# through the owner's execute bit let a dry run preview
# success the real run could not deliver. Both refuse now,
# including a missing chain under it; nothing is written.
mkdir -p "$TMP/r10-disjoint"
chmod 120 "$TMP/r10-disjoint"
expect_rc 1 "dry-run disjoint write/execute parent refused" \
  "$BIN" r10-app --dir "$TMP/r10-disjoint" --dry-run
expect_rc 1 "real disjoint write/execute parent refused" \
  "$BIN" r10-app --dir "$TMP/r10-disjoint"
expect_rc 1 "dry-run missing chain under disjoint parent refused" \
  "$BIN" r10-app --dir "$TMP/r10-disjoint/sub" --dry-run
chmod 755 "$TMP/r10-disjoint"
executed=$((executed+1))
[ -z "$(ls -A "$TMP/r10-disjoint")" ] \
  || { echo "SMOKE FAIL: disjoint parent was written into"; ls -la "$TMP/r10-disjoint"; fails=$((fails+1)); }

echo "create-bloodstack smoke: executed=$executed failure(s)=$fails"
[ "$executed" -ge 1 ] && [ "$fails" -eq 0 ]
