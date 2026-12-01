-- ============================================================
-- iDevicePro TEAM
-- DEVELOPER: SHERZOD99
-- ============================================================
--
-- Registration helpers for iDevicePro Hide Account.
--
-- The panel already has apiorders / registered_devices / device_info. This file
-- only adds what the build-seal check needs and shows how to register a device.
--
-- Run once on the panel database.

-- ------------------------------------------------------------
-- 1. Add the seal column when it is missing
-- ------------------------------------------------------------

SET @db := DATABASE();

SET @has_seal := (
    SELECT COUNT(*) FROM information_schema.COLUMNS
    WHERE TABLE_SCHEMA = @db AND TABLE_NAME = 'apiorders' AND COLUMN_NAME = 'build_seal'
);

SET @sql := IF(@has_seal = 0,
    'ALTER TABLE `apiorders` ADD COLUMN `build_seal` VARCHAR(64) NULL DEFAULT NULL',
    'SELECT "build_seal already present" AS note');
PREPARE stmt FROM @sql; EXECUTE stmt; DEALLOCATE PREPARE stmt;

-- Same for the fallback tables, so a registration can live in any of them.
SET @has_seal2 := (
    SELECT COUNT(*) FROM information_schema.COLUMNS
    WHERE TABLE_SCHEMA = @db AND TABLE_NAME = 'registered_devices' AND COLUMN_NAME = 'build_seal'
);
SET @sql2 := IF(@has_seal2 = 0,
    'ALTER TABLE `registered_devices` ADD COLUMN `build_seal` VARCHAR(64) NULL DEFAULT NULL',
    'SELECT "build_seal already present" AS note');
PREPARE stmt2 FROM @sql2; EXECUTE stmt2; DEALLOCATE PREPARE stmt2;

-- ------------------------------------------------------------
-- 2. Register a device
-- ------------------------------------------------------------
--
-- Replace the placeholders:
--   <SERIAL>  the device serial number (Settings > General > About)
--   <SEAL>    the value printed by scripts/stamp-seal.sh
--   <USER>    the panel user id that owns the order
--
-- A row without a seal still authorizes (older registrations), but a row WITH a
-- seal refuses every build whose seal differs — that is what stops a patched
-- copy.

-- INSERT INTO `apiorders`
--     (`serial`, `service_key`, `status`, `expires_at`, `user_id`, `build_seal`, `created_at`)
-- VALUES
--     ('<SERIAL>', 'hide_account', 'active', DATE_ADD(NOW(), INTERVAL 365 DAY), <USER>, '<SEAL>', NOW());

-- ------------------------------------------------------------
-- 3. Useful queries
-- ------------------------------------------------------------

-- See what is registered for this tool:
-- SELECT id, serial, status, expires_at, build_seal
-- FROM `apiorders`
-- WHERE service_key = 'hide_account'
-- ORDER BY id DESC
-- LIMIT 50;

-- Revoke a device:
-- UPDATE `apiorders` SET status = 'revoked' WHERE serial = '<SERIAL>';

-- Extend a device:
-- UPDATE `apiorders` SET expires_at = DATE_ADD(NOW(), INTERVAL 365 DAY) WHERE serial = '<SERIAL>';

-- Attach a seal to an existing registration:
-- UPDATE `apiorders` SET build_seal = '<SEAL>' WHERE serial = '<SERIAL>';

-- ============================================================
-- iDevicePro TEAM DEVELOPER (SHERZOD99)
-- ============================================================
