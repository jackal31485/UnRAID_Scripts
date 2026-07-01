#!/bin/bash

# =========================================================
# Plex Self-Healing Maintenance System (v3 STABLE)
# - 2 consecutive failure protection
# - safe repair trigger
# - full post-repair cleanup
# - intelligent snapshot pruning
# Unraid + binhex-plexpass
# =========================================================

# ---------------------------------------------------------
# CONFIG
# ---------------------------------------------------------

PLEX_CONTAINER="binhex-plexpass"

APPDATA="/mnt/user/appdata/binhex-plexpass"

DB_DIR="${APPDATA}/Plex Media Server/Plug-in Support/Databases"

DB_NAME="com.plexapp.plugins.library.db"

DB_PATH="${DB_DIR}/${DB_NAME}"

BLOBS_DB="${DB_DIR}/com.plexapp.plugins.library.blobs.db"

BACKUP_ROOT="/mnt/user/backups/plex"

LOG_DIR="/mnt/user/logs"

STATE_FILE="/tmp/plex_health_state.txt"

TIMESTAMP=$(date +"%Y-%m-%d_%H-%M-%S")

LOG_FILE="${LOG_DIR}/plex_selfheal.log"

MAX_WAL_MB=1024

mkdir -p "$BACKUP_ROOT"
mkdir -p "$LOG_DIR"

exec > >(tee -a "$LOG_FILE") 2>&1

echo "=================================================="
echo " Plex Self-Healing Maintenance (v3)"
echo "=================================================="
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

# ---------------------------------------------------------
# HEALTH CHECK
# ---------------------------------------------------------

echo "Checking database integrity..."
HEALTH=$("$PLEX_SQLITE" "$DB_PATH" "PRAGMA integrity_check;" 2>/dev/null)

echo "$HEALTH"
echo ""

# ---------------------------------------------------------
# STATE TRACKING (2 FAILURE RULE)
# ---------------------------------------------------------

FAIL_COUNT=0

if [ -f "$STATE_FILE" ]; then
    source "$STATE_FILE"
fi

if [[ "$HEALTH" == *"ok"* ]]; then
    CURRENT_STATE="ok"
    FAIL_COUNT=0
else
    CURRENT_STATE="fail"
    FAIL_COUNT=$((FAIL_COUNT + 1))
fi

cat > "$STATE_FILE" <<EOF
FAIL_COUNT=$FAIL_COUNT
LAST_STATE=$CURRENT_STATE
EOF

echo "Failure streak: $FAIL_COUNT"
echo ""

# ---------------------------------------------------------
# WAL CHECK
# ---------------------------------------------------------

WAL_SIZE=$(du -m "${DB_PATH}-wal" 2>/dev/null | cut -f1)
WAL_SIZE=${WAL_SIZE:-0}

BLOB_WAL_SIZE=$(du -m "${BLOBS_DB}-wal" 2>/dev/null | cut -f1)
BLOB_WAL_SIZE=${BLOB_WAL_SIZE:-0}

echo "Main WAL: ${WAL_SIZE} MB"
echo "Blob WAL: ${BLOB_WAL_SIZE} MB"
echo ""

# ---------------------------------------------------------
# DECISION LOGIC
# ---------------------------------------------------------

MAINTENANCE_REQUIRED=0
DO_REPAIR=0

if [ "$FAIL_COUNT" -ge 2 ]; then
    MAINTENANCE_REQUIRED=1
    DO_REPAIR=1
elif [ "$WAL_SIZE" -gt "$MAX_WAL_MB" ] || [ "$BLOB_WAL_SIZE" -gt "$MAX_WAL_MB" ]; then
    MAINTENANCE_REQUIRED=1
fi

if [ "$MAINTENANCE_REQUIRED" -eq 0 ]; then
    echo "System healthy - no action required"
    exit 0
fi

# ---------------------------------------------------------
# STOP PLEX
# ---------------------------------------------------------

