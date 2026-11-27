#!/usr/bin/env bash
# ai-generated: 100% - Codex extended the course skeleton with a measured gate, nginx shadow and change records.
# Run from this repository's root. The checker passes URLs for the lab's own Compose project.
#
#   ./deploy.sh <candidate image reference>          # e.g. ghcr.io/swasik/svcdesk-v2-seeded:2.1.0-rc.1
#
# Exit status (R-15): 0 = promoted, 3 = rolled back; 1 = the script failed (a run without an outcome).
#
# Run by the course (itsmlab release 6, itsmlab verify 6, the grader): inside the checker image, on your stack's
# network, with stdin at end-of-file and every variable of R-13 set. Run by hand: on your machine against the stack
# you started with `docker compose -f release/compose.yml up -d --wait`, with the defaults below. By hand it needs
# bash 4 or newer, curl, jq, yq v4 (https://github.com/mikefarah/yq) and docker with Compose v2, as the checker
# image has; nothing else. It never reads stdin: nobody is there to answer (R-12).
set -euo pipefail

if [ -z "${BASH_VERSINFO:-}" ] || [ "${BASH_VERSINFO[0]}" -lt 4 ]; then
  echo "deploy.sh: needs bash 4 or newer (macOS ships 3.2: brew install bash, or run it with itsmlab release 6)" >&2
  exit 1
fi

# --- arguments ----------------------------------------------------------------------------------------------------
if [[ $# -ne 1 || -z ${1:-} || $1 == -* ]]; then
  echo "usage: ./deploy.sh <candidate image reference>" >&2
  exit 1
fi
CANDIDATE=$1                               # the reference exactly as given: it goes into CHANGE.md verbatim (R-25)

# --- environment (R-13); the defaults are for running by hand -----------------------------------------------------
# COMPOSE_FILE: the course sets your stack plus its override; use `docker compose` without -f and -p.
export COMPOSE_FILE=${COMPOSE_FILE:-release/compose.yml}
# COMPOSE_PROJECT_NAME: the course sets it. Unset, Compose takes `name:` from release/compose.yml (svcdesk-release
# in the template), which is the project `docker compose -f release/compose.yml up` started. Leave it unset by hand
# unless you started the stack with -p.
# PROMETHEUS_URL: the course sets http://prometheus:9090. By hand: the port release/compose.yml publishes.
PROMETHEUS_URL=${PROMETHEUS_URL:-http://127.0.0.1:${PROMETHEUS_PORT:-9090}}
# CADDY_ADMIN_URL: the course sets http://edge:2019. By hand it is unset, because the template does not publish the
# admin API on your machine (and should not: it can reconfigure the proxy). Unset, every admin call runs curl
# INSIDE the edge container, `docker compose exec -T edge curl http://127.0.0.1:2019/...`: the same API, reached
# from where it listens. Set it yourself only if you publish the port on loopback and point it there.
CADDY_ADMIN_URL=${CADDY_ADMIN_URL:-}
CADDY_SERVICE=${CADDY_SERVICE:-edge}       # the compose service that runs caddy:2.11.4 (exec mode only)
# RELEASE_RECORD_DIR: the course gives an empty directory per run. By hand: a new temporary directory, printed at
# the end (never under changes/: that is for the four runs `itsmlab verify 6 --save` records, R-26).
if [[ -z ${RELEASE_RECORD_DIR:-} ]]; then
  RELEASE_RECORD_DIR=$(mktemp -d "${TMPDIR:-/tmp}/lab6-change.XXXXXX")
fi
RELEASE_STRATEGY=${RELEASE_STRATEGY:-canary}   # canary, or flag in Stretch 2's runs (R-31)
CONFIG_FILE=${CONFIG_FILE:-deploy.config.yaml}

# --- logging and time -----------------------------------------------------------------------------------------------
# Everything the script says goes to stderr, so that helpers can print values on stdout for $(...). The course keeps
# both streams as run.log (R-26): say what you read and what you decided, with the numbers.
log() { printf '%s %s\n' "$(date -u +%H:%M:%S)" "$*" >&2; }
die() { log "ERROR: $*"; exit 1; }

now_utc() { date -u +%Y-%m-%dT%H:%M:%SZ; }        # ISO 8601 UTC with Z (R-23)
now_s() { date -u +%s; }
STARTED=$(now_utc)
STARTED_S=$SECONDS
elapsed_s() { echo $(( SECONDS - STARTED_S )); }

# calc <expression>: floating-point arithmetic, which bash does not have.   calc '10 * (1 - 0.995)'  ->  0.05
calc() { awk "BEGIN { printf \"%.10g\n\", ($1) }"; }
# check <condition>: true when the awk condition holds.                     if check "$share > $threshold"; then ...
check() { awk "BEGIN { exit !($1) }"; }

# dur_seconds <Prometheus duration>: 45s -> 45, 1m30s -> 90, 500ms -> 0.5 (R-07: durations are Prometheus durations)
dur_seconds() {
  local d=$1 total=0 n u
  [[ $d =~ ^([0-9]+(ms|s|m|h|d|w|y))+$ ]] || die "not a Prometheus duration: '$d'"
  while [[ $d =~ ^([0-9]+)(ms|s|m|h|d|w|y)(.*)$ ]]; do
    n=${BASH_REMATCH[1]}; u=${BASH_REMATCH[2]}; d=${BASH_REMATCH[3]}
    case $u in
      ms) total=$(calc "$total + $n / 1000") ;;
      s) total=$(calc "$total + $n") ;;
      m) total=$(calc "$total + $n * 60") ;;
      h) total=$(calc "$total + $n * 3600") ;;
      d) total=$(calc "$total + $n * 86400") ;;
      w) total=$(calc "$total + $n * 604800") ;;
      y) total=$(calc "$total + $n * 31536000") ;;
    esac
  done
  echo "$total"
}

