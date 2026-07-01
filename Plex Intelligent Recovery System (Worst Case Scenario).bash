#!/bin/bash

# =========================================================
# Plex Intelligent Recovery System
# FINAL SAFE VERSION
# Option A -> Option B Automatic Fallback
# Unraid / binhex-plexpass
# =========================================================
#
# OPTION A
# ----------
# Conservative Recovery:
# - integrity check
# - REINDEX
# - VACUUM
# - ANALYZE
#
# OPTION B
# ----------
# Nuclear Salvage Recovery:
# - sqlite .recover
# - rebuild brand-new DB
# - optimize rebuilt DB
#
# Includes:
# - automatic backups
# - rollback protection
# - WAL cleanup
# - permission repair
# - Plex restart
# - final validation
# - old backup cleanup
#
# =========================================================

# ---------------------------------------------------------
# CONFIG
# ---------------------------------------------------------

PLEX_CONTAINER="binhex-plexpass"

DB_DIR="/mnt/user/appdata/binhex-plexpass/Plex Media Server/Plug-in Support/Databases"

MAIN_DB="${DB_DIR}/com.plexapp.plugins.library.db"
BLOB_DB="${DB_DIR}/com.plexapp.plugins.library.blobs.db"

TIMESTAMP=$(date +"%Y-%m-%d_%H-%M-%S")

BACKUP_DIR="${DB_DIR}/intelligent_repair_${TIMESTAMP}"

LOG_FILE="${DB_DIR}/plex_intelligent_repair.log"

# ---------------------------------------------------------
# BACKUP RETENTION
# ---------------------------------------------------------

# Delete successful recovery backups older than X days
BACKUP_RETENTION_DAYS=30

# ---------------------------------------------------------
# FIND PLEX SQLITE
# ---------------------------------------------------------

PLEX_SQLITE=$(find / -iname "Plex SQLite" 2>/dev/null | head -n 1)

if [ -z "$PLEX_SQLITE" ]; then

    echo "ERROR: Plex SQLite not found!"
    exit 1

fi

# ---------------------------------------------------------
# INIT
# ---------------------------------------------------------

exec > >(tee -a "$LOG_FILE") 2>&1

echo "=================================================="
echo " Plex Intelligent Recovery System"
echo "=================================================="
echo "Started: $(date)"
echo ""

echo "Using Plex SQLite:"
echo "$PLEX_SQLITE"
echo ""

mkdir -p "$BACKUP_DIR"

OPTION_A_SUCCESS=false

# ---------------------------------------------------------
# ROLLBACK
# ---------------------------------------------------------

rollback() {

    echo ""
    echo "========================================="
    echo " EMERGENCY ROLLBACK INITIATED"
    echo "========================================="

    cp -av \
    "${BACKUP_DIR}/com.plexapp.plugins.library.db" \
    "$MAIN_DB"

    if [ -f "${BACKUP_DIR}/com.plexapp.plugins.library.blobs.db" ]; then

        cp -av \
        "${BACKUP_DIR}/com.plexapp.plugins.library.blobs.db" \
        "$BLOB_DB"

    fi

    chown nobody:users "${MAIN_DB}"*
    chmod 666 "${MAIN_DB}"*

    chown nobody:users "${BLOB_DB}"*
    chmod 666 "${BLOB_DB}"*

    rm -f "${MAIN_DB}-wal"
    rm -f "${MAIN_DB}-shm"

    rm -f "${BLOB_DB}-wal"
    rm -f "${BLOB_DB}-shm"

    docker start "$PLEX_CONTAINER"

    echo ""
    echo "[ROLLBACK COMPLETE]"
    echo ""

    exit 1
}

# ---------------------------------------------------------
# STOP PLEX
# ---------------------------------------------------------

echo "[1/14] Stopping Plex..."

docker stop "$PLEX_CONTAINER"

sleep 15

# ---------------------------------------------------------
# BACKUP DATABASES
# ---------------------------------------------------------

