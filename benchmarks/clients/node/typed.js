// Tedious delivers decoded JS values. Prepare all references once, before
// connecting. The row listener only checks the current row and adds its digest.
const scalarRows = 16_384;
const legacyRows = 1_024;
const largeRows = 256;
const maxLength = 0xffff;
const western = 'CP1252';

function pair(type, odd, even, options = {}) {
  return { type, values: [odd, even], matches: Object.is, ...options };
}

function instant(value, milliseconds) {
  return value instanceof Date && value.getTime() === milliseconds;
}

// TIME(7) and DATETIME2(7) carry the fraction below one millisecond
// separately. Both expected instants fall on millisecond boundaries.
function preciseInstant(value, milliseconds) {
  return instant(value, milliseconds) && value.nanosecondsDelta === 0;
}

function temporal(name) {
  switch (name) {
    case 'Date':
      return pair(name, Date.UTC(2000, 1, 29), Date.UTC(2024, 11, 31), { matches: instant });
    case 'Time':
      return pair(name, Date.UTC(1970, 0, 1, 1, 2, 3, 125), Date.UTC(1970, 0, 1, 21, 22, 23, 875),
        { scale: 7, matches: preciseInstant });
    case 'DateTime2':
      return pair(name, Date.UTC(2000, 1, 29, 1, 2, 3, 125), Date.UTC(2024, 11, 31, 21, 22, 23, 875),
        { scale: 7, matches: preciseInstant });
    case 'SmallDateTime':
      return pair(name, Date.UTC(2000, 1, 29, 1, 2), Date.UTC(2024, 11, 31, 21, 22), { matches: instant });
    case 'DateTime':
      return pair(name, Date.UTC(2000, 1, 29, 1, 2, 3, 120), Date.UTC(2024, 11, 31, 21, 22, 23, 480),
        { matches: instant });
    default:
      throw new Error();
  }
}

function sameBytes(value, expected) {
  return Buffer.isBuffer(value) && value.equals(expected);
}

function binary(type, oddBytes, evenBytes, options = {}) {
  return pair(type, Buffer.alloc(oddBytes, '007f80ff', 'hex'), Buffer.alloc(evenBytes, 'ff807f00', 'hex'),
    { matches: sameBytes, ...options });
}

function sameVector(value, expected) {
  if (!(value instanceof Float32Array) || value.length !== expected.length) return false;
  for (let i = 0; i < expected.length; i++) {
    if (!Object.is(value[i], expected[i])) return false;
  }
  return true;
}

function largeValue(name) {
  switch (name) {
    case 'LegacyText':
      return pair('Text', 'café £'.repeat(32), 'naïve €'.repeat(48),
        { dataLength: 0x7fffffff, codepage: western, count: legacyRows });
    case 'NText':
      return pair(name, 'λz'.repeat(96), '東京🌍'.repeat(64),
        { dataLength: 0x7ffffffe, codepage: western, count: legacyRows });
    case 'Image':
      return binary(name, 256, 512, { dataLength: 0x7fffffff, count: legacyRows });
    case 'Xml':
      return pair(name, '<r id="1">café</r>', '<r id="2">東京</r>', { count: legacyRows });
    case 'BinaryMax':
      return binary('VarBinary', 10_000, 14_000, { dataLength: maxLength, count: largeRows });
    case 'UnicodeMax':
      return pair('NVarChar', 'λz'.repeat(2_500), '東京🌍'.repeat(1_750),
        { dataLength: maxLength, codepage: western, count: largeRows });
    default:
      throw new Error();
  }
}

