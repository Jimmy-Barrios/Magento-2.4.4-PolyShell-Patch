# PolyShell Pre-Write Validation Patch — Magento 2.4.4 / PHP 7.4

A temporary, non-Composer patch that adds pre-write filename extension validation to Magento's `ImageProcessor.php`, blocking the PolyShell webshell upload exploit on environments where the official Composer-based fix cannot be applied.

## The Vulnerability

**CVE:** PolyShell (Magento ImageProcessor arbitrary file upload)

Magento's REST API endpoint `/rest/V1/guest-carts/{token}/items` accepts image uploads through `ImageProcessor::processImageContent()`. The attack sends a polyglot payload a file that is simultaneously a valid image header and executable PHP with a filename like `68d4533.635index.php`. Magento writes this file to disk *before* the Uploader's `setAllowedExtensions()` check has a chance to reject it, resulting in a webshell dropped directly into the webroot.

This is an unauthenticated, zero-interaction exploit. No admin credentials are required.

## Why Not the Official Fix?

The [markshust/magento2-module-polyshell-patch](https://github.com/markshust/docker-magento/issues/1070) Composer module provides a proper two-class fix (`ImageContentValidatorExtension` + `ImageProcessorRestrictExtensions`), but it requires **PHP 8.1+**. Environments still running Magento 2.4.4 on PHP 7.4 cannot install it.

This patch provides the same two-layer defense via a direct `sed` edit to the core file.

## What the Patch Does

Inserts a filename extension check **before any file I/O occurs** in `processImageContent()`:

```php
// PolyShell pre-write validation - reject non-image extensions before file touches disk
$fileName = $imageContent->getName();
$fileExtension = strtolower(pathinfo($fileName, PATHINFO_EXTENSION));
if (!in_array($fileExtension, ["jpg", "jpeg", "gif", "png"], true)) {
    throw new InputException(new Phrase(
        'File extension "%1" is not allowed. Allowed: jpg, jpeg, gif, png.',
        [$fileExtension]
    ));
}
```

This creates a two-layer defense:

| Layer | Mechanism | When It Fires |
|-------|-----------|---------------|
| **1 (NEW)** | `pathinfo()` extension check | Before any file touches disk |
| **2 (EXISTING)** | `setAllowedExtensions()` on the Uploader | During upload processing (fallback) |

If Layer 1 catches a `.php` extension, an `InputException` is thrown immediately. No file is written. The attack is dead.

## Target Environment

- Magento 2.4.4 (Open Source)
- PHP 7.4
- Nginx + PHP-FPM
- File: `vendor/magento/framework/Api/ImageProcessor.php`

## Repository Contents

```
├── README.md
└── polyshell-patch.sh    # The patch script (bash)
```

## Usage

**Do NOT execute `polyshell-patch.sh` as a script.** Run each step one at a time, verify the expected output at each step before moving on.

```bash
# Edit MAGENTO_ROOT at the top if your webroot isn't /var/www/html
# Then copy/paste each step block into your terminal individually
```

Each step prints expected output inline. If a pre-flight check fails (missing `setAllowedExtensions`, missing imports, patch already applied), stop and investigate before continuing. The first step creates a timestamped `.bak` file you can restore from at any point.

## Rollback

```bash
sudo cp /var/www/html/vendor/magento/framework/Api/ImageProcessor.php.bak.YYYYMMDDHHMMSS \
        /var/www/html/vendor/magento/framework/Api/ImageProcessor.php
sudo systemctl restart php7.4-fpm
```

## This Is a Temporary Fix

This is a core file edit. It will be overwritten by any `composer update` or Magento upgrade. This is a temporary fix until Adobe releases patch/HotFix for this vulnerability.

## Author

**Jimmy Barrios** Cybersecurity Analyst / IT Operations Lead
- Web: [jimmybarrios.com](https://jimmybarrios.com)
- GitHub: [@jimmy-barrios](https://github.com/jimmy-barrios)
- YouTube: [@_Jimmybarrios](https://youtube.com/@_Jimmybarrios)

