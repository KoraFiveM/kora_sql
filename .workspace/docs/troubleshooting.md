---
title: Troubleshooting
sidebar_position: 6
---

## FAILED TO START in the console

The message after it is the real cause. Common ones:

- `no mysql_connection_string convar set` - add it to `server.cfg` with `set`, before `ensure kora_sql`.
- `connection string is missing a database name` - add `/dbname` to the URI or `database=` to the semicolon form.
- `kora_sql_statement_cache x total connections ... over the safe ceiling of 8000` - lower the cache or pool sizes.
- Authentication errors fail immediately. Only network-type errors are retried (`database unavailable ... retry N`).

## Calls hang or fail with KORA_SQL_ACQUIRE_TIMEOUT or Queue limit reached

Every connection in a pool is busy. Look at `/kora_sql slow`, raise the pool size convars, or fix the slow queries. `Queue limit reached.` means more than `kora_sql_pool_queue_limit` callers are waiting.

## A resource asks for oxmysql or mysql-async and will not start

`dependency 'oxmysql'`/`'mysql-async'` and the `@oxmysql/lib/MySQL.lua`/`@mysql-async/lib/MySQL.lua` includes resolve to kora_sql through its `provide` lines. Check that kora_sql is installed and starts before the resource, and that no real oxmysql or mysql-async resource exists: a real one takes precedence. A different path such as `@oxmysql/dist/build.js` has no copy in kora_sql and is reported missing; edit that manifest. If ox_inventory reports `requires version '2.7.3' of 'oxmysql'`, kora_sql or kora_lib was not started before it. See [Installation](./installation.md).

## Multi-statement query refused

Split the SQL, or set `kora_sql_allow_multiple_statements true` knowing the injection risk.

## Queued rows never appear

Check the console for dead-letter lines and query `kora_sql_deadletter`. Unknown columns, values too long or NULLs in NOT NULL columns are never retried. A warning about the conflict key not being a PRIMARY/UNIQUE index means upserts will insert duplicates.

## Results look different from oxmysql

Check `kora_sql_ox_typecast`. It applies only on the oxmysql path; `Kora.sql.*` returns raw mysql2 shapes (for example `TINYINT(1)` as a number).

## Schema differences are only warnings

`ensureTable` never alters existing columns unless `modify = true` and every safe-modify condition holds. See [Schema management](./api/schema.md).

## Connection string password leaked

Use `set`, not `setr` or `sets`, for `mysql_connection_string`, and rotate the password.
