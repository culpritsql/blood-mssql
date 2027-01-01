import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { EventEmitter } from 'node:events';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { Connection } from 'tedious';
import { readMetadata } from 'tedious/lib/metadata-parser.js';
import { readValue } from 'tedious/lib/value-parser.js';
import { cpuNanoseconds, run, settings } from './runner.js';
import { workload } from './rows.js';

const env = {
  BLOOD_TEST_PORT: '55999',
  BLOOD_TEST_PASSWORD: 'dummy-credential',
  BLOOD_TEST_PACKET_SIZE: '8000',
  BLOOD_TEST_ROOT: fileURLToPath(new URL('./package.json', import.meta.url)),
  BLOOD_TEST_ROW_CASE: 'Numeric',
  BLOOD_TEST_ROW_SQL: 'data',
  BLOOD_TEST_ROW_PROBE: 'probe'
};

test('connection options enforce a single local strict connection and bounded packet', () => {
  for (const packet of ['512', '8000', '16383']) {
    const { config } = settings({ ...env, BLOOD_TEST_PACKET_SIZE: packet });
    const connection = new Connection(config);
    try {
      const { server, options } = connection.config;
      assert.equal(server, '127.0.0.1');
      assert.equal(options.serverName, 'localhost');
      assert.equal(options.encrypt, 'strict');
      assert.equal(options.trustServerCertificate, false);
      assert.ok(options.cryptoCredentialsDetails.ca.length > 0);
      assert.equal(options.packetSize, Number(packet));
      assert.equal(options.maxRetriesOnTransientErrors, 0);
      assert.equal(options.connectTimeout, 10000);
      assert.equal(options.requestTimeout, 120000);
      assert.equal(options.rowCollectionOnDone, false);
      assert.equal(options.rowCollectionOnRequestCompletion, false);
    } finally {
      connection.close();
    }
  }
  for (const packet of ['511', '16384', '8000x', undefined])
    assert.throws(() => settings({ ...env, BLOOD_TEST_PACKET_SIZE: packet }));
  assert.throws(() => settings({ ...env, NODE_TLS_REJECT_UNAUTHORIZED: '0' }));
});

test('native vector negotiation is enabled only for the float32 workload', () => {
  for (const name of ['Numeric', 'Unicode', 'Nullable', 'MixedText', 'MixedRow', 'Vector']) {
    const { config } = settings({ ...env, BLOOD_TEST_ROW_CASE: name });
    const connection = new Connection(config);
    try {
      assert.equal(connection.config.options.vectorTypeSupport, name === 'Vector' ? 'v1' : 'off');
    } finally {
      connection.close();
    }
  }
});

const options = { tdsVersion: '7_4' };
function metadata(type, colName) {
  const descriptor = Buffer.from('000000000000' + type, 'hex');
  return { ...readMetadata(descriptor, 0, options).value, colName };
}
const int = metadata('38', 'n');
const intN = metadata('2604', 'n');
const big = metadata('7f', 'v');
const bigN = metadata('2608', 'v');
const text = metadata('e7401f0904d00034', 'v');
const text256 = metadata('e700020904d00034', 'v');

test('pinned driver decodes fixed, nullable and Unicode fixtures with exact types', () => {
  for (const [field, type, raw, expected] of [
    [int, 'Int', '01000000', 1],
    [intN, 'IntN', '0400000080', -2147483648],
    [big, 'BigInt', '0000000001000000', '4294967296'],
    [bigN, 'IntN', '080000000001000000', '4294967296'],
    [text, 'NVarChar', '0400bb037a00', 'λz'],
    [text256, 'NVarChar', '0000', ''],
    [text256, 'NVarChar', '0600410000004200', 'A\0B'],
    [bigN, 'IntN', '00', null]
  ]) {
    const bytes = Buffer.from(raw, 'hex');
    const decoded = readValue(bytes, 0, field, options);
    assert.equal(field.type.name, type);
    assert.equal(decoded.value, expected);
    assert.equal(decoded.offset, bytes.length);
  }
  assert.equal(intN.dataLength, 4);
  assert.equal(bigN.dataLength, 8);
});

