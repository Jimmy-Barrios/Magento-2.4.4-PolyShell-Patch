#!/bin/bash
# =============================================================================
# PolyShell Pre-Write Validation Patch — Magento 2.4.4 / PHP 7.4
# Target: vendor/magento/framework/Api/ImageProcessor.php
#
# Adds pre-write filename extension validation to ImageProcessor.php,
# blocking polyglot webshell uploads BEFORE any file I/O occurs.
#
# Two-layer defense:
#   Layer 1 (NEW):  Rejects non-image filenames before file touches disk
#   Layer 2 (EXISTING): setAllowedExtensions() on the Uploader as fallback
#
# Functionally equivalent to markshust/magento2-module-polyshell-patch
# but does not require PHP 8.1+ or Composer installation.
#
# USAGE: Run each step interactively. Do NOT execute this file as a script.
#        Copy/paste each numbered block into your terminal one at a time.
#        Verify expected output at each step before proceeding.
#
# Author: Jimmy Barrios (github.com/jimmy-barrios)
# Date:   2026-03-26
# =============================================================================

MAGENTO_ROOT="/var/www/html"
TARGET_FILE="${MAGENTO_ROOT}/vendor/magento/framework/Api/ImageProcessor.php"
ALLOWED_EXT='["jpg", "jpeg", "gif", "png"]'

# =============================================================================
# STEP 1 — Backup
# =============================================================================
echo "[1/8] Backing up ImageProcessor.php..."
sudo cp "${TARGET_FILE}" "${TARGET_FILE}.bak.$(date +%Y%m%d%H%M%S)"

# =============================================================================
# STEP 2 — Pre-flight checks
# =============================================================================
echo "[2/8] Verifying existing setAllowedExtensions patch is in place..."
if ! grep -q "setAllowedExtensions" "${TARGET_FILE}"; then
    echo "FATAL: setAllowedExtensions() not found. Is your Layer 2 patch applied?"
    exit 1
fi

echo "[2/8] Checking that pre-write validation is not already applied..."
if grep -q "PolyShell pre-write validation" "${TARGET_FILE}"; then
    echo "SKIP: Pre-write validation block already exists. Nothing to do."
    exit 0
fi

echo "[2/8] Verifying required imports..."
if ! grep -q "use Magento\\\\Framework\\\\Exception\\\\InputException;" "${TARGET_FILE}"; then
    echo "FATAL: InputException import not found."
    exit 1
fi
if ! grep -q "use Magento\\\\Framework\\\\Phrase;" "${TARGET_FILE}"; then
    echo "FATAL: Phrase import not found."
    exit 1
fi

# =============================================================================
# STEP 3 — Apply patch
# =============================================================================
echo "[3/8] Inserting pre-write filename validation..."
sudo sed -i '/\$this->uploader->setAllowedExtensions/i\
        // PolyShell pre-write validation - reject non-image extensions before file touches disk\
        $fileName = $imageContent->getName();\
        $fileExtension = strtolower(pathinfo($fileName, PATHINFO_EXTENSION));\
        if (!in_array($fileExtension, ["jpg", "jpeg", "gif", "png"], true)) {\
            throw new InputException(new Phrase(\
                '"'"'File extension \"%1\" is not allowed. Allowed: jpg, jpeg, gif, png.'"'"',\
                [$fileExtension]\
            ));\
        }' "${TARGET_FILE}"

# =============================================================================
# STEP 4 — Verify patch content
# =============================================================================
echo "[4/8] Verifying patch was inserted..."
if ! grep -q "PolyShell pre-write validation" "${TARGET_FILE}"; then
    echo "FATAL: Patch insertion failed. Restore from backup."
    exit 1
fi
echo "       Pre-write validation block found."

# =============================================================================
# STEP 5 — PHP syntax check
# =============================================================================
echo "[5/8] Running PHP syntax check..."
if ! php -l "${TARGET_FILE}"; then
    echo "FATAL: Syntax error detected. Restore from backup immediately:"
    echo "  sudo cp ${TARGET_FILE}.bak.* ${TARGET_FILE}"
    exit 1
fi

# =============================================================================
# STEP 6 — Restart PHP-FPM
#
# Use 'restart' not 'reload' — reload (SIGUSR2) may not flush opcache
# depending on opcache.validate_timestamps setting.
# =============================================================================
echo "[6/8] Restarting PHP-FPM..."
PHP_FPM_SERVICE=$(systemctl list-units --type=service --no-legend | grep -oP 'php[\d.]+-fpm\.service' | head -1)
if [ -z "${PHP_FPM_SERVICE}" ]; then
    echo "WARNING: Could not detect PHP-FPM service name. Restart manually."
else
    sudo systemctl restart "${PHP_FPM_SERVICE}"
    echo "       Restarted ${PHP_FPM_SERVICE}"
fi

# =============================================================================
# STEP 7 — Verify PHP-FPM is running
# =============================================================================
echo "[7/8] Checking PHP-FPM status..."
if [ -n "${PHP_FPM_SERVICE}" ]; then
    sudo systemctl is-active --quiet "${PHP_FPM_SERVICE}" && echo "       ${PHP_FPM_SERVICE} is active." || echo "FATAL: PHP-FPM failed to start."
fi

# =============================================================================
# STEP 8 — Summary
# =============================================================================
echo "[8/8] Patch applied. Verify both layers:"
echo ""
echo "  Pre-write validation (pathinfo check):"
grep -n "PolyShell pre-write validation" "${TARGET_FILE}"
echo ""
echo "  Uploader restriction (setAllowedExtensions):"
grep -n "setAllowedExtensions" "${TARGET_FILE}"
echo ""
echo "Smoke test your site:"
echo "  curl -s -o /dev/null -w '%{http_code}' https://your-domain.com/"
echo ""

# =============================================================================
# ROLLBACK
# =============================================================================
# If anything goes wrong:
#
#   sudo cp /var/www/html/vendor/magento/framework/Api/ImageProcessor.php.bak.YYYYMMDDHHMMSS \
#           /var/www/html/vendor/magento/framework/Api/ImageProcessor.php
#   sudo systemctl restart php7.4-fpm
#   curl -s -o /dev/null -w "%{http_code}" https://your-domain.com/
# =============================================================================
