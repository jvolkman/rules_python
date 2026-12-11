"""Helper binary that registers a SIGTERM handler and waits for a signal."""

import signal
import time


def _handle_sigterm(signum, _frame):
    print(f"CAUGHT_SIGNAL={signum}", flush=True)
    raise SystemExit(42)


def main() -> int:
    signal.signal(signal.SIGTERM, _handle_sigterm)
    print("READY", flush=True)
    deadline = time.monotonic() + 10.0
    while time.monotonic() < deadline:
        time.sleep(0.05)
    print("TIMED_OUT", flush=True)
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
