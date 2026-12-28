#!/usr/bin/env bash

CONTAINER="flutter-cargokit"

docker exec -i "$CONTAINER" flutter debug_adapter
