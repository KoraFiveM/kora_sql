# kora_sql API reference

Two ways to use kora_sql: the modern `Kora.sql.*` API (recommended for new code), and
the drop-in `oxmysql` / `mysql-async` / `ghmattimysql` compat surfaces (existing
code works unmodified).

## Setup

1. Use the packaged kora_sql resource, which includes `dist/build.js` with mysql2
   bundled. No runtime `node_modules` or FiveM yarn builder is required.
2. In `server.cfg`, before any resource that queries:
   ```
   set mysql_connection_string "mysql://user:pass@localhost/kora_core?charset=utf8mb4"
   ensure kora_sql
   ```
   Use `set`, never `setr` or `sets`, for the connection string: `setr`
   replicates the convar to every client and `sets` publishes it to the server
   list, which would leak the database password.
3. Optional convars (defaults shown):
   ```
   set kora_sql_read_pool_size 16
   set kora_sql_write_pool_size 8
   set kora_sql_flush_pool_size 4        # separate pool for the write queue's flush; 0 = flush on the write pool
   set kora_sql_statement_cache 256      # cache * (read+write pools) must be <= 8000 (old name kora_sql_statement_cache still read)
   set kora_sql_default_collate utf8mb4_unicode_ci # collation for tables ensureTable creates without one; "" = server default
   set kora_sql_connect_retry_interval 2000 # ms between startup connection retries
   set kora_sql_flush_interval 250       # ms between coalescing flushes
   set kora_sql_max_pending_rows 500     # high-water mark that forces a flush
   set kora_sql_slow_threshold 150       # ms; queries slower than this hit the slow log
   set kora_sql_query_timeout 30000   # ms; read-pool statements (SELECT/SHOW/WITH/DESC) fail after this; 0 = off
   set kora_sql_acquire_timeout 30000 # ms a call may wait for a free pool connection; 0 = forever
   set kora_sql_pool_queue_limit 10000 # callers waiting per pool before new calls fail fast; 0 = unbounded
   set kora_sql_max_start_transactions 0 # concurrent startTransaction callbacks; 0 = write pool size - 2
   set kora_sql_stats_max_fingerprints 2000 # distinct query shapes kept by /kora_sql stats
   set kora_sql_verify_conflict_keys true # warn when a queued table's conflict key is not a PRIMARY/UNIQUE index
   set kora_sql_schema_allow_modify true  # ensureTable `modify = true`; false = only ever warn
   set kora_sql_allow_multiple_statements false
   set kora_sql_debug false
   ```

### TLS and connection-string options
The URI form accepts `charset`, `ssl`, `sslmode` and `connectTimeout`:
```
set mysql_connection_string "mysql://user:pass@db.example.com/kora_core?charset=utf8mb4&ssl={\"rejectUnauthorized\":true}"
```
- `ssl` is oxmysql's form: a JSON object of mysql2/Node TLS options (`ca`,
  `rejectUnauthorized`, ...) or `true` (TLS with certificate verification) /
  `false`. Any other value (`ssl=preferred`, broken JSON) is ignored with a
  warning and the connection is **unencrypted**; it never stops boot.
- `sslmode=require` encrypts without verifying the certificate;
  `verify-ca`/`verify-full` verify it; `disable`/`none` are plaintext.
  `preferred` is not supported by mysql2 and connects **unencrypted** with a warning,
  as does any unknown `sslmode` value.
- `connectTimeout` (ms) bounds opening a new connection (default 10000).

The semicolon form accepts the same keys. Any other option (for example
`multipleStatements`, `waitForConnections`) is ignored **with a warning**; pool
behaviour is configured with the convars above, never from the connection string.
Without `ssl`/`sslmode` the connection is plaintext, as before.

### Timeouts and overload
Statements routed to the read pool fail after `kora_sql_query_timeout` and are
also limited on the server (`max_execution_time` on MySQL,
`max_statement_time` on MariaDB, set per read connection). Writes are never
timed out client-side, because a timed-out write may still commit. Any call
waiting longer than `kora_sql_acquire_timeout` for a free connection fails with
`KORA_SQL_ACQUIRE_TIMEOUT` without having run. When more than
`kora_sql_pool_queue_limit` callers are already waiting, new calls fail at once
with `Queue limit reached.`. Before the database is first reachable, at most
100000 fire-and-forget `enqueue` calls are held; further calls are dropped
and logged (they never raise into the caller).