# --- tools ------------------------------------------------------------------------------------------------------------
for tool in curl jq yq docker awk; do
  command -v "$tool" >/dev/null 2>&1 || die "$tool is missing (R-12 lists what the checker image has; by hand, install it or use itsmlab release 6)"
done
yq --version 2>&1 | grep -q 'mikefarah' || die "yq is not mikefarah's yq v4 (https://github.com/mikefarah/yq): $(yq --version 2>&1 | head -n 1)"
docker compose version >/dev/null 2>&1 || die "docker compose (Compose v2) is missing"

# --- deploy.config.yaml (R-07, R-11) ----------------------------------------------------------------------------------
[[ -f $CONFIG_FILE ]] || die "$CONFIG_FILE not found: copy deploy.config.example.yaml to deploy.config.yaml and fill it in"

# cfg <path below lab6_deploy>: one value of the file, or an error when it is missing or null.
cfg() {
  local v
  v=$(yq -e ".lab6_deploy.$1" "$CONFIG_FILE" 2>/dev/null) || die "$CONFIG_FILE: lab6_deploy.$1 is missing or null (R-07)"
  printf '%s\n' "$v"
}

SLO_WINDOW=$(cfg slo.window)
AVAILABILITY_OBJECTIVE=$(cfg slo.availability.objective)
LATENCY_OBJECTIVE=$(cfg slo.latency.objective)
LATENCY_THRESHOLD_S=$(cfg slo.latency.threshold_seconds)
AVAILABILITY_MAX_BURN=$(cfg gate.availability.max_burn_rate)
LATENCY_MAX_BURN=$(cfg gate.latency.max_burn_rate)
MIN_REQUESTS=$(cfg gate.min_requests)
interval=$(cfg gate.interval)
INTERVAL_S=$(dur_seconds "$interval")
timeout=$(cfg timeout)
TIMEOUT_S=$(dur_seconds "$timeout")
mapfile -t STEP_WEIGHTS < <(yq '.lab6_deploy.steps[].weight' "$CONFIG_FILE")
mapfile -t step_durations < <(yq '.lab6_deploy.steps[].min_duration' "$CONFIG_FILE")
(( ${#STEP_WEIGHTS[@]} > 0 )) || die "$CONFIG_FILE: lab6_deploy.steps is empty (R-10)"
STEP_MIN_S=()                              # STEP_WEIGHTS[i] per cent for at least STEP_MIN_S[i] seconds
for d in "${step_durations[@]}"; do
  STEP_MIN_S+=("$(dur_seconds "$d")")
done

# --- the stack ----------------------------------------------------------------------------------------------------------
# stack_curl <curl arguments...>: curl as seen from inside the stack's network. Run by the course the script is on
# that network already; by hand (CADDY_ADMIN_URL unset) it runs inside the edge container, which has curl.
stack_curl() {
  if [[ -n $CADDY_ADMIN_URL ]]; then
    curl "$@"
  else
    docker compose exec -T "$CADDY_SERVICE" curl "$@"
  fi
}

# caddy_admin <METHOD> <path> [<content type> <body>]: one call of Caddy's admin API; prints the answer.
caddy_admin() {
  local method=$1 path=$2 base=${CADDY_ADMIN_URL:-http://127.0.0.1:2019}
  local args=(-sS --fail-with-body --max-time 3 -X "$method")
  if [[ $# -ge 4 ]]; then
    args+=(-H "Content-Type: $3" --data-binary "$4")
  fi
  stack_curl "${args[@]}" "${base%/}$path"
}

# The stack as Compose resolves it (with the course's override, when the course runs the script).
STACK_JSON=$(docker compose config --format json) || die "docker compose config failed for COMPOSE_FILE=$COMPOSE_FILE"

# The Caddyfile is the one in release/compose.yml (the config named $CADDYFILE_CONFIG, as `docker compose config`
# resolves it); set_weights changes the numbers after weighted_round_robin and nothing else, so the stack's file
# and what the script loads never drift apart. Keep `admin 0.0.0.0:2019` in it: POST /load replaces the WHOLE
# configuration, the admin listener included, and without that line the admin API moves to the container's own
# localhost, where the course's runner no longer reaches it.
CADDYFILE_CONFIG=${CADDYFILE_CONFIG:-caddyfile}
CADDYFILE_TEMPLATE=$(jq -er --arg c "$CADDYFILE_CONFIG" '.configs[$c].content' <<<"$STACK_JSON") \
  || die "no config '$CADDYFILE_CONFIG' with inline content in the stack (R-01: configuration goes in through configs: content:)"
n=$(grep -cE 'weighted_round_robin([[:space:]]+[0-9]+)+' <<<"$CADDYFILE_TEMPLATE" || true)
[[ $n == 1 ]] || die "the Caddyfile must have exactly one 'lb_policy weighted_round_robin <weights>' line (it has $n)"

# caddyfile_with_weights <w1> <w2> ...: the stack's Caddyfile with these weights.
caddyfile_with_weights() {
  sed -E "s/weighted_round_robin([[:space:]]+[0-9]+)+/weighted_round_robin $*/" <<<"$CADDYFILE_TEMPLATE"
}

# get_weights: the weights Caddy runs now, space-separated in upstream order, e.g. "90 10".
# weights_by_upstream: the same as lines "<upstream> <weight>", e.g. "svcdesk-canary:8080 10".
WRR='[.. | objects | select(.handler? == "reverse_proxy" and .load_balancing.selection_policy.policy? == "weighted_round_robin")] | first // empty'
get_weights() {
  caddy_admin GET /config/ | jq -r "$WRR"' | .load_balancing.selection_policy.weights | map(tostring) | join(" ")'
}
weights_by_upstream() {
  caddy_admin GET /config/ \
    | jq -r "$WRR"' | [.upstreams, .load_balancing.selection_policy.weights] | transpose[] | "\(.[0].dial) \(.[1])"'
}

# set_weights <stable> <canary>: load the Caddyfile with these weights (whole numbers, in upstream order; a stack
# with a third upstream, such as Stretch 1's recipe, passes three). Refuses all-zero weights (R-06: Caddy 2.11.4
# then answers no request at all), then reads the weights back and fails unless Caddy runs exactly these.
set_weights() {
  local w sum=0 got body
  (( $# >= 2 )) || die "set_weights needs one weight per upstream, e.g. set_weights 90 10"
  for w in "$@"; do
    [[ $w =~ ^[0-9]+$ ]] || die "set_weights: '$w' is not a whole number"
    sum=$(( sum + w ))
  done
  (( sum > 0 )) || die "set_weights $*: refused - with every weight at 0 Caddy 2.11.4 answers no request at all (R-06)"
  body=$(caddyfile_with_weights "$@")
  [[ -n $body ]] || die "set_weights: empty Caddyfile"
  caddy_admin POST /load text/caddyfile "$body" >/dev/null \
    || { log "set_weights $*: Caddy refused the configuration"; return 1; }
  got=$(get_weights) || { log "set_weights $*: could not read the weights back"; return 1; }
  [[ $got == "$*" ]] || { log "set_weights $*: Caddy runs '$got'"; return 1; }
  log "weights now $*"
}

# start_canary <image>: put an image into svcdesk-canary, the one command R-14 allows for it. Only svcdesk-canary is
# recreated; it keeps whatever weight Caddy gives it (put it at 0 first). Waits until the new container answers
# /health. Your own requests to svcdesk-canary are not the users' (R-14), but a search you send counts towards the
# hang's onset like any other (RELEASE-SPEC.md R-30).
start_canary() {
  local image=$1 i
  CANARY_IMAGE=$image docker compose up -d --no-deps --wait --wait-timeout 20 svcdesk-canary >&2 \
    || { log "start_canary: compose could not start svcdesk-canary with $image"; return 1; }
  for i in $(seq 1 8); do
    if stack_curl -fsS --max-time 2 http://svcdesk-canary:8080/health >/dev/null 2>&1; then
      log "svcdesk-canary runs $image"
      return 0
    fi
    sleep 1
  done
  log "start_canary: svcdesk-canary did not answer /health within the readiness window"
  return 1
}

# --- Prometheus -----------------------------------------------------------------------------------------------------
# prom_query <PromQL> [<time>]: one instant query against your Prometheus, evaluated now or at <time> (Unix seconds).
# The query must return exactly one number (use sum(...) around a vector). Prints it and returns:
#   0  a number (possibly +Inf);
#   1  Prometheus did not answer, refused the query, or returned more than one series;
#   2  NO DATA: an empty result, or NaN (0 divided by 0: nothing to count yet).
# 2 is not a pass and not a failure: what it means for your gate is your decision (the empty-data case, R-28).
# Under set -e, call it inside `if` or with `||`, never bare:
#   if share=$(prom_query "$q"); then ...; else rc=$?; ...; fi
# Two numbers that belong together - a count and its 5xx or its le bucket - must come from the same scrape: read them
# in one query, or give every query of one look the same <time>, a second or two in the past (trap 4):
#   at=$(( $(now_s) - 2 )); n=$(prom_query "$q_all" "$at") && bad=$(prom_query "$q_5xx" "$at") || ...
prom_query() {
  local body n value
  local -a at=()
  [[ -n ${2:-} ]] && at=(--data-urlencode "time=$2")
  body=$(curl -sS --fail-with-body --max-time 2 "${PROMETHEUS_URL%/}/api/v1/query" --data-urlencode "query=$1" \
    ${at[@]+"${at[@]}"} 2>&1) \
    || { log "prom_query: no answer from $PROMETHEUS_URL, or an error: ${body:0:300}"; return 1; }
  [[ $(jq -r '.status' <<<"$body" 2>/dev/null) == success ]] \
    || { log "prom_query: ${body:0:300}"; return 1; }
  case $(jq -r '.data.resultType' <<<"$body") in
    scalar) value=$(jq -r '.data.result[1]' <<<"$body") ;;
    vector)
      n=$(jq '.data.result | length' <<<"$body")
      (( n == 0 )) && return 2
      (( n == 1 )) || { log "prom_query: $n series, expected one (aggregate with sum): $1"; return 1; }
      value=$(jq -r '.data.result[0].value[1]' <<<"$body") ;;
    *) log "prom_query: a range or string result, expected one number: $1"; return 1 ;;
  esac
  [[ $value == NaN ]] && return 2
  [[ $value =~ ^[0-9]+([.][0-9]+)?([eE][+-]?[0-9]+)?$ ]] || return 1
  printf '%s\n' "$value"
}

# --- the change record (R-23, R-24, R-27) ---------------------------------------------------------------------------
# Your decisions about this change, the same for every run. The record check accepts only the values listed.
CHANGE_TYPE=standard
RISK=low
ROLLBACK_PLAN="Przywróć wagi Caddy do 100/0/0 w jednym wywołaniu API. Stabilna wersja 2.0.0 działa przez cały czas."

STABLE_IMAGE=$(jq -r '.services["svcdesk-stable"].image // empty' <<<"$STACK_JSON")
[[ -n $STABLE_IMAGE ]] || die "the stack has no service svcdesk-stable (R-01)"

ACTIONS=()
RECORD_WRITTEN=0

# yaml_str <text>: a quoted YAML string (a JSON string is one).
yaml_str() { jq -Rn --arg s "$1" '$s'; }

# record_action <autonomy> <what the script did> [<approval>]: one entry of `actions`, stamped now. The autonomy
# ladder of Lecture 6: read-only, suggest, approve-then-act, closed-loop. approve-then-act needs the approval that
# existed before the run (a change ticket, a CAB decision): nobody can approve during it (R-24).
record_action() {
  local autonomy=$1 text=$2 approval=${3:-} entry
  case $autonomy in
    read-only|suggest|approve-then-act|closed-loop) ;;
    *) die "record_action: autonomy '$autonomy' is not one of read-only, suggest, approve-then-act, closed-loop" ;;
  esac
  entry="{at: $(now_utc), action: $(yaml_str "$text"), autonomy: $autonomy"
  if [[ $autonomy == approve-then-act ]]; then
    [[ ${#approval} -ge 5 ]] || die "record_action: approve-then-act needs the approval it acts on (R-24)"
    entry+=", approval: $(yaml_str "$approval")"
  fi
  ACTIONS+=("$entry}")
  log "action [$autonomy] $text"
}

# record_body: the prose below the front matter, read by the lecturer (R-27). Write yours: it is the same reasoning
# for every run, and you may add what this run saw (the variables of the script are in scope).
record_body() {
  cat <<EOF
# Change record

## Why this change type

To standardowa zmiana w środowisku laboratoryjnym. Zakres obejmuje wymianę
jednego obrazu przy identycznej konfiguracji obu wersji i z działającą wersją
2.0.0 w gotowości do przejęcia ruchu. Powtarzalna procedura zaczyna się od
kopii zapytań i dopuszcza dwa ograniczone etapy ruchu użytkowników, jeśli oba
wskaźniki i przepływ są poprawne. Zmiana konfiguracji wspólnej zależności,
migracja danych lub podwyższenie progów wymagałyby osobnej oceny i decyzji.

## Risk and what bounds it

Przy ruchu lustrzanym użytkownik otrzymuje odpowiedź ze stabilnej wersji.
Kopie zapytań też obciążają wspólny kb-index. Na pierwszym etapie 10%
kandydat obsługuje około 4 zapytań na sekundę. Przy zawieszeniu i reakcji
w 18 s może to kosztować około 72 odpowiedzi. Osobny próg przepływu chroni
przed pozostawieniem takiego kandydata w ruchu, gdy histogram przestaje rosnąć.
Granice błędów i opóźnień wynoszą ${AVAILABILITY_MAX_BURN} i ${LATENCY_MAX_BURN}
razy odpowiedni budżet błędów. Po niepowodzeniu skrypt odczytuje zwrotnie wagi
Caddy, by potwierdzić powrót ruchu do 2.0.0. Raport run.json pozwala sprawdzić,
ile nieudanych żądań rzeczywiście przypadło na zmianę.

## Recovery check (LAB4-03)

$RECOVERY_NOTE

Histogram stabilnej wersji pokazuje opóźnienie całego wyszukiwania, w tym
wywołania kb-index. Liczniki samej zależności pozwalają sprawdzić jej błędy.
Wpis opisuje zakres pomiaru dla svcdesk i kb-index w tym stosie. Wynik
przywrócenia wag trzeba odróżnić od potwierdzenia odzyskania jakości usługi.
EOF
}

# write_record <promoted|rolled-back> <reason>: $RELEASE_RECORD_DIR/CHANGE.md with R-23's front matter.
write_record() {
  local outcome=$1 reason=$2 finished a
  finished=$(now_utc)
  case $CHANGE_TYPE in standard|normal|emergency) ;; *) log "WARNING: change_type '$CHANGE_TYPE' is not standard, normal or emergency" ;; esac
  case $RISK in low|medium|high) ;; *) log "WARNING: risk '$RISK' is not low, medium or high" ;; esac
  (( ${#ROLLBACK_PLAN} >= 20 )) || log "WARNING: rollback_plan is shorter than 20 characters"
  (( ${#reason} >= 10 )) || log "WARNING: reason is shorter than 10 characters"
  (( ${#ACTIONS[@]} >= 3 )) || log "WARNING: ${#ACTIONS[@]} actions recorded; R-24 wants at least three"
  mkdir -p "$RELEASE_RECORD_DIR"
  {
    echo "---"
    echo "lab6_change:"
    echo "  id: CHG-${STARTED//[-:]/}"
    echo "  candidate: $(yaml_str "$CANDIDATE")"
    echo "  stable: $(yaml_str "$STABLE_IMAGE")"
    echo "  strategy: $RELEASE_STRATEGY"
    echo "  change_type: $CHANGE_TYPE"
    echo "  risk: $RISK"
    echo "  rollback_plan: $(yaml_str "$ROLLBACK_PLAN")"
    echo "  started: $STARTED"
    echo "  finished: $finished"
    echo "  outcome: $outcome"
    echo "  reason: $(yaml_str "$reason")"
    echo "  actions:"
    for a in "${ACTIONS[@]}"; do
      echo "    - $a"
    done
    echo "---"
    record_body
  } >"$RELEASE_RECORD_DIR/CHANGE.md"
  RECORD_WRITTEN=1
  log "record: $RELEASE_RECORD_DIR/CHANGE.md"
}

# finish <promoted|rolled-back> <reason>: write the record and exit 0 or 3 (R-15). Call it only once the routing it
# reports is in place. In a canary run it checks Caddy first - promoted: every upstream but svcdesk-canary at 0;
# rolled back: svcdesk-canary at 0 - and exits 1, a run without an outcome, when the weights disagree.
finish() {
  local outcome=$1 reason=$2 weights stable canary others
  case $outcome in promoted|rolled-back) ;; *) die "finish: the outcome is promoted or rolled-back, not '$outcome'" ;; esac
  if [[ $RELEASE_STRATEGY == canary ]]; then
    weights=$(weights_by_upstream) || die "finish: could not read Caddy's weights"
    stable=$(awk '$1 == "svcdesk-stable:8080" { print $2 }' <<<"$weights")
    canary=$(awk '$1 == "svcdesk-canary:8080" { print $2 }' <<<"$weights")
    others=$(awk '$1 != "svcdesk-canary:8080" { s += $2 } END { print s + 0 }' <<<"$weights")
    if [[ $outcome == promoted ]] && ! (( ${canary:-0} > 0 && others == 0 )); then
      die "finish promoted, but Caddy's weights are: $(tr '\n' ' ' <<<"$weights")- the stable build still takes requests"
    fi
    if [[ $outcome == rolled-back ]] && ! (( ${stable:-0} > 0 && ${canary:-0} == 0 && others == stable )); then
      die "finish rolled-back, but not all requests are routed directly to stable: $(tr '\n' ' ' <<<"$weights")"
    fi
  fi
  write_record "$outcome" "$reason"
  log "outcome: $outcome - $reason ($(elapsed_s) s)"
  if [[ $outcome == promoted ]]; then exit 0; else exit 3; fi
}

on_exit() {
  local rc=$?
  if (( RECORD_WRITTEN == 0 )); then
    log "exited with status $rc before finish: no record, no outcome (R-15, R-23)"
  fi
}
trap on_exit EXIT

log "candidate $CANDIDATE, stable $STABLE_IMAGE, strategy $RELEASE_STRATEGY"
log "config: SLO window $SLO_WINDOW; availability $AVAILABILITY_OBJECTIVE (max burn $AVAILABILITY_MAX_BURN);" \
    "latency $LATENCY_OBJECTIVE under ${LATENCY_THRESHOLD_S}s (max burn $LATENCY_MAX_BURN);" \
    "min_requests $MIN_REQUESTS; interval ${INTERVAL_S}s; timeout ${TIMEOUT_S}s;" \
    "steps ${STEP_WEIGHTS[*]} % for ${STEP_MIN_S[*]} s"
log "Prometheus $PROMETHEUS_URL; Caddy admin ${CADDY_ADMIN_URL:-via docker compose exec $CADDY_SERVICE}"

# --- gate and release -------------------------------------------------------------
[[ $RELEASE_STRATEGY == canary ]] || die "unsupported release strategy: $RELEASE_STRATEGY"
AVAILABILITY_LIMIT=$(calc "$AVAILABILITY_MAX_BURN * (1 - $AVAILABILITY_OBJECTIVE)")
LATENCY_LIMIT=$(calc "$LATENCY_MAX_BURN * (1 - $LATENCY_OBJECTIVE)")
# Prometheus canonicalizes whole-number bucket bounds as, for example, "1.0".
LATENCY_LE=$(awk -v threshold="$LATENCY_THRESHOLD_S" 'BEGIN {
  if (threshold == int(threshold)) printf "%.1f", threshold
  else printf "%.10g", threshold
}')
SHADOW_REQUESTS=$(yq -r '.lab6_deploy.shadow.min_requests // 0' "$CONFIG_FILE")
TRAFFIC_RATE=40
RECENT_SECONDS=10
MIN_EVIDENCE_SECONDS=7
ROLLBACK_RESERVE=15
HISTOGRAM=http_server_request_duration_seconds

# Read all components at the same timestamp; an absent 5xx series represents
# zero failures only when the total and the latency bucket are present.
sample_sli() {
  local track=$1 window=$2 at=$3 selector total errors good slow
  selector="job=\"svcdesk\",track=\"$track\",http_route=\"/kb/search\""
  total=$(prom_query "sum(increase(${HISTOGRAM}_count{$selector}[${window}s]))" "$at") || return 1
  check "$total > 0" || return 1
  errors=$(prom_query "sum(increase(${HISTOGRAM}_count{$selector,http_response_status_code=~\"5..\"}[${window}s])) or vector(0)" "$at") || return 1
  good=$(prom_query "sum(increase(${HISTOGRAM}_bucket{$selector,le=\"$LATENCY_LE\"}[${window}s]))" "$at") || return 1
  slow=$(calc "$total > $good ? $total - $good : 0")
  printf '%s %s %s\n' "$total" "$errors" "$slow"
}

PHASE_REASON=
judge_phase() {
  local phase=$1 min_seconds=$2 min_observed=$3 expected_rate=$4
  local start=$SECONDS phase_at at window sample total errors slow recent min_recent errors_share slow_share
  local incomplete=0
  phase_at=$(now_s)

  while check "$(elapsed_s) + $ROLLBACK_RESERVE < $TIMEOUT_S"; do
    sleep "$INTERVAL_S"
    at=$(( $(now_s) - 1 ))
    window=$(( at - phase_at ))
    (( window >= MIN_EVIDENCE_SECONDS )) || continue

    record_action read-only "Read canary volume, 5xx and latency from Prometheus for $phase at $at"
    recent=0
    if sample=$(sample_sli canary "$window" "$at"); then
      read -r total errors slow <<<"$sample"
      errors_share=$(calc "$errors / $total")
      slow_share=$(calc "$slow / $total")
      log "$phase (${window}s): total=$total errors=$errors slow=$slow 5xx_share=$errors_share slow_share=$slow_share"
      if check "$errors >= 5 && $errors_share > $AVAILABILITY_LIMIT"; then
        PHASE_REASON="$phase: 5xx share $errors_share exceeds $AVAILABILITY_LIMIT ($errors / $total)"
        return 1
      fi
      if check "$slow >= 10 && $slow_share > $LATENCY_LIMIT"; then
        PHASE_REASON="$phase: slow share $slow_share exceeds $LATENCY_LIMIT ($slow / $total)"
        return 1
      fi
      if (( window >= RECENT_SECONDS )); then
        recent=$(prom_query "sum(increase(${HISTOGRAM}_count{job=\"svcdesk\",track=\"canary\",http_route=\"/kb/search\"}[${RECENT_SECONDS}s]))" "$at") || recent=0
      fi
    else
      log "$phase (${window}s): missing usable SLI data"
    fi

    (( window >= RECENT_SECONDS )) || continue
    min_recent=$(calc "$expected_rate * $RECENT_SECONDS * 0.35")
    if check "$recent < $min_recent"; then
      incomplete=$((incomplete + 1))
      log "$phase: only $recent completed searches in ${RECENT_SECONDS}s; need $min_recent (look $incomplete/2)"
      if (( incomplete >= 2 )); then
        PHASE_REASON="$phase: missing observations or search throughput $recent below $min_recent in ${RECENT_SECONDS}s twice"
        return 1
      fi
      continue
    fi
    incomplete=0
    if check "$(( SECONDS - start )) >= $min_seconds && $total >= $min_observed && $errors_share <= $AVAILABILITY_LIMIT && $slow_share <= $LATENCY_LIMIT"; then
      log "$phase accepted: $total observed searches after $(( SECONDS - start ))s, recent=$recent"
      return 0
    fi
  done
  PHASE_REASON="$phase: deployment deadline reached without sufficient healthy observations"
  return 1
}

# LAB4-03: before closing the change, verify the serving path and its
# dependency as well as the candidate observations already in the gate log.
kb_snapshot() {
  local body
  body=$(stack_curl -fsS --max-time 2 http://kb-index:8080/stats) || return 1
  jq -er '
    select(.service == "kb-index"
           and (.requests | type) == "number"
           and (.errors | type) == "number"
           and .requests >= .errors and .errors >= 0)
    | [.requests, .errors] | @tsv
  ' <<<"$body"
}

RECOVERY_NOTE="Kontrola ścieżki stabilnej i kb-index oczekuje na pomiar."
KB_BASELINE=
observe_serving_path() {
  local when=$1 at sample total errors slow stable_part kb_part kb_after
  local requests_before errors_before requests_after errors_after requests_delta errors_delta
  local complete=1

  at=$(( $(now_s) - 1 ))
  record_action read-only "Read stable search errors and latency and check kb-index counters $when"
  if sample=$(sample_sli stable "$RECENT_SECONDS" "$at"); then
    read -r total errors slow <<<"$sample"
    stable_part="svcdesk-stable w ostatnich ${RECENT_SECONDS} s (estymacja z histogramu): $total odpowiedzi, $errors odpowiedzi 5xx i $slow powyżej ${LATENCY_THRESHOLD_S} s."
    check "$total >= 20 && $errors / $total <= $AVAILABILITY_LIMIT && $slow / $total <= $LATENCY_LIMIT" || complete=0
  else
    stable_part="Brak pełnego odczytu błędów i opóźnień ze stabilnej wersji."
    complete=0
  fi

  if [[ -n $KB_BASELINE ]] && kb_after=$(kb_snapshot); then
    read -r requests_before errors_before <<<"$KB_BASELINE"
    read -r requests_after errors_after <<<"$kb_after"
    requests_delta=$((requests_after - requests_before))
    errors_delta=$((errors_after - errors_before))
    if (( requests_delta > 0 && errors_delta >= 0 && errors_delta <= requests_delta )); then
      kb_part="Od początku zmiany kb-index obsłużył $requests_delta żądań. Licznik błędów wzrósł o $errors_delta."
      check "$errors_delta / $requests_delta <= $AVAILABILITY_LIMIT" || complete=0
    else
      kb_part="Zmiana liczników kb-index nie pozwala obliczyć odsetka błędów."
      complete=0
    fi
  else
    kb_part="Brak porównywalnych odczytów liczników kb-index."
    complete=0
  fi
  RECOVERY_NOTE="$stable_part $kb_part"
  if (( ! complete )); then
    RECOVERY_NOTE+=" Potrzebny dalszy odczyt przed uznaniem jakości usługi za przywróconą."
    log "LAB4-03 $when: $RECOVERY_NOTE"
    return 1
  fi
  log "LAB4-03 $when: $RECOVERY_NOTE"
}

rollback() {
  local reason=$1
  record_action closed-loop "Restore stable routing at weights 100/0/0: $reason"
  set_weights 100 0 0 || set_weights 100 0 0 || die "could not restore and verify stable routing"
  observe_serving_path "after rollback" || log "Stable routing restored; service recovery still requires observation"
  finish rolled-back "$reason"
}

record_action read-only "Read SLO parameters and the Compose routing configuration"
record_action read-only "Read the kb-index request and error counters before the release"
KB_BASELINE=$(kb_snapshot) || log "kb-index baseline unavailable"
record_action closed-loop "Verify stable-only routing at weights 100/0/0 before replacing the canary"
set_weights 100 0 0 || rollback "initial routing could not be verified"
record_action closed-loop "Start svcdesk-canary with the candidate while stable serves all requests"
start_canary "$CANDIDATE" || rollback "candidate did not become ready at weight zero"

if (( SHADOW_REQUESTS > 0 )); then
  shadow_seconds=$(dur_seconds "$(cfg shadow.min_duration)")
  record_action closed-loop "Start nginx shadow: stable answers users and candidate sees only mirrored copies"
  set_weights 0 0 100 || rollback "could not enter the nginx shadow phase"
  judge_phase shadow "$shadow_seconds" "$SHADOW_REQUESTS" "$TRAFFIC_RATE" || rollback "$PHASE_REASON"
fi

for i in "${!STEP_WEIGHTS[@]}"; do
  weight=${STEP_WEIGHTS[i]}
  stable_weight=$((100 - weight))
  expected_rate=$(calc "$TRAFFIC_RATE * $weight / 100")
  record_action closed-loop "Shift to stable/candidate/shadow weights $stable_weight/$weight/0"
  set_weights "$stable_weight" "$weight" 0 || rollback "could not set or verify the planned $weight% canary weight"
  judge_phase "canary $weight%" "${STEP_MIN_S[i]}" "$MIN_REQUESTS" "$expected_rate" || rollback "$PHASE_REASON"
done

observe_serving_path "before promotion" || rollback "stable search or the shared kb-index dependency did not meet the closing checks"
record_action closed-loop "Promote candidate and verify Caddy weights 0/100/0"
set_weights 0 100 0 || rollback "promotion routing did not verify"
finish promoted "Shadow and both weighted steps met the availability, latency, throughput and sample requirements"
