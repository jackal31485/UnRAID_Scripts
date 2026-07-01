#!/bin/bash

# =========================================================
# Plex Daily Health Monitor
# Unraid / binhex-plexpass
# =========================================================

# ---------------------------------------------------------
# CONFIG
# ---------------------------------------------------------

DB_DIR="/mnt/user/appdata/binhex-plexpass/Plex Media Server/Plug-in Support/Databases"

MAIN_DB="${DB_DIR}/com.plexapp.plugins.library.db"
BLOB_DB="${DB_DIR}/com.plexapp.plugins.library.blobs.db"

LOG_DIR="/mnt/user/logs"
LOG_FILE="${LOG_DIR}/plex_health_monitor.log"

# WAL warning threshold (MB)
WAL_WARNING_SIZE=1024

# ---------------------------------------------------------
# INIT
# ---------------------------------------------------------

mkdir -p "$LOG_DIR"

exec > >(tee -a "$LOG_FILE") 2>&1

echo "======================================="
echo " Plex Daily Health Monitor"
echo "======================================="
echo "Started: $(date)"
echo ""

# ---------------------------------------------------------
# FIND PLEX SQLITE
# ---------------------------------------------------------

PLEX_SQLITE=$(find / -iname "Plex SQLite" 2>/dev/null | head -n 1)

if [ -z "$PLEX_SQLITE" ]; then

    echo "ERROR: Plex SQLite not found!"
    exit 1

fi

echo "Using Plex SQLite:"
echo "$PLEX_SQLITE"
echo ""

# ---------------------------------------------------------
# INTEGRITY CHECK
# ---------------------------------------------------------

echo "Integrity Check:"
echo ""

RESULT=$("$PLEX_SQLITE" "$MAIN_DB" \
"PRAGMA integrity_check;" 2>/dev/null)

echo "$RESULT"
echo ""

# ---------------------------------------------------------
# WAL SIZE CHECK
# ---------------------------------------------------------

MAIN_WAL="${MAIN_DB}-wal"
BLOB_WAL="${BLOB_DB}-wal"

MAIN_WAL_MB=0
BLOB_WAL_MB=0

if [ -f "$MAIN_WAL" ]; then

    MAIN_WAL_MB=$(du -m "$MAIN_WAL" | awk '{print $1}')

fi

if [ -f "$BLOB_WAL" ]; then

    BLOB_WAL_MB=$(du -m "$BLOB_WAL" | awk '{print $1}')

fi

echo "Main WAL: ${MAIN_WAL_MB} MB"
echo "Blob WAL: ${BLOB_WAL_MB} MB"
echo ""

# ---------------------------------------------------------
# HEALTH STATUS
# ---------------------------------------------------------

if [[ "$RESULT" == *"ok"* ]]; then

    echo "Database Integrity: HEALTHY"

else

    echo "WARNING: Corruption detected!"

fi

echo ""

if [ "$MAIN_WAL_MB" -gt "$WAL_WARNING_SIZE" ]; then

    echo "WARNING: Main WAL exceeds ${WAL_WARNING_SIZE} MB"

fi

if [ "$BLOB_WAL_MB" -gt "$WAL_WARNING_SIZE" ]; then

    echo "WARNING: Blob WAL exceeds ${WAL_WARNING_SIZE} MB"

fi

echo ""
echo "Completed: $(date)"
echo ""