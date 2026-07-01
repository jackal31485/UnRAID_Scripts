#!/bin/bash

# =========================================================
# Multi-Location Archive Compressor
# Unraid / Linux
# UPDATED SAFE VERSION
# =========================================================
#
# FEATURES
# --------
# ✔ Multiple watch locations
# ✔ Compress folders to .tar.zst
# ✔ Convert .tar.gz -> .tar.zst
# ✔ Verification after compression
# ✔ Safe deletion after verification
# ✔ Handles spaces safely
# ✔ Optional recursive mode
# ✔ Depth-first recursive processing
# ✔ Prevents parent/child deletion conflicts
# ✔ Linux-native archives
#
# =========================================================

# ---------------------------------------------------------
# CONFIG
# ---------------------------------------------------------

WATCH_DIRS=(
"/mnt/user/Media_Archive/TV Shows/TV_Shows_Loki_Brit_Archive"
"/mnt/user/Media_Archive/TV Shows/TV_Shows_Loki_Archive"
"/mnt/user/Media_Archive/TV Shows/TV_Shows_Loki_4K_Archive"
)

LOG_DIR="/mnt/user/logs"
LOG_FILE="${LOG_DIR}/archive_compressor.log"

# Compression level
# 1-19
# Recommended:
# 5 = fast
# 10 = balanced
# 15+ = slower but smaller
ZSTD_LEVEL=10

# Delete source folders after successful archive?
DELETE_SOURCE=true

# Delete original .tar.gz after conversion?
DELETE_TARGZ=true

# Recursive mode?
#
# false:
#   Compress top-level folders only
#
# true:
#   Compress nested folders depth-first
#
RECURSIVE=true

# Skip folders modified recently
# Prevents compressing active downloads
#
# 0 disables age checking
#
MIN_AGE_DAYS=3

# ---------------------------------------------------------
# INIT
# ---------------------------------------------------------

mkdir -p "$LOG_DIR"

exec > >(tee -a "$LOG_FILE") 2>&1

echo "=================================================="
echo " Multi-Location Archive Compressor"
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
# COMPRESS FOLDER
# ---------------------------------------------------------

compress_folder() {

    local SOURCE_FOLDER="$1"

    if [ ! -d "$SOURCE_FOLDER" ]; then

        echo "[SKIP] Missing folder:"
        echo "$SOURCE_FOLDER"
        echo ""

        return
    fi

    local BASENAME
    BASENAME=$(basename "$SOURCE_FOLDER")

    local PARENT
    PARENT=$(dirname "$SOURCE_FOLDER")

    local ARCHIVE_PATH="${PARENT}/${BASENAME}.tar.zst"

    # already archived?
    if [ -f "$ARCHIVE_PATH" ]; then

        echo "[SKIP] Archive already exists:"
        echo "$ARCHIVE_PATH"
        echo ""

        return
    fi

    echo "[COMPRESS]"
    echo "$SOURCE_FOLDER"

    tar \
        --use-compress-program="zstd -${ZSTD_LEVEL} -T0" \
        -cf "$ARCHIVE_PATH" \
        -C "$PARENT" \
        "$BASENAME"

    if [ $? -ne 0 ]; then

        echo "[ERROR] Compression failed!"
        rm -f "$ARCHIVE_PATH"
        echo ""

        return
    fi

    echo "[SUCCESS]"
    echo "$ARCHIVE_PATH"

    # -----------------------------------------------------
    # VERIFY ARCHIVE
    # -----------------------------------------------------

    echo "[VERIFYING]"

    tar --zstd -tf "$ARCHIVE_PATH" >/dev/null 2>&1

    if [ $? -ne 0 ]; then

        echo "[ERROR] Verification failed!"

        rm -f "$ARCHIVE_PATH"

        echo ""

        return
    fi

    echo "[VERIFIED]"

    # -----------------------------------------------------
    # DELETE SOURCE
    # -----------------------------------------------------

    if [ "$DELETE_SOURCE" = true ]; then

        echo "Deleting source folder..."

        rm -rf "$SOURCE_FOLDER"

    fi

    echo ""
}

# ---------------------------------------------------------
# CONVERT TAR.GZ -> TAR.ZST
# ---------------------------------------------------------

convert_targz() {

    local SOURCE_FILE="$1"

    if [ ! -f "$SOURCE_FILE" ]; then
        return
    fi

    local OUTPUT_FILE
    OUTPUT_FILE="${SOURCE_FILE%.tar.gz}.tar.zst"

    if [ -f "$OUTPUT_FILE" ]; then

        echo "[SKIP] Already converted:"
        echo "$OUTPUT_FILE"
        echo ""

        return
    fi

    echo "[CONVERT]"
    echo "$SOURCE_FILE"

    gzip -dc "$SOURCE_FILE" | zstd -${ZSTD_LEVEL} -T0 -o "$OUTPUT_FILE"

    if [ $? -ne 0 ]; then

        echo "[ERROR] Conversion failed!"

        rm -f "$OUTPUT_FILE"

        echo ""

        return
    fi

    # verify converted archive

    tar --zstd -tf "$OUTPUT_FILE" >/dev/null 2>&1

    if [ $? -ne 0 ]; then

        echo "[ERROR] Verification failed!"

        rm -f "$OUTPUT_FILE"

        echo ""

        return
    fi

    echo "[VERIFIED]"
    echo "$OUTPUT_FILE"

    if [ "$DELETE_TARGZ" = true ]; then

        echo "Deleting original tar.gz..."

        rm -f "$SOURCE_FILE"

    fi

    echo ""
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

    # -----------------------------------------------------
    # RECURSIVE MODE
    # -----------------------------------------------------

    if [ "$RECURSIVE" = true ]; then

        echo "[MODE] Recursive (depth-first)"
        echo ""

        find "$WATCH_DIR" \
            -mindepth 1 \
            -type d \
            -mtime +$MIN_AGE_DAYS | \
            awk '{ print length, $0 }' | \
            sort -rn | \
            cut -d" " -f2- | while read -r FOLDER

        do

            if [ ! -d "$FOLDER" ]; then
                continue
            fi

            compress_folder "$FOLDER"

        done

    else

        # -------------------------------------------------
        # TOP-LEVEL MODE
        # -------------------------------------------------

        echo "[MODE] Top-level only"
        echo ""

        find "$WATCH_DIR" \
            -mindepth 1 \
            -maxdepth 1 \
            -type d \
            -mtime +$MIN_AGE_DAYS | while read -r FOLDER

        do

            compress_folder "$FOLDER"

        done

    fi

    # -----------------------------------------------------
    # CONVERT TAR.GZ
    # -----------------------------------------------------

    echo ""
    echo "Scanning for .tar.gz files..."
    echo ""

    find "$WATCH_DIR" \
        -type f \
        -name "*.tar.gz" | while read -r FILE

    do

        convert_targz "$FILE"

    done

done

# ---------------------------------------------------------
# FINISH
# ---------------------------------------------------------

echo "=================================================="
echo " COMPLETED"
echo "=================================================="
echo "Finished: $(date)"
echo ""