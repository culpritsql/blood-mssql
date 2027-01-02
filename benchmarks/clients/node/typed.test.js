import assert from 'node:assert/strict';
import { test } from 'node:test';
import { readMetadata } from 'tedious/lib/metadata-parser.js';
import { readValue } from 'tedious/lib/value-parser.js';
import { workload } from './rows.js';

// Exercise the pinned driver's real public value representations. Only
// these fixture tests call the parser directly.
const options = { tdsVersion: '7_4', useUTC: true };
const western = '0904d00034';
const packet = 'f020000962006c006f006f0064005f006c006100620003640062006f00' +
  '0b5000610063006b0065007400420079007400650073000000';

function metadata(info, userType = 0, colName = 'v', flags = 0) {
  const descriptor = Buffer.from('000000000000' + info, 'hex');
  descriptor.writeUInt32LE(userType);
  descriptor.writeUInt16LE(flags, 4);
  const { offset, value } = readMetadata(descriptor, 0, options);
  assert.equal(offset, descriptor.length);
  return { ...value, colName };
}

function decode(column, hex) {
  const bytes = Buffer.from(hex, 'hex');
  const result = readValue(bytes, 0, column, options);
  assert.equal(result.offset, bytes.length);
  return result.value;
}

function wire(info, odd, even, userType) {
  const column = metadata(info, userType);
  return { column, odd: decode(column, odd), even: decode(column, even) };
}

function binary(info, odd, even) {
  return {
    column: metadata(info),
    odd: Buffer.from('007f80ff'.repeat(odd), 'hex'),
    even: Buffer.from('ff807f00'.repeat(even), 'hex')
  };
}

const integer = metadata('38', 0, 'n');
const shapes = {
  Bit: wire('32', '01', '00'),
  TinyInt: wire('30', '07', 'fb'),
  SmallInt: wire('34', 'c7cf', 'a05b'),
  Int: wire('38', 'eb32a4f8', 'd2029649'),
  BigInt: wire('7f', '35fb048ee0feffff', 'c0da778b27040000'),
  Real: wire('3b', '0040f6c2', '0040e443'),
  Float: wire('3e', '000000a087d632c1', '000000400c242e41'),
  Decimal: wire('6a091204', '0900faca5b0700000000', '0901b25cde3a00000000'),
  SmallMoney: wire('7a', '6e36edff', 'aefd3c03'),
  Money: wire('3c', 'fdffffff26ee2320', '02000000420fb04c'),
  Date: wire('28', '0342240b', '03b2470b'),
  Time: wire('2907', '0550ca27ab08', '0530951f26b3'),
  DateTime2: wire('2a07', '0850ca27ab0842240b', '0830951f26b3b2470b'),
  SmallDateTime: wire('3a', 'e78e3e00', '57b20205'),
  DateTime: wire('3d', 'e78e0000080b1100', '57b2000024386001'),
  Guid: wire('2410', '1033221100554477668899aabbccddeeff', '1098badcfe547610320123456789abcdef'),
  Char: wire('af2000' + western, '2000' + '41e980f1'.repeat(8), '2000' + '42c5a3f8'.repeat(8)),
  NChar: wire('ef4000' + western, '4000' + 'bb03ea963cd83fdf'.repeat(8), '4000' + 'b203346c3dd8b2de'.repeat(8)),
  RowVersion: wire('ad0800', '08000102030405060708', '0800fffefdfcfbfaf9f8', 80),
  Binary: binary('ad2000', 8, 8),
  VarBinary: binary('a50001', 32, 48),
  VarChar: { column: metadata('a70001' + western), odd: 'café £'.repeat(16), even: 'naïve €'.repeat(24) },
  Utf8: { column: metadata('a700020904d02400'), odd: 'café λ'.repeat(16), even: '東京🌍'.repeat(24) },
  Variant: wire('62491f0000', '060000003800eb32a4f8', '060000003800d2029649'),
  Udt: binary(packet, 8, 8),
  Vector: wire('f5180000', '1800a9010400000000000000803f000000c00000604000000000',
    '1800a901040000000000000000be000000410000004000008840', 255),
  LegacyText: { column: metadata('23ffffff7f' + western), count: 1024,
    odd: 'café £'.repeat(32), even: 'naïve €'.repeat(48) },
  NText: { column: metadata('63feffff7f' + western), count: 1024,
    odd: 'λz'.repeat(96), even: '東京🌍'.repeat(64) },
  Image: { ...binary('22ffffff7f', 64, 128), count: 1024 },
  Xml: { column: metadata('f100'), count: 1024, odd: '<r id="1">café</r>', even: '<r id="2">東京</r>' },
  BinaryMax: { ...binary('a5ffff', 2500, 3500), count: 256 },
  UnicodeMax: { column: metadata('e7ffff' + western), count: 256,
    odd: 'λz'.repeat(2500), even: '東京🌍'.repeat(1750) }
};

shapes.BinaryPlp = shapes.BinaryMax;
shapes.UnicodePlp = shapes.UnicodeMax;

