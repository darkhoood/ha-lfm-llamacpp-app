#!/usr/bin/env bash
# Entrypoint of the "LFM2.5 Local Chat (llama.cpp)" Home Assistant app.
#
#   1. reads the options the Supervisor wrote to /data/options.json
#   2. downloads the GGUF model once into /data/models (resumable)
#   3. starts llama-server (web chat UI + OpenAI-compatible API on port 8081)
#   4. meanwhile a background helper waits until the server answers, prints a
#      "READY" banner with the addresses to use, and runs one small self-test
#
# For testing outside Home Assistant these can be overridden in the environment:
#   OPTIONS_FILE, DATA_DIR, LLAMA_SERVER_BIN, HF_BASE_URL, PROGRESS_INTERVAL,
#   READY_POLL_INTERVAL, READY_MAX_WAIT

set -euo pipefail

OPTIONS_FILE="${OPTIONS_FILE:-/data/options.json}"
DATA_DIR="${DATA_DIR:-/data}"
LLAMA_SERVER_BIN="${LLAMA_SERVER_BIN:-/app/llama-server}"
HF_BASE_URL="${HF_BASE_URL:-https://huggingface.co}"
PROGRESS_INTERVAL="${PROGRESS_INTERVAL:-30}"
READY_POLL_INTERVAL="${READY_POLL_INTERVAL:-5}"
READY_MAX_WAIT="${READY_MAX_WAIT:-3600}"
PORT=8081
MAIN_PID=$$
PROGRESS_PID=""
ERRFILE=""

log()  { printf '[lfm-app] %s\n' "$*"; }
warn() { printf '[lfm-app] WARNING: %s\n' "$*" >&2; }
die()  { printf '[lfm-app] ERROR: %s\n' "$*" >&2; exit 1; }

cleanup() {
  if [ -n "$PROGRESS_PID" ]; then
    kill "$PROGRESS_PID" 2>/dev/null || true
  fi
  if [ -n "$ERRFILE" ]; then
    rm -f "$ERRFILE"
  fi
}
trap cleanup EXIT

[ -r "$OPTIONS_FILE" ] || die "Options file $OPTIONS_FILE not found."

# Print one option as plain text, or nothing if it is missing or null.
# (Deliberately not "// empty": that would also swallow the boolean false.)
opt() {
  jq -r --arg k "$1" '.[$k] | if . == null then "" else tostring end' "$OPTIONS_FILE"
}

MODEL_REPO="$(opt model_repo)"
MODEL_FILE="$(opt model_file)"
CTX_SIZE="$(opt context_size)"
THREADS="$(opt threads)"
CACHE_MB="$(opt prompt_cache_mb)"
IDLE_SLEEP="$(opt idle_sleep_seconds)"
SELF_TEST="$(opt self_test)"
TEMPERATURE="$(opt temperature)"
TOP_P="$(opt top_p)"
API_KEY="$(opt api_key)"
EXTRA_ARGS="$(opt extra_args)"

# Same defaults as config.yaml, as a safety net if a key is missing.
: "${MODEL_REPO:=LiquidAI/LFM2.5-1.2B-Instruct-GGUF}"
: "${MODEL_FILE:=LFM2.5-1.2B-Instruct-Q8_0.gguf}"
: "${CTX_SIZE:=8192}"
: "${THREADS:=2}"
: "${CACHE_MB:=256}"
: "${IDLE_SLEEP:=0}"
: "${SELF_TEST:=true}"

# ---------------------------------------------------------------- validation
repo_re='^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$'
file_re='^[A-Za-z0-9._-]+\.gguf$'
num_re='^[0-9]+(\.[0-9]+)?$'
uint_re='^[0-9]+$'

[[ $MODEL_REPO =~ $repo_re && $MODEL_REPO != *..* ]] \
  || die "Option 'model_repo' must look like owner/name, got '$MODEL_REPO'."
[[ $MODEL_FILE =~ $file_re && $MODEL_FILE != *..* ]] \
  || die "Option 'model_file' must be a plain file name ending in .gguf, got '$MODEL_FILE'."
case "$SELF_TEST" in
  true|false) ;;
  *) die "Option 'self_test' must be true or false, got '$SELF_TEST'." ;;
