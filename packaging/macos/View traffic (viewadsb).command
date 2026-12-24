#!/bin/bash
# Shows the aircraft received by the readsb that "Start feeding RealTraffic" runs.
# Set READSB_DRY_RUN=1 to print the viewadsb command instead of running it.

cd "$(dirname "$0")" || exit 1

# viewadsb connects to 127.0.0.1 port 30005 on its own
command=(./viewadsb)

if [ "${READSB_DRY_RUN:-}" = "1" ]; then
    echo "Dry run, this is the command:"
    printf '%s\n' "${command[*]}"
    exit 0
fi

echo "Connecting to readsb on this Mac. \"Start feeding RealTraffic.command\" has to be running."
echo "Keys: f shows the status of the feed and back, s sorts the list, Ctrl-C ends the view."
sleep 3
"${command[@]}"
