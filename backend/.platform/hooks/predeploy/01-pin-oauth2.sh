#!/bin/bash
# Pin the Google token endpoints to reachable Google frontend IPs.
#
# Why: the VPC resolver returns Google anycast IPs (e.g. 192.178.x.x /
# 142.250.x.x) that have no working route from af-south-1, so every OAuth
# token fetch times out and all Firebase Admin auth calls fail. These IPs
# are standard Google frontend addresses that serve *.google.com /
# *.googleapis.com via SNI and were verified reachable from the instance.
set -e

for entry in \
  "142.251.168.95 oauth2.googleapis.com" \
  "172.217.112.4 oauth2.googleapis.com" \
  "142.251.168.95 accounts.google.com" \
  "172.217.112.4 accounts.google.com"; do
  host=$(echo "$entry" | awk '{print $2}')
  if ! grep -qF "$entry" /etc/hosts; then
    echo "$entry" >> /etc/hosts
    echo "Pinned $host"
  fi
done