Source contributors run `yarn install` and `yarn build` after changing the JS
driver or its dependencies. Those development dependencies are not needed by
the running FiveM resource.

If MySQL is still starting when FXServer loads kora_sql, kora_sql keeps retrying
network connection failures and holds database exports until it is ready. A
server or resource restart is not required. Authentication, database-name, and
other non-network configuration errors still fail immediately.

## `Kora.sql.*` (modern)

Server-side only. Add to your resource:
```lua
shared_script '@kora_lib/init.lua'
server_scripts {
    '@kora_sql/init.lua', -- first server script; never shared or client
    -- ...
}
```

### Kora.sql.ready(timeoutMs?)
Yields until the pool is up. Returns `true`, or `false, errString` on timeout.

### Waiting limit (`Config.sql.awaitTimeout`)
The yielding calls below wait for the driver's answer. If the **calling
resource's** own `Config.sql.awaitTimeout` is a positive number of
milliseconds, a call that has no answer by then returns `nil, errString`
instead. Only the wait ends: the statement keeps running, so a write may still
commit, so **never retry a timed-out write blindly**. Unset (the default for
every consumer) means wait for the answer; reads are bounded by
`kora_sql_query_timeout` regardless. The limit never applies to
`awaitTables`/`ensureTable`/`ensureTables` (they have their own waits) nor to
`upsert`, `transaction`, `transactionChecked` and the checked-operation waits,
whose result must not be guessed while they may still commit.

### Kora.sql.query(sql, params) -> rows[] | nil, errString
Yields. Returns an array of row tables.
```lua
local rows = Kora.sql.query('SELECT * FROM players WHERE license = ?', { license })
```

### Kora.sql.single(sql, params) -> row | nil
First row only (or `nil`).

### Kora.sql.scalar(sql, params) -> value | nil
First column of the first row.

### Kora.sql.execute(sql, params) -> { affectedRows, insertId, changedRows }
For writes.

### Kora.sql.insert(sql, params) -> insertId
### Kora.sql.update(sql, params) -> affectedRows

### Kora.sql.batch(statements) -> results[]
`statements` = `{ {sql=, params=}, ... }`. One pinned connection, NO transaction.

### Kora.sql.transaction(statements) -> boolean, errString
Same, wrapped in BEGIN/COMMIT; rolls back on any error. Also accepts the oxmysql
"one query, many param sets" form: `Kora.sql.transaction(sql, { {p1}, {p2}, ... })`.

### Kora.sql.transactionChecked(statements, operation?) -> outcome, errString
Runs on one connection and checks each statement before COMMIT. A statement may
set `expectedRows` (write affected rows or SELECT row count) and `failureCode`.
A mismatch rolls back every statement. Success is `{success=true, results={...}}`;
confirmed rollback is `{success=false, code='conflict'|'duplicate'|'unavailable'|failureCode}`.
A lost COMMIT reply or failed rollback returns `code='indeterminate'`; reconcile
using a durable receipt rather than compensating or assuming failure. Requires
transactional tables. DDL and external side effects cannot be rolled back.

Optional `operation={key=..., fingerprint=..., citizenids={...}}` joins an existing
in-flight worker with identical terms. It is an in-memory restart bridge for a
consumer resource, not a durable idempotency store. The consumer must write its
unique operation receipt in the same transaction as its mutations.

### Kora.sql.awaitCheckedOperation(key, fingerprint?) -> state, errString
Joins an existing checked worker without submitting SQL. Returns `{active=false}`
when none exists, otherwise `{active=true, result=outcome}` after it settles.
Mismatched terms return an indeterminate result. After a consumer restart, wait
here before reading a pending receipt or releasing its persistent player fence.
`Kora.sql.awaitCheckedOperations(prefix)` waits for all currently active checked
workers matching a key prefix and returns `{settled=count}`. Use it once before
loading a restarted consumer's caches; it never executes replacement SQL.
The server export `hasActivePlayerOperation(citizenid)` is a synchronous lifecycle
guard; it reports active checked workers declaring that character ID.