function expected(name) {
  switch (name) {
    case 'Bit': return pair(name, true, false);
    case 'TinyInt': return pair(name, 7, 251);
    case 'SmallInt': return pair(name, -12_345, 23_456);
    case 'Int': return pair(name, -123_456_789, 1_234_567_890);
    // BIGINT is a decimal string in the driver's public row API.
    case 'BigInt': return pair(name, '-1234567890123', '4567890123456');
    case 'Real': return pair(name, -123.125, 456.5);
    case 'Float': return pair(name, -1_234_567.625, 987_654.125);
    case 'Decimal':
      return pair('DecimalN', -12_345.625, 98_765.125, { dataLength: 9, precision: 18, scale: 4 });
    case 'SmallMoney': return pair(name, -123.125, 5_432.875);
    case 'Money': return pair(name, -1_234_567.625, 987_654.125);
    case 'Date': case 'Time': case 'DateTime2': case 'SmallDateTime': case 'DateTime':
      return temporal(name);
    case 'Guid':
      return pair('UniqueIdentifier', '00112233-4455-6677-8899-AABBCCDDEEFF',
        'FEDCBA98-7654-3210-0123-456789ABCDEF', { dataLength: 16 });
    case 'Binary': return binary(name, 32, 32, { dataLength: 32 });
    case 'VarBinary': return binary(name, 128, 192, { dataLength: 256 });
    case 'VarChar':
      return pair(name, 'café £'.repeat(16), 'naïve €'.repeat(24), { dataLength: 256, codepage: western });
    case 'Utf8':
      return pair('VarChar', 'café λ'.repeat(16), '東京🌍'.repeat(24), { dataLength: 512, codepage: 'utf-8' });
    case 'Variant': return pair(name, -123_456_789, 1_234_567_890, { dataLength: 8_009 });
    case 'Udt': return binary('UDT', 32, 32);
    case 'Vector':
      return pair(name, new Float32Array([1, -2, 3.5, 0]), new Float32Array([-0.125, 8, 2, 4.25]),
        { userType: 255, dataLength: 24, matches: sameVector });
    case 'LegacyText': case 'NText': case 'Image': case 'Xml': case 'BinaryMax': case 'UnicodeMax':
      return largeValue(name);
    default:
      throw new Error();
  }
}

function columnsFor(name) {
  if (name !== 'MixedRow') return [{ label: 'v', ...expected(name) }];
  return [
    { label: 'k', ...expected('BigInt') },
    { label: 'enabled', ...expected('Bit') },
    { label: 'amount', ...expected('Decimal') },
    { label: 'changed', ...expected('DateTime2') },
    { label: 'id', ...expected('Guid') },
    { label: 'payload', ...expected('VarBinary') },
    { label: 'label', ...pair('NVarChar', 'café λ', '東京🌍', { dataLength: 128, codepage: western }) }
  ];
}

function packetBytes(info) {
  return info?.typeName === 'PacketBytes' && info.owningSchema === 'dbo' &&
    info.dbname === 'blood_lab' && info.assemblyName === '' && info.maxByteSize === 32;
}

function matchesColumn(field, spec) {
  if (field?.colName !== spec.label || field.type?.name !== spec.type ||
      field.userType !== (spec.userType ?? 0) || field.flags !== 0 ||
      field.dataLength !== spec.dataLength || field.precision !== spec.precision ||
      field.scale !== spec.scale || field.collation?.codepage !== spec.codepage) return false;
  if (spec.type === 'Vector') return field.baseType === 'float32' && field.dimensions === 4;
  if (spec.type === 'UDT') return packetBytes(field.udtInfo);
  if (spec.type === 'Xml') return field.schema === undefined;
  return true;
}

const ordinalColumn = { label: 'n', type: 'Int' };

export function typedWorkload(name) {
  const columns = columnsFor(name);
  const width = columns.length + 1;
  return () => ({
    count: columns[0].count ?? scalarRows,
    result: 0,
    columns(fields) {
      return fields.length === width && matchesColumn(fields[0], ordinalColumn) &&
        columns.every((spec, i) => matchesColumn(fields[i + 1], spec));
    },
    row(fields, ordinal) {
      if (fields.length !== width || fields[0].value !== ordinal) return false;
      const index = (ordinal - 1) & 1;
      for (let i = 0; i < columns.length; i++) {
        const spec = columns[i];
        if (!spec.matches(fields[i + 1].value, spec.values[index])) return false;
      }
      this.result += ordinal + index + 1;
      return true;
    }
  });
}
