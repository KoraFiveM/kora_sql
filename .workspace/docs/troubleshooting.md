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

kora_lib's boot patcher rewrites `dependency 'oxmysql'`/`'mysql-async'` and the `@oxmysql/lib/MySQL.lua`/`@mysql-async/lib/MySQL.lua` includes to kora_sql. Check that kora_lib starts before the resource and look for `[kora_lib:ox_patcher]` lines in the console. If it logs `needs a write grant`, restart the server once. If it logs `is granted in grants.cfg but the write was still refused`, add the `exec` line it prints to `server.cfg`. If ox_inventory reports `requires version '2.7.3' of 'oxmysql'`, kora_sql was not started before it. Remove any real oxmysql or mysql-async. See [Installation](./installation.md).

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
