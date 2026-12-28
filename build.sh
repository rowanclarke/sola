#!/usr/bin/env bash

CONTAINER="flutter-cargokit"

case "$1" in
  clear)
    docker exec -i flutter-cargokit rm -r /root/.local/share/com.example.sola
    ;;
  reset)
    docker compose down; docker compose up -d
    ;;
  gen)
    docker exec -it "$CONTAINER" sh -c "cd rust && dart run ffigen --config ffigen.yaml"
    ;;
  run)
    docker exec -d "$CONTAINER" sh -c 'while true; do socat TCP-LISTEN:3000,fork,reuseaddr TCP:127.0.0.1:3001; sleep 1; done'
    docker exec -it "$CONTAINER" flutter run --vm-service-port=3001
    ;;
  pair)
    docker exec -it "$CONTAINER" adb pair "$2"
    ;;
  connect)
    docker exec -it "$CONTAINER" adb connect "$2"
    ;;
  list)
    docker exec -it "$CONTAINER" adb devices
    ;;
  *)
    echo "Usage: $0 {clear|gen|run|pair|connect|list|reset}"
    exit 1
    ;;
esac