const expectedText = 'λz'.repeat(128);
const mixed = [
  'North '.repeat(24), '', 'caf\u00e9', 'A\u0000B', '東京港'.repeat(24),
  'orbit \u{1f30d}/'.repeat(16), 'é|ß'.repeat(24), 'q'.repeat(255)
];
const cases = {
  Numeric: { type: big, count: 65_536, digest: 93_829_287_247_872, value: n => String(n * n) },
  Nullable: { type: bigN, count: 65_536, digest: 75_063_000_308_122, value: n => n % 5 ? String(n * n) : null },
  Unicode: { type: text, count: 8192, digest: 36_704_256, value: () => expectedText },
  MixedText: { type: text256, count: 8192, digest: 34_524_160, value: n => mixed[n % 8] }
};

function sendRows(request, name, variable = false) {
  const { count, type, value } = cases[name];
  request.emit('columnMetadata', [variable ? intN : int, variable && type === big ? bigN : type]);
  for (let n = 1; n <= count; n++)
    request.emit('row', [{ value: n }, { value: value(n) }]);
  request.emit('done', count, false);
}

class Session extends EventEmitter {
  calls = [];
  closed = 0;
  connected = 0;
  stages = [];
  facts = [13, -2147483648, 8000, 1];

  connect(callback) {
    this.connected++;
    callback();
  }

  execSqlBatch(request) {
    this.calls.push(request.sqlTextOrProcedure);
    if (request.sqlTextOrProcedure === 'probe') {
      request.emit('columnMetadata', [int, intN, int, intN]);
      request.emit('row', this.facts.map(value => ({ value })));
      request.emit('done', undefined, false);
      request.callback();
    } else {
      this.send(request);
    }
  }

  close() {
    this.closed++;
    queueMicrotask(() => this.emit('end'));
  }

  run(name = 'Numeric') {
    return run(this, settings({ ...env, BLOOD_TEST_ROW_CASE: name }), stage => this.stages.push(stage));
  }
}

for (const [name, expected] of Object.entries(cases)) {
  test(name + ' checks every field, three warmups, 25 retained timings and two probes', async () => {
    const session = new Session();
    session.send = request => {
      sendRows(request, name, session.calls.length % 2 === 0);
      queueMicrotask(() => request.callback());
    };
    const report = await session.run(name);
    assert.equal(session.connected, 1);
    assert.equal(session.closed, 1);
    assert.deepEqual(session.calls, ['probe', ...Array(28).fill('data'), 'probe']);
    assert.deepEqual(Object.keys(report), ['session', 'protocol', 'packet', 'cpu_ns', 'samples']);
    assert.equal(report.session, 13);
    assert.equal(report.protocol, -2147483648);
    assert.equal(report.packet, 8000);
    assert.ok(Number.isSafeInteger(report.cpu_ns) && report.cpu_ns > 0);
    assert.equal(report.samples.length, 25);
    for (const sample of report.samples) {
      assert.deepEqual(Object.keys(sample), ['duration_ns', 'rows', 'digest']);
      assert.ok(Number.isSafeInteger(sample.duration_ns) && sample.duration_ns > 0);
      assert.equal(sample.rows, expected.count);
      assert.equal(sample.digest, expected.digest);
    }
  });
}

test('absence, embedded zeroes, combining marks and trailing blanks are exact', () => {
  for (const [name, n, value] of [
    ['Nullable', 1, null], ['Nullable', 5, '0'], ['Nullable', 10, '100'],
    ['MixedText', 1, null], ['MixedText', 3, 'AB'], ['MixedText', 6, 'é|ß'.repeat(24)],
    ['MixedText', 8, mixed[0].trimEnd()], ['MixedText', 8, mixed[0].slice(0, -1) + 'x']
  ]) {
    const check = workload(name)();
    assert.equal(check.row([{ value: n }, { value }], n), false);
    assert.equal(check.result, 0);
  }
});

