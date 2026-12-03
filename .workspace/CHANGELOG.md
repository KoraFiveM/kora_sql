# Changelog

All notable changes to this project are documented in this file. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project uses [Semantic Versioning](https://semver.org/).

## [Unreleased]

### Changed
- `provide 'oxmysql'` and `provide 'mysql-async'`. FXServer resolves `dependency` lines and `@name/file` includes through `provide`, so `@oxmysql/lib/MySQL.lua` and `@mysql-async/lib/MySQL.lua` load kora_sql's `lib/MySQL.lua` without kora_lib's manifest patcher, which is removed (with its `grants.cfg`). The names now report kora_sql's state and version; kora_lib's hosted `lib.checkDependency('oxmysql', ...)` still passes while kora_sql is started.
- The `oxmysql` and `mysql-async` placeholder resources (`resources/[compat]/oxmysql`, `resources/[compat]/mysql-async`) are retired. kora_lib's boot patcher now rewrites `dependency 'oxmysql'`/`'mysql-async'` to `kora_sql` and `@oxmysql/lib/MySQL.lua`/`@mysql-async/lib/MySQL.lua` to `@kora_sql/lib/MySQL.lua`, and its hosted `lib.checkDependency` treats `oxmysql` as kora_sql. Docs updated; kora_sql's own exports and manifest are unchanged.

## [1.0.0]

First stable release as part of the Kora 1.0 suite.
