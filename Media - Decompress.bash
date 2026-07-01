#!/bin/bash

# =========================================================
# Multi-Location Archive Decompressor
# Unraid / Linux
# UPDATED SAFE VERSION
# =========================================================
#
# FEATURES
# --------
# ✔ Multiple watch locations
# ✔ Recursive extraction support
# ✔ Nested .tar.zst extraction
# ✔ Depth-first processing
# ✔ Safe extraction verification
# ✔ Prevents duplicate extraction
# ✔ Handles spaces safely
# ✔ Optional archive deletion
# ✔ Linux-native extraction
#
# =========================================================

# ---------------------------------------------------------
# CONFIG
# ---------------------------------------------------------

WATCH_DIRS=(
"/mnt/user/Media/TV Shows/TV_Shows_Loki_Brit"
"/mnt/user/Media/TV Shows/TV_Shows_Loki"
"/mnt/user/Media/TV Shows/TV_Shows_Loki_4K"
)

LOG_DIR="/mnt/user/logs"
LOG_FILE="${LOG_DIR}/archive_decompressor.log"

# Delete archive after successful extraction?
DELETE_ARCHIVE=true

# Recursive extraction?
#
# false:
#   only extract archives found initially
#
# true:
#   continue extracting nested archives
#
RECURSIVE=true

# Maximum recursive passes
# Prevents infinite loops
MAX_PASSES=10

# ---------------------------------------------------------
# INIT
# ---------------------------------------------------------

mkdir -p "$LOG_DIR"

exec > >(tee -a "$LOG_FILE") 2>&1

echo "=================================================="
echo " Multi-Location Archive Decompressor"
echo "=================================================="
echo "Started: $(date)"
echo ""

# ---------------------------------------------------------
# CHECK DEPENDENCIES
# ---------------------------------------------------------

if ! command -v zstd >/dev/null 2>&1; then
    echo "ERROR: zstd not installed!"
    exit 1
fi

# ---------------------------------------------------------
# EXTRACT FUNCTION
# ---------------------------------------------------------

extract_archive() {

    local ARCHIVE="$1"

    if [ ! -f "$ARCHIVE" ]; then
        return
    fi

    local PARENT
    PARENT=$(dirname "$ARCHIVE")

    local NAME
    NAME=$(basename "$ARCHIVE" .tar.zst)

    local TARGET_DIR="${PARENT}/${NAME}"

    # -----------------------------------------------------
    # SKIP IF ALREADY EXTRACTED
    # -----------------------------------------------------

    if [ -d "$TARGET_DIR" ]; then

        echo "[SKIP]"
        echo "$TARGET_DIR already exists"
        echo ""

        return
    fi

    echo "[EXTRACT]"
    echo "$ARCHIVE"

    # -----------------------------------------------------
    # VERIFY ARCHIVE BEFORE EXTRACTION
    # -----------------------------------------------------

    tar --zstd -tf "$ARCHIVE" >/dev/null 2>&1

    if [ $? -ne 0 ]; then

        echo "[ERROR] Archive verification failed!"
        echo "$ARCHIVE"
        echo ""

        return
    fi

    echo "[VERIFIED]"

    # -----------------------------------------------------
    # EXTRACT
    # -----------------------------------------------------

    tar --zstd -xf "$ARCHIVE" -C "$PARENT"

    if [ $? -ne 0 ]; then

        echo "[ERROR] Extraction failed!"
        echo ""

        return
    fi

    echo "[SUCCESS]"
    echo "$TARGET_DIR"

    # -----------------------------------------------------
    # DELETE ARCHIVE
    # -----------------------------------------------------

    if [ "$DELETE_ARCHIVE" = true ]; then

        echo "Deleting archive..."

        rm -f "$ARCHIVE"

    fi

    echo ""
}

# ---------------------------------------------------------
# RECURSIVE EXTRACTION PASS
# ---------------------------------------------------------

process_watch_dir() {

    local WATCH_DIR="$1"

    local PASS=1

    while true
    do

        echo "--------------------------------------------------"
        echo "Recursive Pass: $PASS"
        echo "--------------------------------------------------"
        echo ""

        FOUND=0

        # -------------------------------------------------
        # DEPTH-FIRST PROCESSING
        # -------------------------------------------------

        find "$WATCH_DIR" \
            -type f \
            -name "*.tar.zst" | \
            awk '{ print length, $0 }' | \
            sort -rn | \
            cut -d" " -f2- | while read -r FILE

        do

            if [ -f "$FILE" ]; then

                FOUND=1

                extract_archive "$FILE"

            fi

        done

        # -------------------------------------------------
        # STOP CONDITIONS
        # -------------------------------------------------

        REMAINING=$(find "$WATCH_DIR" -type f -name "*.tar.zst" | wc -l)

        if [ "$RECURSIVE" != true ]; then

            break

        fi

        if [ "$REMAINING" -eq 0 ]; then

            echo "No remaining archives."
            echo ""

            break

        fi

        PASS=$((PASS+1))

        if [ "$PASS" -gt "$MAX_PASSES" ]; then

            echo "[WARNING]"
            echo "Maximum recursive passes reached."
            echo ""

            break

        fi

    done
}

# ---------------------------------------------------------
# PROCESS WATCH DIRECTORIES
# ---------------------------------------------------------

for WATCH_DIR in "${WATCH_DIRS[@]}"
do

    echo "=================================================="
    echo "Scanning:"
    echo "$WATCH_DIR"
    echo "=================================================="
    echo ""

    if [ ! -d "$WATCH_DIR" ]; then

        echo "[WARNING] Missing directory:"
        echo "$WATCH_DIR"
        echo ""

        continue
    fi

    process_watch_dir "$WATCH_DIR"

done

# ---------------------------------------------------------
# FINISH
# ---------------------------------------------------------

echo "=================================================="
echo " COMPLETED"
echo "=================================================="
echo "Finished: $(date)"
echo ""