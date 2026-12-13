local scriptDir = debug.getinfo(1, 'S').source:match('@?(.*/)') or './'
local testDir = scriptDir .. '../'
local repoRoot = testDir .. '../../'
package.path = testDir .. '?.lua;' .. package.path

local harness = require('harness')
local net = require('mocks').install()

Kora = {
    util = {
        fnv1a = function(value) return 'sum:' .. value end,
    },
    logging = net.logging,
}

dofile(repoRoot .. 'init.lua')

harness.test('checked transaction and recovery wrappers preserve operation context', function()
    Kora.sql.transactionChecked({ { query = 'UPDATE receipt', expectedRows = 1 } }, { key = 'claim', fingerprint = 'terms', citizenids = { 'CID' } })
    local call = net.lastCall('transactionChecked')
    harness.assertEqual(call.args[1][1].expectedRows, 1)
    harness.assertEqual(call.args[2].fingerprint, 'terms')
    Kora.sql.awaitCheckedOperation('claim', 'terms')
    call = net.lastCall('awaitCheckedOperation')
    harness.assertEqual(call.args[1], 'claim')
    harness.assertEqual(call.args[2], 'terms')
    Kora.sql.awaitCheckedOperations('kora_housing:')
    call = net.lastCall('awaitCheckedOperations')
    harness.assertEqual(call.args[1], 'kora_housing:')
end)

harness.test('ensureTable and ensureTables pass the spec and calling resource to the driver', function()
    local spec = { name = 'demo_t', columns = { { name = 'id', type = 'int' } } }
    local result, err = Kora.sql.ensureTable(spec)
    harness.assertTrue(result ~= nil, tostring(err))
    local call = net.lastCall('ensureTable')
    harness.assertEqual(call.args[1], spec)
    harness.assertEqual(call.args[2], 'consumer-under-test')

    Kora.sql.ensureTables({ spec })
    call = net.lastCall('ensureTables')
    harness.assertEqual(call.args[1][1], spec)
    harness.assertEqual(call.args[2], 'consumer-under-test')

    local got
    Kora.sql.ensureTableAsync(spec, function(report) got = report end)
    harness.assertTrue(got ~= nil)
    call = net.lastCall('ensureTable')
    harness.assertEqual(call.args[3], 'consumer-under-test')
end)

harness.test('awaitTables passes names, timeout and calling resource to the driver', function()
    local ok, err = Kora.sql.awaitTables({ 'players' }, 1500)
    harness.assertTrue(ok ~= nil, tostring(err))
    local call = net.lastCall('awaitTables')
    harness.assertEqual(call.args[1][1], 'players')
    harness.assertEqual(call.args[2], 1500)
    harness.assertEqual(call.args[3], 'consumer-under-test')
    Kora.sql.awaitTables({ 'players' })
    harness.assertEqual(net.lastCall('awaitTables').args[2], 60000)
end)

harness.test('a stopped driver returns nil, err (and not ready) instead of raising', function()
    local real = getmetatable(exports.kora_sql)
    setmetatable(exports.kora_sql, { __index = function(_, name)
        return function() error('No such export ' .. name .. ' in resource kora_sql') end
    end })
    local ok, raised = pcall(function()
        local rows, err = Kora.sql.query('SELECT 1')
        harness.assertEqual(rows, nil)
        harness.assertTrue(tostring(err):find('No such export', 1, true) ~= nil, tostring(err))
        local ready, readyErr = Kora.sql.ready(100)
        harness.assertFalse(ready)
        harness.assertTrue(readyErr ~= nil)
        local flushed, flushErr = Kora.sql.flush('players')
        harness.assertFalse(flushed)
        harness.assertTrue(flushErr ~= nil)
        local got, gotErr = 'unset', nil
        Kora.sql.queryAsync('SELECT 1', {}, function(r, e) got, gotErr = r, e end)
        harness.assertEqual(got, nil)
        harness.assertTrue(gotErr ~= nil, 'async callback answered with the error')
    end)
    setmetatable(exports.kora_sql, real)
    if not ok then error(raised, 0) end
end)

harness.test('a failing fire-and-forget enqueue is logged as a warning with the error in fields', function()
    local real = getmetatable(exports.kora_sql)
    setmetatable(exports.kora_sql, { __index = function() return function() error('boom enqueue') end end })
    local ok, raised = pcall(Kora.sql.enqueue, 'players', 'id', { id = 1 })
    setmetatable(exports.kora_sql, real)
    harness.assertTrue(ok, tostring(raised))
    local call = net.findLog('warn', 'queue.fire_and_forget_failed')
    harness.assertTrue(call ~= nil, 'logged warn queue.fire_and_forget_failed')
    harness.assertEqual(call.fields.call, 'enqueue')
    harness.assertTrue(tostring(call.fields.error):find('boom enqueue', 1, true) ~= nil, 'error carried in fields')
end)

harness.test('data wrappers pass the calling resource after params, even when params is nil', function()
    for _, name in ipairs({ 'query', 'single', 'scalar', 'execute', 'insert', 'update' }) do
        local res = Kora.sql[name]('SELECT 1', nil)
        harness.assertEqual(res.ok, true)
        local call = net.lastCallExact(name)
        harness.assertEqual(call.args.n, 4)
        harness.assertEqual(call.args[1], 'SELECT 1')
        harness.assertEqual(call.args[2], nil)
        harness.assertEqual(call.args[3], 'consumer-under-test')
        harness.assertEqual(type(call.args[4]), 'function')
    end
    Kora.sql.query('SELECT ?', { 1 })
    local call = net.lastCallExact('query')
    harness.assertEqual(call.args[2][1], 1)
    harness.assertEqual(call.args[3], 'consumer-under-test')
end)

harness.test('batch and transaction put the resource in the resource slot', function()
    Kora.sql.batch({ { query = 'UPDATE a' } })
    local call = net.lastCallExact('batch')
    harness.assertEqual(call.args.n, 4)
    harness.assertEqual(call.args[2], nil)
    harness.assertEqual(call.args[3], 'consumer-under-test')
    Kora.sql.transaction({ 'UPDATE a' })
    call = net.lastCallExact('transaction')
    harness.assertEqual(call.args[2], nil)
    harness.assertEqual(call.args[3], 'consumer-under-test')
end)

harness.report('init')