### Kora.sql.enqueue(table, conflictKey, row, opts) — FIRE AND FORGET
Never yields. Hands one `{ pk, cols }` row to the coalescing queue.
```lua
Kora.sql.enqueue('players', 'citizenid', { pk = cid, cols = { money = json } })
```

### Kora.sql.enqueueMany(table, conflictKey, rows, opts) — FIRE AND FORGET
Never yields. `rows` = `{ {pk=, cols={}}, ... }`. **One boundary crossing for N
rows** — this is the hot save path.

`opts` = `{ mode = 'assign'|'accumulate', writeMode = 'upsert'|'update', priority = 'normal'|'immediate', allowedColumns = {...} }`.
- `assign` (default): `col = new value` (last write wins).
- `accumulate`: `col = col + value` (counters). Bucket padding is disabled here.
  Every value must be a finite number; a plain decimal string such as `'5'` is
  converted to a number. Anything else (`'5x'`, `''`, `nil`, booleans, tables)
  is refused, because `'5' + '3'` would otherwise concatenate to `'53'`.
- `writeMode = 'upsert'` (default): insert missing rows, then update a conflict.
- `writeMode = 'update'`: only update rows already known to exist. Use this for
  partial writes to a table with required columns that are not in `cols`; it
  avoids MariaDB validating those omitted columns as part of an INSERT.
- `priority = 'immediate'`: flush this table now rather than on the interval
  (one flush per call, however many rows `enqueueMany` carries).
- `allowedColumns = { 'settings', 'metadata' }`: refuse any column not listed.
  Use it when `cols` is built from data a client sent, so a client cannot add
  columns such as `money` to the write.

Validation happens when you call `enqueue`/`enqueueMany`/`upsert`.
`enqueue`/`enqueueMany` **never raise**: an invalid row is dropped and logged
once per (calling resource, reason), and every valid row in the same call is
still queued, before and after the driver is ready (so one player whose key is
not loaded yet cannot cost the whole batched save). `upsert` is awaited, so it
stays all-or-nothing and returns `nil, errString` for invalid input. The rules:
- the table, every conflict-key column and every `cols` key must be plain
  identifiers (`[A-Za-z0-9_]`, 1-64 characters), so `players.money` is refused;
- `cols` must not be empty and must not contain a conflict-key column;
- each primary-key value must be a string or finite number (one per conflict
  column for composite keys). `7` and `'7'` are the same row and merge.

Rows are written in primary-key order so concurrent flushes lock rows in the
same order. A write that fails with an error retrying cannot fix (unknown
column, value too long, NULL in a NOT NULL column, constraint violation) is not
retried. A row-level error (value too long, NULL, constraint) splits the batch
until only the offending rows remain, and those go to `kora_sql_deadletter`
while the rest are written. A statement-level error (unknown column or table,
parse error, missing privilege) fails every row alike, so the whole batch is
dead-lettered in one insert with one log line; a missing table is first
retried twice (about 3 s, for a concurrent `ensureTable`). Lock waits,
deadlocks and connection errors still retry with backoff. If the dead-letter
insert itself fails, the row stays pending for at most 3 attempts, then it is
logged in full (`cols_json=...`) and dropped. Dead-lettered composite keys are
stored as a JSON array of the key components as strings (scalar keys are stored
as-is); a key longer than the `pk` column's 191 characters keeps a prefix plus
`~sha:<40 hex>`. On first use of a table the conflict key is checked against
its PRIMARY/UNIQUE indexes, and a warning is logged if no unique index uses
only conflict-key columns: upserts would then insert duplicates instead of
updating. A failed check is retried (up to 3 times).

### Kora.sql.flush(table?) -> boolean, errString
Yields until the named table (or everything) has drained.

### Kora.sql.upsert(table, conflictKey, rows, opts) -> affectedRows
Immediate awaited batched upsert (enqueueMany + flush in one call).