esac
for pair in "context_size:$CTX_SIZE" "threads:$THREADS" "prompt_cache_mb:$CACHE_MB" \
            "idle_sleep_seconds:$IDLE_SLEEP"; do
  [[ ${pair#*:} =~ $uint_re ]] \
    || die "Option '${pair%%:*}' must be a whole number, got '${pair#*:}'."
done
if [ -n "$TEMPERATURE" ] && ! [[ $TEMPERATURE =~ $num_re ]]; then
  die "Option 'temperature' must be a number, got '$TEMPERATURE'."
fi
if [ -n "$TOP_P" ] && ! [[ $TOP_P =~ $num_re ]]; then
  die "Option 'top_p' must be a number, got '$TOP_P'."
fi

# ------------------------------------------------------------------ CPU info
cpu_model="$(grep -m1 'model name' /proc/cpuinfo 2>/dev/null | cut -d: -f2- | sed 's/^ *//' || true)"
cpu_flags="$(grep -m1 '^flags' /proc/cpuinfo 2>/dev/null || true)"
simd=""
for f in sse4_2 avx avx2 fma f16c avx512f; do
  case " $cpu_flags " in *" $f "*) simd="$simd $f" ;; esac
done
log "CPU: ${cpu_model:-unknown} | SIMD:${simd:- none of sse4_2/avx/avx2/fma/f16c/avx512f}"

# ------------------------------------------------------------- model download
MODEL_DIR="$DATA_DIR/models"
MODEL_PATH="$MODEL_DIR/$MODEL_FILE"
mkdir -p "$MODEL_DIR"

list_gguf_files() {
  # Only top-level files: the 'model_file' option does not accept sub-folders
  # (this repository has folders such as qad/ and leap/ next to the files).
  local names n
  names="$(curl -fsSL --max-time 60 "$HF_BASE_URL/api/models/$MODEL_REPO" 2>/dev/null \
    | jq -r '.siblings[]?.rfilename | select(endswith(".gguf")) | select(contains("mmproj") | not) | select(contains("/") | not)' 2>/dev/null \
    | sort || true)"
  if [ -n "$names" ]; then
    warn "GGUF files available in $MODEL_REPO:"
    while IFS= read -r n; do warn "  $n"; done <<< "$names"
  else
    warn "Could not list the files of $MODEL_REPO."
  fi
}

download_model() {
  local url="$HF_BASE_URL/$MODEL_REPO/resolve/main/$MODEL_FILE"
  local part="$MODEL_PATH.part"
  local code detail magic rc=0

  log "Model file not found locally, fetching $MODEL_FILE from $MODEL_REPO ..."

  # Ask first (without following redirects, so a 302 to the CDN counts as "exists")
  # to give a clear message for a wrong name instead of a bare curl error.
  ERRFILE="$(mktemp)"
  code="$(curl -sS -I -o /dev/null -w '%{http_code}' --max-time 60 \
            --retry 3 --retry-delay 3 --retry-connrefused "$url" 2>"$ERRFILE" || true)"
  case "$code" in
    200|301|302|303|307|308) ;;
    404)
      warn "The file '$MODEL_FILE' does not exist in $MODEL_REPO."
      list_gguf_files
      die "Set the 'model_file' option to one of the files listed above and start the app again."
      ;;
    401|403)
      die "Hugging Face refused access to $MODEL_REPO (HTTP $code). The repository name is wrong, or it is private or gated. Check the 'model_repo' option."
      ;;
    *)
      detail="$(tr '\n' ' ' < "$ERRFILE")"
      die "Could not reach Hugging Face (HTTP status ${code:-none}${detail:+, $detail}). Check the Internet connection of Home Assistant and start the app again."
      ;;
  esac
  rm -f "$ERRFILE"
  ERRFILE=""

  log "Downloading (about 0.7 to 1.3 GB depending on the file, progress is logged every ${PROGRESS_INTERVAL} s) ..."
  (
    # sleep's output is redirected so that a sleep left over after the kill
    # below does not keep the app's log pipe open.
    while sleep "$PROGRESS_INTERVAL" >/dev/null 2>&1; do
      if [ -f "$part" ]; then
        log "  ... $(( $(stat -c %s "$part") / 1048576 )) MiB downloaded so far"
      fi
    done
  ) &
  PROGRESS_PID=$!

  curl -fL --silent --show-error -C - --retry 5 --retry-delay 5 --retry-connrefused \
       -o "$part" "$url" || rc=$?

  kill "$PROGRESS_PID" 2>/dev/null || true
  wait "$PROGRESS_PID" 2>/dev/null || true
  PROGRESS_PID=""

  [ "$rc" -eq 0 ] \
    || die "Download failed (curl exit code $rc). Start the app again to resume where it stopped."

  # A GGUF file starts with the four bytes "GGUF". This catches an HTML error
  # page or any other wrong file before llama.cpp tries to load it.
  magic="$(head -c 4 "$part" 2>/dev/null || true)"
  if [ "$magic" != "GGUF" ]; then
    rm -f "$part"
    die "The downloaded file is not a GGUF model file and was deleted. Check the 'model_repo' and 'model_file' options."
  fi

  mv -f "$part" "$MODEL_PATH"
  log "Download finished: $(( $(stat -c %s "$MODEL_PATH") / 1048576 )) MiB stored in $MODEL_DIR."
}

