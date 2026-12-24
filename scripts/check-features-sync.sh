#!/usr/bin/env bash
# check-features-sync.sh: keep docs/FEATURES.md (and docs/features/*.md when split) true to the code.
#
#   bash scripts/check-features-sync.sh [repo-root]
#
# Supports two layouts:
#   - Split: docs/FEATURES.md is an index pointing to topic files under docs/features/*.md,
#     each carrying a 6-column feature registry table.
#   - Single file: docs/FEATURES.md holds the 6-column feature registry table directly.
#
# Fails (exit 1) when:
#   - docs/FEATURES.md is missing, a registry table header is missing, or a
#     row has the wrong cell count;
#   - in split layout, a docs/features/*.md file is not referenced from docs/FEATURES.md;
#   - a row has an empty Feature or Owner cell, an empty User doc cell, or a
#     Status that is not shipped, planned, experimental or deprecated;
#   - a shipped row cites no code path, or cites a backticked path in
#     "Code entrypoints" or "Tests / Verification proof" that does not exist;
#   - a top-level package under internal/ has no row that names it;
#   - a CLI verb in cmd/repokit/main.go has no row that names `repokit <verb>`.
# The last two checks only run in a repo that has internal/ or
# cmd/repokit/main.go, so adopters with a different layout are not punished.
# bash 3.2 safe: no mapfile, no associative arrays.
set -euo pipefail

ROOT="${1:-$(git rev-parse --show-toplevel 2>/dev/null || pwd)}"
cd "${ROOT}"

INDEX_FILE=docs/FEATURES.md
FEATURES_DIR=docs/features
HEADER='| Feature | Status | Owner | Code entrypoints | Tests / Verification proof | User doc |'
STATUSES='shipped planned experimental deprecated'

if [ ! -f "${INDEX_FILE}" ]; then
  echo "features-sync: ${INDEX_FILE} is missing" >&2
  exit 1
fi

errors=0
err() {
  echo "features-sync: $*" >&2
  errors=$((errors + 1))
}

trim() {
  local s="$1"
  s="${s#"${s%%[![:space:]]*}"}"
  s="${s%"${s##*[![:space:]]}"}"
  printf '%s' "${s}"
}

# path_exists <token>: a file, a directory, or a glob that matches something.
path_exists() {
  local p="${1%/}"
  case "${p}" in
    *'*'* | *'?'*)
      compgen -G "${p}" >/dev/null 2>&1
      ;;
    *)
      [ -e "${p}" ]
      ;;
  esac
}

# check_paths <file> <line> <feature> <column label> <cell> [require-one]
check_paths() {
  local file="$1" lineno="$2" feature="$3" label="$4" cell="$5" require="${6:-}"
  local rest tok found=0
  rest="${cell}"
  while :; do
    case "${rest}" in
      *'`'*'`'*) ;;
      *) break ;;
    esac
    rest="${rest#*\`}"
    tok="${rest%%\`*}"
    rest="${rest#*\`}"
    case "${tok}" in
      */* | *.md | *.sh | *.go | *.toml) ;;
      *) continue ;;
    esac
    found=$((found + 1))
    if ! path_exists "${tok}"; then
      err "${file}:${lineno}: shipped row '${feature}' cites missing ${label} path: ${tok}"
    fi
  done
  if [ -n "${require}" ] && [ "${found}" -eq 0 ]; then
    err "${file}:${lineno}: shipped row '${feature}' cites no backticked ${label} path"
  fi
}

# Collect registry table files: if docs/FEATURES.md holds the registry table
# header itself, stay in single-file mode (ignoring prose docs/features/*.md).
# Enter split mode only when docs/FEATURES.md has no registry table header and
# docs/features/*.md holds topic files.
FILES=()
split_mode=0
if ! grep -qF -- "${HEADER}" "${INDEX_FILE}" && [ -d "${FEATURES_DIR}" ]; then
  for f in "${FEATURES_DIR}"/*.md; do
    [ -e "${f}" ] || continue
    case "${f}" in
      */README.md) continue ;;
    esac
    FILES+=("${f}")
  done
  if [ "${#FILES[@]}" -gt 0 ]; then
    split_mode=1
  fi
fi

if [ "${split_mode}" -eq 0 ]; then
  FILES=("${INDEX_FILE}")
fi

rows=0
shipped=0