echo ""
echo "[2/14] Creating backup..."

cp -av "${MAIN_DB}"* "$BACKUP_DIR/"

if [ -f "$BLOB_DB" ]; then

    cp -av "${BLOB_DB}"* "$BACKUP_DIR/"

fi

# ---------------------------------------------------------
# REMOVE WAL / SHM
# ---------------------------------------------------------

echo ""
echo "[3/14] Removing WAL/SHM..."

rm -f "${MAIN_DB}-wal"
rm -f "${MAIN_DB}-shm"

rm -f "${BLOB_DB}-wal"
rm -f "${BLOB_DB}-shm"

# ---------------------------------------------------------
# OPTION A
# ---------------------------------------------------------

echo ""
echo "=================================================="
echo " OPTION A - Conservative Recovery"
echo "=================================================="

echo ""
echo "[4/14] Integrity Check..."

"$PLEX_SQLITE" "$MAIN_DB" \
"PRAGMA integrity_check;"

echo ""
echo "[5/14] REINDEX..."

"$PLEX_SQLITE" "$MAIN_DB" \
"REINDEX;"

echo ""
echo "[6/14] VACUUM..."

"$PLEX_SQLITE" "$MAIN_DB" \
"VACUUM;"

echo ""
echo "[7/14] ANALYZE..."

"$PLEX_SQLITE" "$MAIN_DB" \
"ANALYZE;"

echo ""
echo "[8/14] Validating Option A..."

RESULT=$("$PLEX_SQLITE" "$MAIN_DB" \
"PRAGMA integrity_check;" 2>/dev/null)

echo "$RESULT"

if [[ "$RESULT" == *"ok"* ]]; then

    echo ""
    echo "=================================================="
    echo " OPTION A SUCCESSFUL"
    echo "=================================================="

    chown nobody:users "${MAIN_DB}"*
    chmod 666 "${MAIN_DB}"*

    chown nobody:users "${BLOB_DB}"*
    chmod 666 "${BLOB_DB}"*

    rm -f "${MAIN_DB}-wal"
    rm -f "${MAIN_DB}-shm"

    rm -f "${BLOB_DB}-wal"
    rm -f "${BLOB_DB}-shm"

    echo ""
    echo "[9/14] Starting Plex..."

    docker start "$PLEX_CONTAINER"

    sleep 30

    OPTION_A_SUCCESS=true