if [ -s "$MODEL_PATH" ]; then
  log "Using the stored model $MODEL_FILE."
else
  download_model
fi

# -------------------------------------------------------------------- sampling
# Settings recommended by Liquid AI for LFM2.5: temperature 0.1, top-k 50,
# repetition penalty 1.05. top-p 1.0 and min-p 0 switch off llama.cpp's own
# extra filters (its defaults are 0.95 and 0.05), so only the recommended ones
# act. temperature and top_p can be overridden in the options.
TEMP="${TEMPERATURE:-0.1}"
TOPP="${TOP_P:-1.0}"

# Model name shown by the API: repository name without "-GGUF", lower case.
ALIAS="${MODEL_REPO#*/}"
ALIAS="${ALIAS%-GGUF}"
ALIAS="${ALIAS%-gguf}"
ALIAS="$(printf '%s' "$ALIAS" | tr '[:upper:]' '[:lower:]')"

# LFM2.5-Instruct is not a reasoning model, so there is no thinking option.
ARGS=(
  --model "$MODEL_PATH"
  --alias "$ALIAS"
  --host 0.0.0.0
  --port "$PORT"
  --ctx-size "$CTX_SIZE"
  --parallel 1
  --threads "$THREADS"
  --cache-ram "$CACHE_MB"
  --jinja
  --temp "$TEMP"
  --top-p "$TOPP"
  --top-k 50
  --min-p 0
  --repeat-penalty 1.05
)

if [ "$IDLE_SLEEP" -gt 0 ]; then
  ARGS+=(--sleep-idle-seconds "$IDLE_SLEEP")
fi

if [ -n "$API_KEY" ]; then
  ARGS+=(--api-key "$API_KEY")
fi

if [ -n "$EXTRA_ARGS" ]; then
  # Plain whitespace splitting, no quoting support (documented in the options).
  read -r -a EXTRA <<< "$EXTRA_ARGS"
  if [ "${#EXTRA[@]}" -gt 0 ]; then
    ARGS+=("${EXTRA[@]}")
  fi
fi

# --------------------------------------------------- ready banner and self-test
# A stopped (zombie) process still exists for "kill -0", so look at its state.
server_alive() {
  [ -r "/proc/$MAIN_PID/status" ] \
    && ! grep -q '^State:[[:space:]]*[ZX]' "/proc/$MAIN_PID/status" 2>/dev/null
}

# The request Home Assistant itself sends when the llama.cpp integration is
# added: a short question plus one tool definition, at most 3 tokens of answer.
self_test_request() {
  jq -cn --arg model "$ALIAS" '{
    model: $model,
    messages: [
      {role: "system", content: "You are a helpful assistant."},
      {role: "user", content: "What is the capital of France?"}
    ],
    tools: [{type: "function", function: {name: "test_function",
             description: "Test function.", parameters: {type: "object", properties: {}}}}],
    max_tokens: 3
  }'
}

