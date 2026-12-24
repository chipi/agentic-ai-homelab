#!/bin/sh
# svc-1: index.html is 640 marko:marko (gid 1000; it holds the logins table). nginx's workers take the nginx user's
# groups from this container's /etc/group, so that user joins a group with gid 1000 before nginx starts.
grep -q '^hubowner:' /etc/group || addgroup -g 1000 hubowner
addgroup nginx hubowner