for (const [base, info, a, b] of [
  ['Bit', '6801', '0101', '0100'],
  ['TinyInt', '2601', '0107', '01fb'],
  ['SmallInt', '2602', '02c7cf', '02a05b'],
  ['Int', '2604', '04eb32a4f8', '04d2029649'],
  ['BigInt', '2608', '0835fb048ee0feffff', '08c0da778b27040000'],
  ['Real', '6d04', '040040f6c2', '040040e443'],
  ['Float', '6d08', '08000000a087d632c1', '08000000400c242e41'],
  ['SmallMoney', '6e04', '046e36edff', '04aefd3c03'],
  ['Money', '6e08', '08fdffffff26ee2320', '0802000000420fb04c'],
  ['SmallDateTime', '6f04', '04e78e3e00', '0457b20205'],
  ['DateTime', '6f08', '08e78e0000080b1100', '0857b2000024386001']
]) {
  test('Nullable' + base + ' checks zero-length NULL and both scalar payloads', () => {
    const column = metadata(info, 0, 'v', 1);
    const check = workload('Nullable' + base)();
    assert.equal(check.count, 16_384);
    assert.ok(check.columns([integer, column]));
    assert.equal(check.columns([integer, { ...column, flags: 0 }]), false);
    assert.equal(check.columns([integer, { ...column, dataLength: column.dataLength + 1 }]), false);
    const odd = decode(column, a);
    const even = decode(column, b);
    const empty = decode(column, '00');
    assert.equal(empty, null);
    for (const [i, value] of [odd, empty, odd, even].entries()) {
      const first = { value: i + 1 };
      const before = check.result;
      assert.equal(check.row([first, { value: value === null ? even : null }], i + 1), false);
      assert.equal(check.result, before);
      assert.ok(check.row([first, { value }], i + 1));
    }
    assert.equal(check.result, 16);
  });
}

function observe(name, columns, odd, even, count = 16_384) {
  const check = workload(name)();
  assert.equal(check.count, count);
  assert.ok(check.columns([integer, ...columns]));
  assert.equal(check.columns([{ ...integer, colName: 'N' }, ...columns]), false);
  assert.equal(check.columns([metadata('2604', 0, 'n'), ...columns]), false);
  assert.equal(check.columns([integer, ...columns, integer]), false);
  for (const [i, field] of columns.entries()) {
    const type = field.type === integer.type ? shapes.Real.column.type : integer.type;
    for (const edit of [{ colName: '_' }, { type }, { flags: 1 }]) {
      assert.equal(check.columns([integer, ...columns.with(i, { ...field, ...edit })]), false);
    }
    const wrong = even.with(i, odd[i]);
    assert.equal(check.row([{ value: count }, ...wrong.map(value => ({ value }))], count), false);
    assert.equal(check.row([{ value: 1 }, ...odd.with(i, null).map(value => ({ value }))], 1), false);
  }
  assert.equal(check.result, 0);
  const first = { value: 0 };
  const rows = [even, odd].map(values => [first, ...values.map(value => ({ value }))]);
  assert.equal(check.row(rows[1], 1), false);
  for (let n = 1; n <= count; n++) {
    first.value = n;
    assert.ok(check.row(rows[n % 2], n));
  }
  assert.equal(check.result, count * (count + 4) / 2);
}

for (const [name, { column, odd, even, count }] of Object.entries(shapes)) {
  test(name + ' checks exact typed values, labels, sequence and digest', () => {
    observe(name, [column], [odd], [even], count);
  });
}

test('MixedRow rejects a wrong value or label at every position before crediting the row', () => {
  const mixed = ['BigInt', 'Bit', 'Decimal', 'DateTime2', 'Guid', 'VarBinary'].map(name => shapes[name]);
  mixed.push({ column: metadata('e78000' + western), odd: 'café λ', even: '東京🌍' });
  const labels = ['k', 'enabled', 'amount', 'changed', 'id', 'payload', 'label'];
  const columns = mixed.map(({ column }, i) => ({ ...column, colName: labels[i] }));
  observe('MixedRow', columns, mixed.map(s => s.odd), mixed.map(s => s.even));
});

test('metadata includes declared length, scale, precision, encoding and native type details', () => {
  for (const [name, edit] of [
    ['RowVersion', { userType: 0 }], ['Char', { dataLength: 31 }], ['NChar', { dataLength: 32 }],
    ['Decimal', { precision: 17 }], ['Decimal', { scale: 3 }], ['Time', { scale: 6 }],
    ['VarBinary', { dataLength: 257 }], ['UnicodeMax', { dataLength: 8000 }],
    ['Utf8', { collation: shapes.VarChar.column.collation }], ['Vector', { dimensions: 5 }],
    ['Vector', { baseType: 'float16' }], ['Udt', { userType: 256 }],
    ['Udt', { udtInfo: { ...shapes.Udt.column.udtInfo, typeName: 'Bytes' } }]
  ]) {
    assert.equal(workload(name)().columns([integer, { ...shapes[name].column, ...edit }]), false);
  }
});

test('a single changed byte, bit or 100 ns tick cannot pass', () => {
  const changed = Buffer.from(shapes.BinaryMax.odd);
  changed[changed.length - 1] ^= 1;
  for (const [name, value] of [
    ['BinaryMax', changed], ['Vector', new Float32Array([1, -2, 3.5, -0])],
    ['Time', decode(shapes.Time.column, '0551ca27ab08')],
    ['DateTime2', decode(shapes.DateTime2.column, '0851ca27ab0842240b')],
    ['Bit', 1], ['BigInt', -1234567890123], ['Real', -123.1250001]
  ]) {
    assert.equal(workload(name)().row([{ value: 1 }, { value }], 1), false);
  }
});

test('precision loss, missing offsets and absent native JSON support exclude those cases', () => {
  const numeric = wire('6c112608', '11004ef338de509049c4133302f0f6b04909', '11004ff338de509049c4133302f0f6b04909');
  assert.equal(numeric.odd, numeric.even);
  const offset = wire('2b07', '0a50ca27ab0842240b4a01', '0a50ca27ab0842240b0000');
  assert.deepEqual(offset.odd, offset.even);
  assert.throws(() => metadata('f4'));
  for (const name of ['Decimal38', 'DateTimeOffset', 'Json', 'vector', 'toString', 'Unknown'])
    assert.throws(() => workload(name));
});
