#!/bin/bash
# Receives ADS-B with an RTL-SDR dongle and feeds RealTraffic.
# Set READSB_DRY_RUN=1 to print the readsb command instead of running it.

cd "$(dirname "$0")" || exit 1

uuid_file="realtraffic_uuid.txt"
uuid_pattern='^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}$'

echo
echo "RealTraffic feeder"
echo "=================="
echo

uuid=""
if [ -f "$uuid_file" ]; then
    uuid=$(tr -d '[:space:]' < "$uuid_file")
    if ! [[ "$uuid" =~ $uuid_pattern ]]; then
        echo "The feeder UUID stored in $uuid_file is not valid, please enter it again."
        uuid=""
    fi
fi

if [ -z "$uuid" ]; then
    echo "Your feeder UUID tells RealTraffic which account this feed belongs to."
    echo "Copy it from https://www.flyrealtraffic.com/account/feeder"
    echo
    while true; do
        if ! read -r -p "Paste your feeder UUID and press Enter: " uuid; then
            echo
            echo "No UUID entered."
            exit 1
        fi
        uuid=$(printf '%s' "$uuid" | tr -d '[:space:]')
        if [[ "$uuid" =~ $uuid_pattern ]]; then
            break
        fi
        echo "That does not look like a UUID. It has this form: 01234567-89ab-cdef-0123-456789abcdef"
    done
    if printf '%s\n' "$uuid" > "$uuid_file"; then
        echo "Saved in $uuid_file, I will not ask again. Delete that file to enter another one."
    else
        echo "Could not save the UUID in $uuid_file, I will have to ask again next time."
    fi
    echo
fi

command=(./readsb --quiet
    --device-type rtlsdr --gain auto
    --net --net-bind-address 127.0.0.1 --net-bo-port 30005
    --net-connector "feed.flyrealtraffic.com,30004,beast_reduce_plus_out,uuid=$uuid")

if [ "${READSB_DRY_RUN:-}" = "1" ]; then
    echo "Dry run, this is the command:"
    printf '%s\n' "${command[*]}"
    exit 0
fi

echo "Starting the receiver and sending what it hears to RealTraffic."
echo "- Leave this window open while you feed. Closing it stops the feed."
echo "- To stop, press Ctrl-C in this window."
echo "- To see the aircraft you receive, open \"View traffic (viewadsb).command\"."
echo "- If the internet connection drops, readsb reconnects by itself."
echo

stopped=0
trap 'stopped=1' INT
"${command[@]}"
status=$?
trap - INT

echo
if [ "$stopped" -eq 1 ] || [ "$status" -eq 0 ]; then
    echo "Stopped. You are no longer feeding."
    exit 0
fi

echo "readsb ended with an error (status $status), the reason is in the lines above."
echo "- \"no supported devices found\": plug in the RTL-SDR dongle and start again."
echo "- \"error opening the RTLSDR device\": another program is using the dongle, close it first."
if xattr -p com.apple.quarantine ./readsb > /dev/null 2>&1; then
    echo "- macOS may have blocked readsb because it was downloaded. Allow this folder with:"
    printf '    xattr -dr com.apple.quarantine "%s"\n' "$PWD"
fi
exit "$status"
