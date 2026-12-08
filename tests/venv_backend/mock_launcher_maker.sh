#!/usr/bin/env bash
set -euo pipefail

launcher="$1"
launch_info="$2"
output="$3"

{
  printf '#!/usr/bin/env bash\n'
  printf 'set -euo pipefail\n'
  printf 'export MOCK_LAUNCHER_MAKER_USED=1\n'
  printf "MOCK_EMBEDDED_LAUNCH_INFO=\$(cat <<'__MOCK_LAUNCH_INFO_EOF__'\n"
  cat "$launch_info"
  printf '__MOCK_LAUNCH_INFO_EOF__\n'
  printf ')\n'
  printf 'export MOCK_EMBEDDED_LAUNCH_INFO\n'
  tail -n +2 "$launcher"
} > "$output"
chmod +x "$output"