check_table_file() {
  local file="$1"
  if [ -L "${file}" ] || [ ! -f "${file}" ]; then
    err "${file}: must be a regular file"
    return
  fi

  if [ "${split_mode}" -eq 1 ]; then
    local base rel
    base="${file##*/}"
    rel="features/${base}"
    if ! grep -qF -- "${file}" "${INDEX_FILE}" && ! grep -qF -- "${rel}" "${INDEX_FILE}"; then
      err "${file} is not indexed in ${INDEX_FILE}; add it to the Topics table"
    fi
  fi

  local header_line sep_line sep file_rows lineno line body pipes
  local c_feature c_status c_owner c_code c_tests c_doc
  local feature status owner

  header_line=$(grep -nF -- "${HEADER}" "${file}" | head -n 1 | cut -d: -f1 || true)
  if [ -z "${header_line}" ]; then
    err "${file}: table header not found; expected: ${HEADER}"
    return
  fi

  sep_line=$((header_line + 1))
  sep=$(sed -n "${sep_line}p" "${file}")
  case "${sep}" in
    '|---|---|---|---|---|---|' | '| --- | --- | --- | --- | --- | --- |') ;;
    *) err "${file}:${sep_line}: expected the table separator row after the header" ;;
  esac

  file_rows=0
  lineno=${sep_line}
  while IFS= read -r line; do
    lineno=$((lineno + 1))
    case "${line}" in
      '|'*) ;;
      *) break ;;
    esac
    file_rows=$((file_rows + 1))
    rows=$((rows + 1))
    body="${line#|}"
    body="${body%|}"
    pipes="${body//[^|]/}"
    if [ "${#pipes}" -ne 5 ]; then
      err "${file}:${lineno}: expected 6 cells, found $((${#pipes} + 1))"
      continue
    fi
    IFS='|' read -r c_feature c_status c_owner c_code c_tests c_doc <<EOF
${body}
EOF
    feature=$(trim "${c_feature}")
    status=$(trim "${c_status}")
    owner=$(trim "${c_owner}")
    [ -n "${feature}" ] || err "${file}:${lineno}: empty Feature cell"
    [ -n "${owner}" ] || err "${file}:${lineno}: '${feature}' has an empty Owner cell"
    [ -n "$(trim "${c_doc}")" ] || err "${file}:${lineno}: '${feature}' has an empty User doc cell"
    case " ${STATUSES} " in
      *" ${status} "*) ;;
      *) err "${file}:${lineno}: '${feature}' has unknown Status '${status}' (want one of: ${STATUSES})" ;;
    esac
    if [ "${status}" = "shipped" ]; then
      shipped=$((shipped + 1))
      check_paths "${file}" "${lineno}" "${feature}" "Code entrypoints" "${c_code}" require
      check_paths "${file}" "${lineno}" "${feature}" "Tests / Verification proof" "${c_tests}"
    fi
  done < <(tail -n +$((sep_line + 1)) "${file}")

  if [ "${file_rows}" -eq 0 ]; then
    err "${file}: the registry table has no rows"
  fi
}

for f in "${FILES[@]}"; do
  check_table_file "${f}"
done

if [ "${rows}" -eq 0 ]; then
  err "the feature registry has no rows"
fi

target_label="${INDEX_FILE}"
if [ "${split_mode}" -eq 1 ]; then
  target_label="${FEATURES_DIR}/*.md"
fi

# On repokit itself every top-level package under internal/ has a row. An
# adopter without internal/ skips this check entirely.
if [ -d internal ]; then
  for dir in internal/*/; do
    [ -d "${dir}" ] || continue
    pkg="${dir%/}"
    if ! grep -qF -- "\`${pkg}/" "${FILES[@]}"; then
      err "package ${pkg}/ has no row in ${target_label}; add one in this PR"
    fi
  done
fi

# On repokit itself every CLI verb named in the main switch of
# cmd/repokit/main.go has a row that spells it as `repokit <verb>`.
verbs=""
if [ -f cmd/repokit/main.go ]; then
  verbs=$(sed -n '/switch verb {/,/^	}/p' cmd/repokit/main.go | grep -o '"[a-z][a-z]*"' | tr -d '"' | sort -u)
  for v in ${verbs}; do
    if ! grep -qF -- "\`repokit ${v}\`" "${FILES[@]}" && ! grep -qF -- "\`repokit ${v} " "${FILES[@]}"; then
      err "CLI verb '${v}' has no row in ${target_label}; add one that names \`repokit ${v}\`"
    fi
  done
fi

# cmd/ packages beyond repokit get a sync reminder only (exit stays 0).
reminders=0
for dir in cmd/*/; do
  [ -d "${dir}" ] || continue
  pkg="${dir%/}"
  if ! grep -qF -- "\`${pkg}/" "${FILES[@]}"; then
    echo "features-sync: reminder: ${pkg}/ has no row in ${target_label}; add one in this PR"
    reminders=$((reminders + 1))
  fi
done

if [ "${errors}" -ne 0 ]; then
  echo "features-sync: FAILED (${errors} problem(s) in ${target_label})" >&2
  exit 1
fi

if [ "${split_mode}" -eq 1 ]; then
  echo "features-sync: PASS (${rows} rows across ${#FILES[@]} files, ${shipped} shipped, ${reminders} package reminder(s))"
else
  echo "features-sync: PASS (${rows} rows, ${shipped} shipped, ${reminders} package reminder(s))"
fi
