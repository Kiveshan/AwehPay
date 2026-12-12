#!/bin/bash
# Pin oauth2.googleapis.com to reachable Google frontend IPs.
#
# Why: the VPC resolver returns Google anycast IPs (e.g. 192.178.x.x /
# 142.250.x.x) that have no working route from af-south-1, so every OAuth
# token fetch times out and all Firebase Admin auth calls fail. These IPs
# are standard Google frontend addresses that serve *.googleapis.com via SNI
# and were verified reachable from the instance.
set -e

HOSTS_LINE_1="142.251.168.95 oauth2.googleapis.com"
HOSTS_LINE_2="172.217.112.4 oauth2.googleapis.com"

if ! grep -qF "$HOSTS_LINE_1" /etc/hosts; then
  printf '%s\n%s\n' "$HOSTS_LINE_1" "$HOSTS_LINE_2" >> /etc/hosts
  echo "Pinned oauth2.googleapis.com to reachable Google IPs"
else
  echo "oauth2.googleapis.com already pinned in /etc/hosts"
fi
