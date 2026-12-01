<?php

/* ============================================================
 * iDevicePro TEAM
 * DEVELOPER: SHERZOD99
 * ============================================================ */

/**
 * iDevicePro Hide Account — serial + build-seal validation.
 *
 * Answers plain text: AUTHORIZED or UNAUTHORIZED.
 *
 * Two things are checked:
 *   1. the serial is registered for this service and not expired
 *   2. the build seal matches the one registered for that serial
 *
 * The seal is what makes a patched copy useless: a modified binary produces a
 * different SHA-256, so even a copy with the local check removed is refused
 * here. A request without a seal is accepted only when the row has no seal
 * stored (older registrations).
 *
 * Query:
 *   serial   device serial number (required)
 *   service  service key, defaults to hide_account
 *   seal     bundle seal from the app (optional but expected)
 */

declare(strict_types=1);

require_once __DIR__ . '/config.php';

header('Content-Type: text/plain; charset=utf-8');
header('Cache-Control: no-store, no-cache, must-revalidate, max-age=0');
header('Pragma: no-cache');

error_reporting(E_ALL);
ini_set('display_errors', '0');

const IDP_SERVICE = 'hide_account';

// ============================================================
// iDevicePro TEAM — helpers
// ============================================================

function idp_log(string $message): void
{
    @file_put_contents(
        __DIR__ . '/check_serial_hidden_debug.log',
        '[' . date('Y-m-d H:i:s') . '] ' . $message . "\n",
        FILE_APPEND
    );
}

function idp_out(bool $ok): never
{
    echo $ok ? 'AUTHORIZED' : 'UNAUTHORIZED';
    exit;
}

function idp_get(array $keys): string
{
    foreach ($keys as $key) {
        if (isset($_GET[$key]) && trim((string) $_GET[$key]) !== '') {
            return trim((string) $_GET[$key]);
        }
        if (isset($_POST[$key]) && trim((string) $_POST[$key]) !== '') {
            return trim((string) $_POST[$key]);
        }
    }
    return '';
}

function idp_db(): PDO
{
    if (isset($GLOBALS['pdo']) && $GLOBALS['pdo'] instanceof PDO) {
        return $GLOBALS['pdo'];
    }
    if (isset($GLOBALS['conn']) && $GLOBALS['conn'] instanceof PDO) {
        return $GLOBALS['conn'];
    }

    $host = defined('DB_HOST') ? DB_HOST : 'localhost';
    $name = defined('DB_NAME') ? DB_NAME : '';
    $user = defined('DB_USER') ? DB_USER : '';
    $pass = defined('DB_PASS') ? DB_PASS : '';

    return new PDO(
        "mysql:host={$host};dbname={$name};charset=utf8mb4",
        $user,
        $pass,
        [
            PDO::ATTR_ERRMODE            => PDO::ERRMODE_EXCEPTION,
            PDO::ATTR_DEFAULT_FETCH_MODE => PDO::FETCH_ASSOC,
            PDO::ATTR_EMULATE_PREPARES   => false,
        ]
    );
}

function idp_table_exists(PDO $pdo, string $table): bool
{
    try {
        $st = $pdo->prepare('SHOW TABLES LIKE ?');
        $st->execute([$table]);
        return (bool) $st->fetchColumn();
    } catch (Throwable) {
        return false;
    }
}

function idp_columns(PDO $pdo, string $table): array
{
    $cols = [];
    try {
        foreach ($pdo->query("DESCRIBE `{$table}`")->fetchAll(PDO::FETCH_ASSOC) as $row) {
            $cols[strtolower($row['Field'])] = $row['Field'];
        }
    } catch (Throwable) {
    }
    return $cols;
}

function idp_norm(string $value): string
{
    return preg_replace('/[^A-Z0-9]/', '', strtoupper(trim($value))) ?? '';
}

function idp_status_ok(?string $status): bool
{
    $s = strtolower(trim((string) $status));
    return in_array($s, ['', 'active', 'completed', 'complete', 'success', 'done', 'approved', '1'], true);
}

function idp_expires_ok(?string $expiresAt): bool
{
    if (trim((string) $expiresAt) === '') {
        return true;
    }
    $ts = strtotime((string) $expiresAt);
    return !$ts || $ts >= time();
}

/**
 * Finds a registration row for the serial.
 *
 * Returns the row plus the seal stored for it (empty when the row predates
 * seals). The seal column is looked up under a few names so the panel works
 * with an existing schema.
 */
