#!/usr/bin/env bash
set -euo pipefail

piper_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/../speech-provider-piper" && pwd)"
fixture="$(mktemp -d)"
trap 'rm -f -- "$fixture"/*; rmdir -- "$fixture"' EXIT

cp "$piper_dir/generate_snapcraft.sh" "$piper_dir/snapcraft.yaml.in" \
  "$piper_dir/validate_yaml.py" "$fixture/"
printf 'existing manifest\n' > "$fixture/expected.yaml"
cp "$fixture/expected.yaml" "$fixture/snapcraft.yaml"

expect_failure() {
  local diagnostic="$1"
  if bash "$fixture/generate_snapcraft.sh" > "$fixture/log" 2>&1; then
    echo "Expected generation to fail: $diagnostic" >&2
    exit 1
  fi
  if ! grep -Fq -- "$diagnostic" "$fixture/log"; then
    echo "Expected diagnostic: $diagnostic" >&2
    cat "$fixture/log" >&2
    exit 1
  fi
  cmp "$fixture/expected.yaml" "$fixture/snapcraft.yaml"
}

expect_failure 'required input is missing or unreadable'

printf 'en-US: [\n' > "$fixture/voices.yaml"
expect_failure 'duplicate or invalid YAML in'

printf 'en-US:\n  test_phrase: Hello\n  voices: [amy-medium]\nen-US:\n  test_phrase: Hello\n  voices: [ryan-medium]\n' > "$fixture/voices.yaml"
expect_failure 'duplicate YAML key '\''en-US'\'' (first defined at line 1)'

printf 'en-US:\n  test_phrase: Hello\n  voices: [amy-medium]\n  voices: [ryan-medium]\n' > "$fixture/voices.yaml"
expect_failure 'duplicate YAML key '\''voices'\'' (first defined at line 3)'

printf 'en-US: {test_phrase: Hello, voices: []}\n' > "$fixture/voices.yaml"
expect_failure 'must have a non-empty test_phrase and voices list'

printf '%s\n' 'en-US: {test_phrase: Hello, voices: ["amy-medium\nryan-medium"]}' > "$fixture/voices.yaml"
expect_failure 'invalid voice ID for locale en-US'

printf 'en-US: {test_phrase: Hello, voices: [test_voice-x_low]}\n' > "$fixture/voices.yaml"
expect_failure 'invalid snap component name for en-US test_voice-x_low'

printf 'en-US: {test_phrase: Hello, voices: [amy-medium, amy-medium]}\n' > "$fixture/voices.yaml"
expect_failure 'duplicate voice component'

printf 'en-US: {test_phrase: Hello, voices: [amy-medium]}\n' > "$fixture/voices.yaml"
printf 'not: valid: yaml: [\n' > "$fixture/snapcraft.yaml.in"
expect_failure 'generated manifest must be a single YAML mapping with parts and components'

printf 'Piper manifest generator failure tests passed.\n'