echo "[1] Stopping Plex..."
docker stop "$PLEX_CONTAINER"
sleep 15

# ---------------------------------------------------------
# BACKUP
# ---------------------------------------------------------

echo "[2] Creating backup..."

BACKUP_DIR="${BACKUP_ROOT}/backup_${TIMESTAMP}"
mkdir -p "$BACKUP_DIR"

cp -av "${DB_DIR}"/*.db* "$BACKUP_DIR"/ 2>/dev/null

# ---------------------------------------------------------
# CLEAN WAL
# ---------------------------------------------------------

echo "[3] Cleaning WAL/SHM..."
rm -f "${DB_DIR}"/*.db-wal
rm -f "${DB_DIR}"/*.db-shm
sync

# ---------------------------------------------------------
# REPAIR (ONLY AFTER 2 FAILURES)
# ---------------------------------------------------------

if [ "$DO_REPAIR" -eq 1 ]; then

    echo ""
    echo "=================================================="
    echo " RECOVERY MODE (2 consecutive failures)"
    echo "=================================================="

    "$PLEX_SQLITE" "$DB_PATH" ".recover" > "${DB_DIR}/recovery.sql"

    if [ $? -eq 0 ]; then

        mv "$DB_PATH" "${DB_PATH}.corrupted.${TIMESTAMP}"

        sqlite3 "${DB_DIR}/repaired.db" < "${DB_DIR}/recovery.sql"

        mv "${DB_DIR}/repaired.db" "$DB_PATH"

    else
        echo "Recovery failed"
    fi
fi

# ---------------------------------------------------------
# OPTIMIZE
# ---------------------------------------------------------

echo "[4] Optimizing DB..."
"$PLEX_SQLITE" "$DB_PATH" "VACUUM;"
"$PLEX_SQLITE" "$DB_PATH" "REINDEX;"
"$PLEX_SQLITE" "$DB_PATH" "ANALYZE;"

# ---------------------------------------------------------
# CLEANUP FUNCTION
# ---------------------------------------------------------

cleanup_repair_artifacts() {

    echo ""
    echo "[CLEANUP] Removing temporary artifacts..."

    rm -f "${DB_DIR}/recovery.sql"
    rm -f "${DB_DIR}"/*.db.new
    rm -f "${DB_DIR}"/*.pre_nuclear_backup.*

    find "$DB_DIR" -maxdepth 1 -type f \
        \( -name "*.corrupt.*" -o -name "*.corrupted.*" \) \
        -mtime +1 -delete

    echo "[CLEANUP] Done."
}

# ---------------------------------------------------------
# VALIDATION
# ---------------------------------------------------------

echo "[5] Final validation..."

FINAL=$("$PLEX_SQLITE" "$DB_PATH" "PRAGMA integrity_check;" 2>/dev/null)

echo "$FINAL"

if [[ "$FINAL" == *"ok"* ]]; then

    echo ""
    echo "DATABASE HEALTHY"

    cleanup_repair_artifacts

    # -----------------------------------------------------
    # PRUNE OLD SNAPSHOTS (KEEP LAST 2)
    # -----------------------------------------------------

    echo ""
    echo "[CLEANUP] Pruning old repair snapshots..."

    ls -dt "${DB_DIR}"/intelligent_repair_* 2>/dev/null | tail -n +3 | xargs rm -rf

    echo "[CLEANUP] Snapshot pruning complete."

else
    echo ""
    echo "WARNING: Database still unhealthy after repair"
fi

# ---------------------------------------------------------
# START PLEX
# ---------------------------------------------------------

echo ""
echo "[6] Starting Plex..."
docker start "$PLEX_CONTAINER"
sleep 20

# ---------------------------------------------------------
# COMPLETE
# ---------------------------------------------------------

echo ""
echo "=================================================="
echo " SELF-HEAL COMPLETE"
echo "=================================================="
echo "Failure streak: $FAIL_COUNT"
echo "Finished: $(date)"
echo ""