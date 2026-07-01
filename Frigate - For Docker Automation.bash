#!/bin/bash

# Set your container name here
CONTAINER_NAME="frigate"

# Get the current hour in 24h format
HOUR=$(date +%H)

# Define active ranges: 6 AM–11:59 AM (6–11), 6 PM–11:59 PM (18–23)
if [[ "$HOUR" -ge 6 && "$HOUR" -lt 12 ]] || [[ "$HOUR" -ge 18 && "$HOUR" -lt 24 ]]; then
    # Within active window, ensure container is running
    if [ "$(docker inspect -f '{{.State.Running}}' $CONTAINER_NAME)" != "true" ]; then
        echo "Starting container: $CONTAINER_NAME"
        docker start "$CONTAINER_NAME"
    fi
else
    # Outside active window, stop the container if running
    if [ "$(docker inspect -f '{{.State.Running}}' $CONTAINER_NAME)" == "true" ]; then
        echo "Stopping container: $CONTAINER_NAME"
        docker stop "$CONTAINER_NAME"
    fi
fi