### Kora.sql.ensureTable(spec) / Kora.sql.ensureTables(specs) -> report, errString
Declare a table in Lua instead of shipping a `.sql` file. If the table is
missing it is created (`CREATE TABLE IF NOT EXISTS`); if it exists, anything
missing is **added** (columns, primary key, indexes, foreign keys). Existing
columns are never dropped, and never altered except by a safe `modify` (below): otherwise a type, nullability or collation that
differs from the spec is returned in `report.warnings` and logged (one summary line per table). Safe to call
on every boot. `ensureTables` runs the list in order, so list foreign key
parents first, and stops at the first error.

```lua
Kora.sql.ensureTables({
    {
        name = 'my_orders',
        collate = 'utf8mb4_unicode_ci',            -- optional; engine/charset default to InnoDB/utf8mb4, a new table's collation to kora_sql_default_collate
        columns = {
            { name = 'id',        type = 'bigint', unsigned = true, auto_increment = true },
            { name = 'citizenid', type = 'varchar(50)', null = true, default = Kora.sql.NULL },
            { name = 'status',    type = 'enum', values = { 'open', 'done' }, default = 'open' },
            { name = 'created_at', type = 'timestamp', default = { raw = 'CURRENT_TIMESTAMP' } },
        },
        primary = { 'id' },
        indexes = { { name = 'idx_citizen', columns = { 'citizenid', 'created_at' }, unique = false } },
        foreign = { { name = 'fk_orders_player', columns = { 'citizenid' }, ref_table = 'players',
                      ref_columns = { 'citizenid' }, on_delete = 'SET NULL' } },
        seed = { rows = { { id = 1, status = 'open' } } },   -- INSERT IGNORE; seed.update = true to upsert
    },
})
```

Columns are `NOT NULL` unless `null = true`. `default` takes a value,
`Kora.sql.NULL`, or `{ raw = 'CURRENT_TIMESTAMP' }` (also `NOW()`); `on_update =
'CURRENT_TIMESTAMP'` is supported. Enum/set types take a `values` list. All
names and types are validated against a whitelist before any SQL is built, and
seed values are bound parameters. Returns `{ table, created, added_columns,
added_indexes, added_fks, seeded, warnings }` (a list of these for `ensureTables`).
Optional spec features:
- `extend = true` — the table belongs to someone else (e.g. `players`): only the listed columns, indexes, foreign keys and checks are added, the table is never created, and a missing table is an error. No `primary` or `seed`.
- `columns[].generated = { expr = "...", stored = false }` — generated column (`STORED` unless `stored = false`). No default/auto_increment, nullability is implied.
- `checks = { { name = 'chk_x', expr = '`amount` > 0' } }` — CHECK constraints.
- `columns[].after = 'other'` positions a newly added column; `columns[].comment`, spec `comment`.
- `columns[].modify = true` — opt in to `MODIFY COLUMN` when the existing type or nullability differs (e.g. widening an enum). Without it a difference is only a warning. A modify is applied only when all of these hold; otherwise it is reported in `report.warnings` **and logged at warn, naming the resource**:
  - it cannot lose data. Accepted transitions: a longer `varchar`/`char`, `char` to `varchar`; `char`/`varchar` to `text`/`mediumtext`/`longtext` (to `tinytext` only when 4×length ≤ 255); `binary`/`varbinary` to a blob; a larger integer of the same signedness; an unsigned integer to a strictly larger signed one (`int unsigned` to `bigint`); an integer to a `decimal` with enough integer digits (tinyint 3, smallint 5, mediumint 8, int 10, bigint 20); a wider `decimal` (no fewer integer or fractional digits); a larger text/blob type; more fractional-second digits; `float` to `double`; an enum/set that keeps every existing value; `NOT NULL` to `NULL`; and `NULL` to `NOT NULL` once the column holds no NULLs (checked first). Narrowing, signed to unsigned and enum value removal are never applied;
  - if the table has a recorded owner, the calling resource is that owner. kora_sql records (and logs at warn) the creator of every table it creates in `kora_sql_schema_owners`. A table with **no** recorded owner (it existed before ownership tracking) keeps the earlier behaviour: any resource's safe modify applies, with a warn line, and the modify does not claim the table. To give a pre-existing table an owner, insert a row into `kora_sql_schema_owners`;
  - the spec is not `extend` (an extend table belongs to someone else);
  - `kora_sql_schema_allow_modify` is not `false`.
