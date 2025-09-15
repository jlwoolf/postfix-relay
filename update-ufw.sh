#!/bin/bash

# This script monitors the IP address of RELAY_CLIENT and updates ufw rules accordingly.
# It should be run with sudo privileges.
# Example: sudo ./update-ufw.sh

: "${RELAY_CLIENT?Need to set RELAY_CLIENT}"

CURRENT_IP=""

echo "Starting ufw update script for '$RELAY_CLIENT'..."

while true; do
    NEW_IP=$(getent hosts "$RELAY_CLIENT" | awk '{ print $1 }')

    if [ -z "$NEW_IP" ]; then
        echo "WARNING: Could not resolve IP for RELAY_CLIENT: $RELAY_CLIENT. Skipping ufw update."
    elif [ "$NEW_IP" != "$CURRENT_IP" ]; then
        echo "IP for '$RELAY_CLIENT' has changed. Old: '$CURRENT_IP', New: '$NEW_IP'."

        if [ -n "$CURRENT_IP" ]; then
            echo "Removing old ufw rule for '$CURRENT_IP' on port 2525..."
            ufw delete allow from "$CURRENT_IP" to any port 2525
        fi

        echo "Adding new ufw rule for '$NEW_IP' on port 2525..."
        ufw allow from "$NEW_IP" to any port 2525

        CURRENT_IP=$NEW_IP
        echo "ufw rules updated successfully."
    fi

    sleep 60
done