test('mislabelled, mistyped, null and noncanonical fields fail', () => {
  const numeric = workload('Numeric')();
  for (const fields of [[int, intN], [bigN, big], [int, text], [int, big, text],
                        [{ ...int, colName: 'N' }, big]]) assert.equal(numeric.columns(fields), false);
  for (const [n, v] of [[1, null], [2, '4'], [1, '01'], [1, 1], [null, '1']])
    assert.equal(numeric.row([{ value: n }, { value: v }], 1), false);
  const unicode = workload('Unicode')();
  assert.equal(unicode.row([{ value: 1 }, { value: expectedText.slice(0, -1) + 'Z' }], 1), false);
});

for (const [label, change] of [
  ['extra result', request => request.emit('columnMetadata', [int, text])],
  ['trailing row', request => request.emit('row', [{ value: 8193 }, { value: expectedText }])],
  ['error event', request => request.emit('error', new Error('test'))],
  ['late SQL error', request => request.callback(new Error('test'))],
  ['server message', (_, session) => session.emit('errorMessage', {})],
  ['connection failure', (_, session) => session.emit('error', new Error('test'))],
  ['premature end', (_, session) => session.emit('end')]
]) {
  test(label + ' rejects complete-looking data and releases the connection', async () => {
    const session = new Session();
    session.send = request => {
      sendRows(request, 'Unicode');
      change(request, session);
      if (label !== 'late SQL error') request.callback();
    };
    await assert.rejects(session.run('Unicode'));
    assert.equal(session.closed, 1);
    assert.deepEqual(session.calls, ['probe', 'data']);
  });
}

test('a server error waits for the terminal callback before closing', async () => {
  const session = new Session();
  let callbackBeforeClose = false;
  session.send = request => {
    sendRows(request, 'Unicode');
    session.emit('errorMessage', {});
    setImmediate(() => {
      callbackBeforeClose = session.closed === 0;
      request.callback(new Error('late'));
    });
  };
  await assert.rejects(session.run('Unicode'));
  assert.equal(callbackBeforeClose, true);
  assert.equal(session.closed, 1);
});

test('changed session after measurements and failed login both release the connection', async () => {
  const reconnected = new Session();
  reconnected.send = request => {
    sendRows(request, 'Unicode');
    reconnected.facts[0] = 14;
    request.callback();
  };
  await assert.rejects(reconnected.run('Unicode'));
  assert.equal(reconnected.closed, 1);
  assert.equal(reconnected.stages.at(-1), 'final probe');

  const refused = new Session();
  refused.connect = callback => callback(new Error('test'));
  await assert.rejects(refused.run());
  assert.equal(refused.closed, 1);
  assert.equal(refused.calls.length, 0);
});

test('invalid configuration reports a fixed stage without driver or server data', () => {
  const app = fileURLToPath(new URL('./row-node.js', import.meta.url));
  const result = spawnSync(process.execPath, [app], {
    env: { ...env, BLOOD_TEST_PORT: '0' }, encoding: 'utf8'
  });
  assert.equal(result.status, 1);
  assert.equal(result.stdout, '');
  assert.equal(result.stderr, 'configuration\n');
});

test('CPU accounting brackets only successful timed batches and converts microseconds', async t => {
  const session = new Session();
  session.send = request => {
    sendRows(request, 'Unicode');
    request.callback();
  };
  const boundaries = [];
  const start = { user: 10, system: 30 };
  t.mock.method(process, 'cpuUsage', before => {
    boundaries.push(session.calls.length);
    if (before === undefined) return start;
    assert.equal(before, start);
    return { user: 25, system: 4 };
  });
  const result = await session.run('Unicode');
  assert.deepEqual(boundaries, [4, 29]);
  assert.equal(result.cpu_ns, 29_000);
  for (const [user, system] of [[0, 0], [-1, 5], [2, -1], [1e15, 0]])
    assert.throws(() => cpuNanoseconds({ user, system }));
});

test('a late failure on sample 25 discards every prior observation', async () => {
  const session = new Session();
  session.send = request => {
    sendRows(request, 'Unicode');
    request.callback(session.calls.length === 29 ? new Error('test') : undefined);
  };
  await assert.rejects(session.run('Unicode'));
  assert.equal(session.calls.length, 29);
  assert.equal(session.closed, 1);
  assert.equal(session.stages.at(-1), 'measurement');
});
