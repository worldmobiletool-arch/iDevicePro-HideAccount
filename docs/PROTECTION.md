<!-- ==========================================================
     iDevicePro TEAM
     DEVELOPER: SHERZOD99
     ========================================================== -->

# Защита IPA — как устроено и что делать

Документ для тебя, не для пользователей. Здесь всё, что нужно, чтобы
защитить сборку и понять, что реально можно, а что нет.

---

## 1. Что защищаем и от кого

| Угроза | Реально? | Наша защита |
|---|---|---|
| Пользователь патчит бинарник | Да, всегда возможно | Seal + серверная аттестация |
| Меняет Info.plist / имя | Да | Seal покрывает bundle id и версию |
| Переподписывает своим сертификатом | Да | Seal покрывает provisioning profile |
| Подделывает ответ сервера | Нет | HTTPS + проверка на сервере |
| Копирует IPA другому человеку | Да | Проверка serial на сервере |
| Убирает проверку из кода | Да | Сервер откажет без правильного seal |

**Честно:** на устройстве, которое контролирует пользователь, нельзя сделать
приложение абсолютно неподделываемым. Но можно сделать так, что **подделанная
копия не работает** — и это мы делаем.

---

## 2. Три слоя защиты

### Слой 1 — Bundle seal (локально)

`Nugget/Core/IntegrityGuard.swift` считает SHA-256 от:

1. исполняемого файла приложения
2. строки `bundleId|version|build`
3. `embedded.mobileprovision` (если есть)

Любое изменение бинарника, имени или подписи меняет хеш.

### Слой 2 — Серверная аттестация (главное)

Приложение отправляет на панель:

```
https://www.idevicepro.ru/panel/check_serial_hidden.php
    ?serial=<SERIAL>
    &service=hide_account
    &seal=<SEAL>
```

Сервер отвечает `AUTHORIZED` только если:

- serial зарегистрирован
- статус `active`
- не истёк `expires_at`
- **seal совпадает с записанным в базе**

Это ключевой слой: даже если пользователь вырежет локальную проверку целиком,
сервер откажет, потому что seal пропатченного бинарника не совпадёт.

### Слой 3 — Реакция на подделку

При несовпадении:

- очищается кэш авторизации
- запуск блокируется
- показывается сообщение «This copy has been modified»

---

## 3. Как собрать защищённую версию

### Шаг 1 — собрать IPA

```bash
./scripts/build-ipa.sh Release
```

### Шаг 2 — получить seal

```bash
./scripts/stamp-seal.sh build/iDeviceProHideAccount.app
```

Скрипт напечатает:

```
bundle:  com.idevicepro.hideaccount 9.7.10 (12)
seal:    a1b2c3d4e5f6...
```

### Шаг 3 — пересобрать с seal

Скрипт уже вписал seal в `IntegrityGuard.swift`. Пересобери:

```bash
./scripts/build-ipa.sh Release
```

### Шаг 4 — записать seal в базу

```sql
UPDATE apiorders SET build_seal = 'a1b2c3d4e5f6...' WHERE serial = '<SERIAL>';
```

Или для всех сразу (одна сборка — один seal):

```sql
UPDATE apiorders SET build_seal = 'a1b2c3d4e5f6...' WHERE service_key = 'hide_account';
```

### Шаг 5 — проверить

```bash
curl "https://www.idevicepro.ru/panel/check_serial_hidden.php?serial=<SERIAL>&service=hide_account&seal=<SEAL>"
# AUTHORIZED

curl "https://www.idevicepro.ru/panel/check_serial_hidden.php?serial=<SERIAL>&service=hide_account&seal=wrong"
# UNAUTHORIZED
```

---

## 4. Что установить на сервер

Файлы в папке `server/`:

| Файл | Куда | Что делает |
|---|---|---|
| `check_serial_hidden.php` | `/panel/` | Проверка serial + seal |
| `register_device.sql` | выполнить в БД | Добавляет колонку `build_seal` |

**Важно:** `check_serial_hidden.php` требует `config.php` рядом (он уже есть
у тебя в `/panel/`).

---

## 5. Регистрация устройства

```sql
INSERT INTO `apiorders`
    (`serial`, `service_key`, `status`, `expires_at`, `user_id`, `build_seal`, `created_at`)
VALUES
    ('F17D3CX5N6XM', 'hide_account', 'active',
     DATE_ADD(NOW(), INTERVAL 365 DAY), 1, '<SEAL>', NOW());
```

Отозвать:

```sql
UPDATE `apiorders` SET status = 'revoked' WHERE serial = 'F17D3CX5N6XM';
```

Продлить:

```sql
UPDATE `apiorders` SET expires_at = DATE_ADD(NOW(), INTERVAL 365 DAY)
WHERE serial = 'F17D3CX5N6XM';
```

---

## 6. Ограничения — читать обязательно

### Что защита НЕ делает

- **Не мешает джейлбрейкнутому устройству** запустить что угодно. Но без
  правильного seal сервер не даст авторизацию.
- **Не защищает от перехвата трафика** на устройстве с установленным
  сертификатом MITM. Для этого нужен certificate pinning (не сделан).
- **Не скрывает логику.** Swift-код читается в IDA/Ghidra. Защита в том, что
  понимание логики не помогает — нужен правильный seal.

### Что можно усилить дальше

1. **Certificate pinning** — прибить сертификат панели в коде, чтобы MITM не
   работал.
2. **Обфускация** — Swift-код можно прогнать через обфускатор, но это ломает
   читаемость и усложняет поддержку.
3. **Серверная выдача бэкапа** — сейчас бэкап вшит в IPA. Если отдавать его
   только после успешной проверки, украденный IPA бесполезен.
4. **Срок жизни seal** — привязывать seal к дате сборки, чтобы старые сборки
   перестали работать.

---

## 7. Проверка перед выдачей

- [ ] `check_serial_hidden.php` отвечает `AUTHORIZED` на зарегистрированный serial
- [ ] отвечает `UNAUTHORIZED` на незарегистрированный
- [ ] отвечает `UNAUTHORIZED` при неверном seal
- [ ] `build_seal` записан в базе для всех активных устройств
- [ ] IPA подписан и устанавливается
- [ ] приложение запускается и показывает экран Hide Account
- [ ] лог показывает `Checking serial number: ... registration...`
- [ ] после успешной проверки идёт `Starting Hide Account`

---

<!-- iDevicePro TEAM DEVELOPER (SHERZOD99) -->