else

    # ---------------------------------------------------------
    # OPTION B
    # ---------------------------------------------------------

    echo ""
    echo "=================================================="
    echo " OPTION B - Nuclear Salvage"
    echo "=================================================="

    echo ""
    echo "[10/14] Preserving corrupted DB..."

    cp -av "$MAIN_DB" \
    "${MAIN_DB}.pre_nuclear_backup.${TIMESTAMP}"

    echo ""
    echo "[11/14] Exporting recoverable data..."

    "$PLEX_SQLITE" "$MAIN_DB" \
    ".recover" > "${DB_DIR}/recover.sql"

    if [ $? -ne 0 ]; then

        echo ""
        echo "ERROR: .recover export failed!"

        rollback

    fi

    # ---------------------------------------------------------
    # CLEAN RECOVER SQL
    # ---------------------------------------------------------

    echo ""
    echo "[12/14] Cleaning recover SQL..."

    sed -i '/ROLLBACK;/d' "${DB_DIR}/recover.sql"

    # ---------------------------------------------------------
    # BUILD CLEAN DB
    # ---------------------------------------------------------

    echo ""
    echo "[13/14] Building clean database..."

    mv "$MAIN_DB" "${MAIN_DB}.corrupt.${TIMESTAMP}"

    sqlite3 "${MAIN_DB}.new" \
    "PRAGMA writable_schema=ON;"

    sqlite3 "${MAIN_DB}.new" \
    < "${DB_DIR}/recover.sql"

    if [ $? -ne 0 ]; then

        echo ""
        echo "ERROR: Failed building clean DB!"

        rollback

    fi

    # ---------------------------------------------------------
    # OPTIMIZE REBUILT DB
    # ---------------------------------------------------------

    echo ""
    echo "[14/14] Optimizing rebuilt DB..."

    sqlite3 "${MAIN_DB}.new" "VACUUM;"
    sqlite3 "${MAIN_DB}.new" "REINDEX;"
    sqlite3 "${MAIN_DB}.new" "ANALYZE;"

    echo ""
    echo "Validating rebuilt DB..."

    RESULT=$(sqlite3 "${MAIN_DB}.new" \
    "PRAGMA integrity_check;" 2>/dev/null)

    echo "$RESULT"

    if [[ "$RESULT" != *"ok"* ]]; then

        echo ""
        echo "ERROR: Nuclear rebuild validation failed!"

        rollback

    fi

    # ---------------------------------------------------------
    # REPLACE DATABASE
    # ---------------------------------------------------------

    echo ""
    echo "Replacing database..."

    mv "${MAIN_DB}.new" "$MAIN_DB"

    # ---------------------------------------------------------
    # FIX PERMISSIONS
    # ---------------------------------------------------------

    echo ""
    echo "Fixing permissions..."

    chown nobody:users "${MAIN_DB}"*
    chmod 666 "${MAIN_DB}"*

    chown nobody:users "${BLOB_DB}"*
    chmod 666 "${BLOB_DB}"*

    # ---------------------------------------------------------
    # FINAL WAL CLEANUP
    # ---------------------------------------------------------

    echo ""
    echo "Final WAL cleanup..."

    rm -f "${MAIN_DB}-wal"
    rm -f "${MAIN_DB}-shm"

    rm -f "${BLOB_DB}-wal"
    rm -f "${BLOB_DB}-shm"

    # ---------------------------------------------------------
    # START PLEX
    # ---------------------------------------------------------

    echo ""
    echo "Starting Plex..."

    docker start "$PLEX_CONTAINER"

    sleep 30

fi

# ---------------------------------------------------------
# FINAL VALIDATION
# ---------------------------------------------------------

echo ""
echo "Final validation..."

if docker ps | grep -q "$PLEX_CONTAINER"; then

    echo ""

    if [ "$OPTION_A_SUCCESS" = true ]; then

        echo "=================================================="
        echo " OPTION A RECOVERY SUCCESSFUL"
        echo "=================================================="

    else

        echo "=================================================="
        echo " OPTION B RECOVERY SUCCESSFUL"
        echo "=================================================="

    fi

    # -----------------------------------------------------
    # PURGE OLD BACKUPS
    # -----------------------------------------------------

    echo ""
    echo "Purging old recovery backups..."

    find "$DB_DIR" \
        -maxdepth 1 \
        -type d \
        -name "intelligent_repair_*" \
        -mtime +$BACKUP_RETENTION_DAYS \
        -print -exec rm -rf {} \;

    find "$DB_DIR" \
        -maxdepth 1 \
        -type f \
        -name "*.pre_nuclear_backup.*" \
        -mtime +$BACKUP_RETENTION_DAYS \
        -print -delete

    find "$DB_DIR" \
        -maxdepth 1 \
        -type f \
        -name "*.corrupt.*" \
        -print -delete

    find "$DB_DIR" \
        -maxdepth 1 \
        -type f \
        -name "*.corrupted.*" \
        -print -delete

    find "$DB_DIR" \
        -maxdepth 1 \
        -type f \
        -name "*.new" \
        -print -delete

    find "$DB_DIR" \
        -maxdepth 1 \
        -type f \
        -name "recover.sql" \
        -print -delete

    echo ""
    echo "Old recovery backups purged."

    echo ""
    echo "=================================================="
    echo " RECOVERY COMPLETE"
    echo "=================================================="

else

    echo ""
    echo "ERROR: Plex failed to start!"

    rollback

fi

echo ""
echo "Finished: $(date)"
echo ""