- `seed.once = true` — only seed when this call created the table (first install). Without it the seed runs `INSERT IGNORE` every boot, which re-adds rows an admin deleted.
- Unique constraints are indexes with `unique = true`.
Expressions (`generated.expr`, `checks[].expr`) are developer-written SQL; `;` and comments are rejected.

The report also carries `modified_columns` and `added_checks`.

There is no migration runner: the handler only creates missing tables and adds missing columns, indexes, foreign keys and checks. Anything that must convert, backfill or drop existing data has to be done by hand.

### Kora.sql.awaitTables(names, timeoutMs?) -> true, errString
Yields until every named table exists. Use it before the first query against a table another resource creates (for example `players`, `player_vehicles`), because on a blank database those tables appear a few seconds after start. Default timeout 60 s.

### Callback variants
`Kora.sql.queryAsync(sql, params, cb)` and friends — `cb(result, errString)`, no
coroutine required. `ensureTableAsync(spec, cb)` and `ensureTablesAsync(specs, cb)` too.

## oxmysql compat

The current oxmysql surface is available unmodified through the
`exports.oxmysql` identity (no placeholder needed for exports): `query`, deprecated `execute`/`fetch`, `single`, `scalar`,
`insert`, `update`, `prepare`, `transaction`, `rawExecute`, `store`, `isReady`,
`awaitConnection`, and experimental `startTransaction`. Every `_async` promise
export and every `*Sync` alias is registered too. Callback-as-second-argument,
`@name`/`:name` binds, all supported transaction query shapes, rollback-to-
`false`, and `oxmysql:transaction-error` are preserved. `execute`/`fetch` keep
oxmysql's query-result semantics; `rawExecute` returns raw rows/result headers
without mysql2 field metadata, and the oxmysql `store` export returns its SQL
text unchanged exactly like upstream. Slow queries are attributed to the
original calling resource, not to kora_sql.

## mysql-async compat

kora_sql does not `provide 'mysql-async'`. For `dependency 'mysql-async'` or
`@mysql-async/lib/MySQL.lua` includes, use the `mysql-async` placeholder from KoraFiveM/compat
(`resources/[compat]/mysql-async`) and `ensure` it after kora_sql (never alongside
the real mysql-async). `exports['mysql-async']:mysql_fetch_all / mysql_fetch_scalar /
mysql_execute / mysql_insert / mysql_transaction / mysql_store / is_ready` are served by kora_sql
without the stub.

`shared_script '@oxmysql/lib/MySQL.lua'` works unchanged through kora_sql's
provided identity; `@kora_sql/lib/MySQL.lua` is the direct equivalent. Both install
the full current `MySQL` global: callable top-level methods with
`.await`, lazy `MySQL.Async.*`/`MySQL.Sync.*` aliases, stored-query handles,
`MySQL.ready`/`.ready.await`, and `MySQL.startTransaction`.

## oxmysql typeCast (`kora_sql_ox_typecast`)

The oxmysql compatibility path (`exports.oxmysql:*`, `*_async`, and the `MySQL`
global from the oxmysql/mysql-async/kora_sql `lib/MySQL.lua` includes) applies a port of
oxmysql's `typeCast` by default: `TINYINT(1)`/`BIT(1)` → boolean, `DATETIME`/`TIMESTAMP`/`DATE`
→ ms since epoch, binary `BLOB` → byte array, `JSON` → string. Prepared statements convert
only dates and JSON (as upstream). `set kora_sql_ox_typecast false` disables it; the native
`Kora.sql.*` / `exports.kora_sql:*` API is never converted.

