#!/bin/bash

URL="https://cvebot.cfbotszone.com"
QUERIES=(
    '{"text": "help"}'
    '{"text": "CVE-2024-31880"}'
    '{"text": "2024-31880"}'
    '{"text": "31880"}'
    '{"text": "kev"}'
    '{"text": "kev 5"}'
    '{"text": "microsoft kev"}'
    '{"text": "microsoft"}'
    '{"text": "apache critical"}'
    '{"text": "today"}'
    '{"text": "today critical"}'
    '{"text": "today kev"}'
    '{"text": "new"}'
    '{"text": "new 24h"}'
    '{"text": "new 5d"}'
    '{"text": "epss"}'
    '{"text": "search sql injection"}'
)

for query in "${QUERIES[@]}"; do
    echo "Testing query: $query"
    echo "JSON:"
    curl -X POST "$URL" -H "Content-Type: application/json" -H "Accept: application/json" -H "User-Agent: cvebot" -d "$query" 2>/dev/null
    echo -e "\nTXT:"
    curl -X POST "$URL" -H "Content-Type: application/json" -H "Accept: text/plain" -H "User-Agent: cvebot" -d "$query" 2>/dev/null
    echo -e "\n---\n"
done