run_self_test() {
  local base="$1" req out rc=0 code resp elapsed t0 answer speed detail
  local -a auth=()
  if [ -n "$API_KEY" ]; then
    auth=(-H "Authorization: Bearer $API_KEY")
  fi
  req="$(self_test_request)"
  log "Self-test: sending one small chat question with a tool definition, the same kind of request Home Assistant sends when the integration is added. On slow hardware this takes about a minute."
  t0=$SECONDS
  out="$(curl -s -w '\n%{http_code}' --max-time 1800 \
           -H 'Content-Type: application/json' ${auth[@]+"${auth[@]}"} \
           -d "$req" "$base/v1/chat/completions" 2>/dev/null)" || rc=$?
  elapsed=$((SECONDS - t0))
  code="${out##*$'\n'}"
  resp="${out%$'\n'*}"

  if [ "$code" = "200" ] && printf '%s' "$resp" | jq -e '.choices[0]' >/dev/null 2>&1; then
    answer="$(printf '%s' "$resp" \
      | jq -r '(.choices[0].message.content // "") | gsub("[\\r\\n]+"; " ") | .[0:80]' 2>/dev/null || true)"
    speed="$(printf '%s' "$resp" | jq -r '
      if (.timings | type) == "object" then
        "prompt \(.timings.prompt_n // 0) tokens"
        + (if (.timings.cache_n // 0) > 0 then " (+\(.timings.cache_n) from cache)" else "" end)
        + " at \(((.timings.prompt_per_second // 0) * 10 | round) / 10) tokens/s, answer \(.timings.predicted_n // 0) tokens"
        + " at \(((.timings.predicted_per_second // 0) * 10 | round) / 10) tokens/s"
      else empty end' 2>/dev/null || true)"
    log "Self-test OK: the model answered in ${elapsed} s${speed:+ ($speed)}."
    if [ -n "$answer" ]; then
      log "  It answered \"$answer\" (cut off after 3 tokens on purpose)."
    fi
    log "  Home Assistant sends the same kind of request when you add the integration, so that step should work."
  else
    detail="$(printf '%s' "$resp" | jq -r '.error.message // empty' 2>/dev/null || true)"
    if [ -z "$detail" ]; then
      detail="$(printf '%s' "$resp" | head -c 300 | tr '\r\n' '  ')"
    fi
    warn "Self-test FAILED after ${elapsed} s (HTTP status ${code:-none}, curl exit code $rc)${detail:+: $detail}"
    warn "Home Assistant sends the same kind of request when you add the integration, so it would fail the same way."
  fi
}

# Runs in the background while llama-server loads the model.
ready_watcher() {
  set +e
  local base="http://127.0.0.1:$PORT" waited=0 code app_host

  while :; do
    code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 4 "$base/health" 2>/dev/null)"
    if [ "$code" = "200" ]; then
      break
    fi
    server_alive || exit 0
    if [ "$waited" -ge "$READY_MAX_WAIT" ]; then
      warn "llama-server has not reported ready after ${READY_MAX_WAIT} s. Look at the log lines above for the reason."
      exit 0
    fi
    # Output redirected so a sleep never keeps the app's log pipe open.
    sleep "$READY_POLL_INTERVAL" >/dev/null 2>&1
    waited=$((waited + READY_POLL_INTERVAL))
  done

  # Inside the app container the hostname is the app's name on the Home
  # Assistant network (shown as "Hostname" on the Info tab of the app).
  app_host="${HOSTNAME:-}"
  log "=================================================================="
  log "READY: llama-server has loaded the model and answers requests."
  log "  Web chat page:   press 'Open Web UI' on the app page"
  if [ -n "$app_host" ]; then
    log "  Home Assistant:  URL  http://$app_host:$PORT/v1"
    log "                   or   http://<IP address of Home Assistant>:$PORT/v1"
  else
    log "  Home Assistant:  URL  http://<IP address of Home Assistant>:$PORT/v1"
  fi
  log "  Model name:      $ALIAS"
  if [ -n "$API_KEY" ]; then
    log "  API key:         required, use the key from the app options"
  fi
  log "=================================================================="

  if [ "$SELF_TEST" = "true" ]; then
    run_self_test "$base"
  fi
  exit 0
}

# ---------------------------------------------------------------------- start
if [ "$IDLE_SLEEP" -gt 0 ]; then
  SLEEP_TEXT="unload after ${IDLE_SLEEP}s idle"
else
  SLEEP_TEXT="model stays loaded"
fi
log "Model:    $MODEL_REPO / $MODEL_FILE (served as '$ALIAS')"
log "Sampling: temp=$TEMP top_p=$TOPP top_k=50 min_p=0 repeat_penalty=1.05"
log "Runtime:  context $CTX_SIZE tokens, $THREADS thread(s), prompt cache $CACHE_MB MiB, $SLEEP_TEXT"
if [ -n "$API_KEY" ]; then log "API key:  set"; fi
log "Starting llama-server on port $PORT. Loading the model can take a minute or more on slow hardware; wait for the READY banner."

# The helper is started in a subshell of its own so that it is not a child of
# the process that becomes llama-server (no zombie when it ends).
( ready_watcher & )

# The base image sets LLAMA_ARG_HOST and LLAMA_ARG_PORT. The command line above
# already says the same, and llama-server warns when both are present.
unset LLAMA_ARG_HOST LLAMA_ARG_PORT

exec "$LLAMA_SERVER_BIN" "${ARGS[@]}"