## Console commands (`command.kora_sql` ace, or the server console)
- `/kora_sql ping` — SELECT VERSION() + round-trip time.
- `/kora_sql stats` — query aggregates + queue coalescing counters.
- `/kora_sql slow [n]` — the n slowest queries, with the resource that issued each.
- `/kora_sql queue` — pending queue depth / retries / dead-letters.
- `/kora_sql flush` — force-drain the write queue.
- `/kora_sql bench [n]` — A/B: n individual writes vs one `enqueueMany` + flush,
  printing wall-clock, round trips, and boundary crossings for each.

## Behaviour notes & caveats
- **Multi-statement queries are refused** by default (one statement per call).
  Set `kora_sql_allow_multiple_statements true` to allow them and accept the
  SQL-injection amplification risk.
- **Protocol choice.** A call with bind values is prepared (binary protocol,
  cached per connection). A call with **no** bind values (typically SQL with
  values concatenated in) is sent as plain text: one round trip, nothing
  cached. Transactions, `transactionChecked`, `startTransaction` and `batch`
  follow the same rule, with the same automatic fallback for statements MySQL
  cannot prepare, except that a transaction/`batch`/`startTransaction`
  statement with an **array or table bind** (`WHERE id IN (?)` with
  `{ {1,2,3} }`) always uses the text protocol, where the array expands to
  `1,2,3` as it always did (the binary protocol would send `'[1,2,3]'` and
  silently match nothing). On the text protocol an object bind value is never
  expanded: `UPDATE t SET ? WHERE ...` with a table does **not** become
  `col = value` assignments (it did inside transactions before; it never worked
  for ordinary queries); it is sent as its JSON text, which suits a JSON column.
  Write the columns out explicitly.
- **Caller identity.** Slow-query attribution and the housing guard below use
  the real calling resource (`GetInvokingResource()`). A resource name passed
  as the trailing argument is honoured only when kora_sql's own compat shims
  forward it.
- **`/kora_sql stats` fingerprints** replace string and number literals with `?`,
  so concatenated SQL is grouped by shape. At most
  `kora_sql_stats_max_fingerprints` shapes are kept; older ones are counted
  under `<other>`.
- **`store()` handles do not survive a restart** (in-memory only).
- **DECIMAL/BIGINT**: returned as numbers (`decimalNumbers`, `supportBigNumbers`),
  matching oxmysql — not strings. A pre-existing DECIMAL column on a migrated
  server is worth checking.
- **Durability**: the coalescing queue flushes on an interval and on resource
  stop. A hard crash can lose up to one flush interval of writes. Clean paths
  (resource stop, explicit flush) always drain first.

### Native police trash cleanup

With `kora_inventory` running, the pinned `qb-policejob` statement
`DELETE FROM inventories WHERE identifier = 'policetrash'` delegates to the
provider's locked stash deletion, including its cache and pending writes. The
exact single-statement form also accepts positional `?` and named `@name` /
`:name` binds, optional identifier backticks and a trailing semicolon. Other
statements pass through unchanged; this is not a general legacy table mapping.
Ad-hoc query/update/execute/prepare/rawExecute calls preserve their normal
result shapes and report provider errors. Transaction/batch SQL is unchanged.
Without the native provider running, the original SQL executes normally.
The provider bounds pre-write readiness/lock waits; submitted durable deletion
waits for its actual result instead of reporting a timeout before a late commit.
A provider shutdown rejects pending callers.

### Native housing read projection

When kora_housing is running, reviewed ad-hoc SELECTs against houselocations and
player_houses route to its current native state. The original kora_housing caller
(verified with `GetInvokingResource()`, not a name another resource can pass)
bypasses the bridge only for its own source import. Other unsupported ad-hoc
reads/writes fail explicitly instead of using stale archive tables. Any ad-hoc
statement that names either table outside string literals and comments counts,
including `INSERT`/`REPLACE` without `INTO`, `TRUNCATE` without `TABLE` and
comma joins; a column or alias with one of those names is refused too. Standalone
stock housing is unchanged when the native provider has never been selected.
Transaction/batch SQL is not rewritten. See kora_housing/.workspace/docs/LEGACY_SQL.md for the
exact read forms, physical mapping limits, and original-caller restriction.