function idp_find(PDO $pdo, string $table, string $serial): ?array
{
    if (!idp_table_exists($pdo, $table)) {
        return null;
    }

    $cols = idp_columns($pdo, $table);
    $serialCols = [];
    foreach (['serial', 'sn', 'imei', 'udid'] as $name) {
        if (isset($cols[$name])) {
            $serialCols[] = $cols[$name];
        }
    }
    if (!$serialCols) {
        return null;
    }

    $norm = idp_norm($serial);
    $where = [];
    $params = [];
    foreach ($serialCols as $col) {
        $where[]  = "`{$col}` = ?";
        $params[] = $serial;
        $where[]  = "UPPER(TRIM(`{$col}`)) = ?";
        $params[] = strtoupper(trim($serial));
        $where[]  = "REPLACE(REPLACE(REPLACE(UPPER(TRIM(`{$col}`)), ' ', ''), '-', ''), '_', '') = ?";
        $params[] = $norm;
    }

    $order = isset($cols['id']) ? " ORDER BY `{$cols['id']}` DESC" : '';
    $sql = "SELECT * FROM `{$table}` WHERE (" . implode(' OR ', $where) . "){$order} LIMIT 20";
    $st = $pdo->prepare($sql);
    $st->execute($params);

    while ($raw = $st->fetch(PDO::FETCH_ASSOC)) {
        $row = [];
        foreach ($raw as $k => $v) {
            $row[strtolower((string) $k)] = $v;
        }

        if (!idp_status_ok($row['status'] ?? 'active')) {
            idp_log("BAD_STATUS table={$table} serial={$serial}");
            continue;
        }
        if (!idp_expires_ok($row['expires_at'] ?? '')) {
            idp_log("EXPIRED table={$table} serial={$serial}");
            continue;
        }

        // Service must match when the row records one.
        $rowService = strtolower(trim((string) ($row['service_key'] ?? $row['service'] ?? '')));
        if ($rowService !== '' && $rowService !== IDP_SERVICE) {
            idp_log("WRONG_SERVICE table={$table} serial={$serial} got={$rowService}");
            continue;
        }

        // Seal, when the schema has one.
        $seal = '';
        foreach (['build_seal', 'seal', 'app_seal', 'bundle_seal'] as $name) {
            if (isset($row[$name]) && trim((string) $row[$name]) !== '') {
                $seal = strtolower(trim((string) $row[$name]));
                break;
            }
        }

        return ['row' => $row, 'seal' => $seal, 'table' => $table];
    }

    return null;
}

// ============================================================
// iDevicePro TEAM — request
// ============================================================

try {
    $serial  = idp_get(['serial', 'sn', 'imei', 'udid', 'SerialNumber', 'SN', 'IMEI', 'serial_number']);
    $service = strtolower(idp_get(['service', 'service_key', 'service_type', 'tool'])) ?: IDP_SERVICE;
    $seal    = strtolower(idp_get(['seal', 'build_seal', 'app_seal']));

    if ($serial === '') {
        idp_log('BAD_REQUEST no serial uri=' . ($_SERVER['REQUEST_URI'] ?? ''));
        idp_out(false);
    }

    if ($service !== IDP_SERVICE) {
        idp_log("BAD_SERVICE got={$service} serial={$serial}");
        idp_out(false);
    }

    $pdo = idp_db();

    $found = idp_find($pdo, 'apiorders', $serial)
          ?? idp_find($pdo, 'registered_devices', $serial)
          ?? idp_find($pdo, 'device_info', $serial);

    if ($found === null) {
        idp_log("UNAUTHORIZED serial={$serial} ip=" . ($_SERVER['REMOTE_ADDR'] ?? ''));
        idp_out(false);
    }

    $storedSeal = $found['seal'];

    // A row without a stored seal is an older registration: accept it, but log
    // that the build was not attested so it can be tightened later.
    if ($storedSeal === '') {
        idp_log("AUTHORIZED_NO_SEAL serial={$serial} table={$found['table']}");
        idp_out(true);
    }

    if ($seal === '') {
        idp_log("UNAUTHORIZED_NO_SEAL_SENT serial={$serial}");
        idp_out(false);
    }

    if (!hash_equals($storedSeal, $seal)) {
        idp_log("UNAUTHORIZED_SEAL_MISMATCH serial={$serial} got={$seal} want={$storedSeal}");
        idp_out(false);
    }

    // Touch the row so the panel shows activity.
    try {
        $cols = idp_columns($pdo, $found['table']);
        $sets = [];
        if (isset($cols['last_accessed'])) {
            $sets[] = "`{$cols['last_accessed']}` = NOW()";
        }
        if (isset($cols['access_count'])) {
            $sets[] = "`{$cols['access_count']}` = COALESCE(`{$cols['access_count']}`, 0) + 1";
        }
        if ($sets && isset($cols['id'], $found['row']['id'])) {
            $pdo->prepare("UPDATE `{$found['table']}` SET " . implode(',', $sets) . " WHERE `{$cols['id']}` = ?")
                ->execute([$found['row']['id']]);
        }
    } catch (Throwable) {
    }

    idp_log("AUTHORIZED serial={$serial} table={$found['table']}");
    idp_out(true);
} catch (Throwable $e) {
    idp_log('ERROR ' . $e->getMessage() . ' line=' . $e->getLine());
    idp_out(false);
}

// ============================================================
// iDevicePro TEAM DEVELOPER (SHERZOD99)
// ============================================================
