#!/bin/bash
# Quick check of a build, used by the release workflow on every platform:
#   packaging/smoke_test.sh <folder with readsb and viewadsb>
# Only uses 127.0.0.1, needs no receiver and no internet connection.

set -eu

dir=$(cd "${1:-.}" && pwd)
exe=""
if [ -f "$dir/readsb.exe" ]; then
    exe=".exe"
fi
readsb="$dir/readsb$exe"
viewadsb="$dir/viewadsb$exe"

work=$(mktemp -d "$PWD/smoke.XXXXXX")
pids=()

cleanup() {
    status=$?
    for pid in ${pids[@]+"${pids[@]}"}; do
        kill "$pid" 2>/dev/null || true
    done
    if [ "$status" -ne 0 ]; then
        echo "smoke test FAILED (exit $status)"
        for f in "$work"/*.log; do
            if [ -f "$f" ]; then
                echo "--- $f"
                tail -n 40 "$f"
            fi
        done
    fi
    rm -rf "$work"
    exit "$status"
}
trap cleanup EXIT

echo "== version"
"$readsb" --version > "$work/version.log" 2>&1
cat "$work/version.log"
grep -q "^readsb version: [0-9]" "$work/version.log"

echo "== demodulator: 5 seconds of noise from an I/Q file"
head -c 24000000 /dev/urandom > "$work/noise.iq"
# readsb reports the end of the file as an abnormal exit with status 1, a crash is 128 or more
status=0
"$readsb" --quiet --device-type ifile --ifile "$work/noise.iq" --iformat UC8 --stats > "$work/ifile.log" 2>&1 || status=$?
if [ "$status" -gt 1 ]; then
    echo "exit status $status"
    exit 1
fi
grep -i "samples processed" "$work/ifile.log"

echo "== network: one message from raw input via readsb and its Beast output to viewadsb"
"$readsb" --quiet --net --net-bind-address 127.0.0.1 --net-ri-port 31001 --net-bo-port 31005 --auto-exit 60 > "$work/readsb.log" 2>&1 &
readsb_pid=$!
pids+=("$readsb_pid")
sleep 3
"$viewadsb" --no-interactive --net-connector 127.0.0.1,31005,beast_in > "$work/viewadsb.log" 2>&1 &
pids+=("$!")

ok=0
for _ in 1 2 3 4 5 6 7 8 9 10; do
    sleep 1
    # a well known test message: KLM1023, address 4840d6
    (exec 3<>/dev/tcp/127.0.0.1/31001 && printf '*8D4840D6202CC371C32CE0576098;\n' >&3 && sleep 1) || true
    if grep -qi "4840d6" "$work/viewadsb.log"; then
        ok=1
        break
    fi
done
if [ "$ok" -ne 1 ]; then
    echo "viewadsb did not show the message"
    exit 1
fi
grep -i -m 3 "4840d6\|KLM1023" "$work/viewadsb.log"

echo "== clean exit on SIGINT"
kill -INT "$readsb_pid" 2>/dev/null
for _ in 1 2 3 4 5 6 7 8 9 10; do
    if ! kill -0 "$readsb_pid" 2>/dev/null; then
        break
    fi
    sleep 1
done
if kill -0 "$readsb_pid" 2>/dev/null; then
    echo "readsb still running 10 seconds after SIGINT"
    exit 1
fi
wait "$readsb_pid" || { echo "readsb exit status $?"; exit 1; }

echo "smoke test passed"
