import { typedWorkload } from './typed.js';

// Tedious reports the nullable TDS integer form as IntN with a byte width.
function integer(column, bytes) {
  const name = column?.type?.name;
  if (name === 'IntN') return column.dataLength === bytes;
  return name === (bytes === 4 ? 'Int' : 'BigInt');
}

export function probe() {
  return {
    count: 1,
    columns: fields => fields.length === 4 && fields.every(field => integer(field, 4)),
    row(fields) {
      if (fields.length !== 4) return false;
      const values = fields.map(field => field.value);
      if (!values.every(n => Number.isInteger(n) && n >= -2147483648 && n <= 2147483647)) return false;
      const [session, protocol, packet, encrypted] = values;
      if (session < 1 || packet < 1 || encrypted !== 1) return false;
      this.result = { session, protocol, packet };
      return true;
    }
  };
}

function expectedText(name) {
  let values;
  switch (name) {
    case 'Numeric':
    case 'Nullable':
      return null;
    case 'Unicode':
      values = ['λz'.repeat(128)];
      break;
    case 'MixedText':
      values = [
        'North '.repeat(24), '', 'café', 'A\0B', '東京港'.repeat(24),
        'orbit 🌍/'.repeat(16), 'e\u0301|ß'.repeat(24), 'q'.repeat(255)
      ];
      break;
    default:
      return undefined;
  }
  return values.map(text => ({ text, bytes: Buffer.byteLength(text, 'utf8') }));
}

export function workload(name) {
  const values = expectedText(name);
  if (values === undefined) return typedWorkload(name);
  const nullable = name === 'Nullable';
  return () => ({
    count: values ? 8_192 : 65_536,
    result: 0,
    columns(fields) {
      return fields.length === 2 && fields[0].colName === 'n' && fields[1].colName === 'v' &&
        integer(fields[0], 4) &&
        (values ? fields[1].type.name === 'NVarChar' : integer(fields[1], 8));
    },
    row(fields, ordinal) {
      if (fields.length !== 2 || fields[0].value !== ordinal) return false;
      const actual = fields[1].value;
      if (values) {
        const expected = values[ordinal % values.length];
        if (actual !== expected.text) return false;
        this.result += ordinal + expected.bytes;
      } else if (nullable && ordinal % 5 === 0) {
        if (actual !== null) return false;
        this.result += ordinal;
      } else {
        // BIGINT arrives as a decimal string. Each square and complete
        // sum is exact in Number, even for the 65,536th row.
        const square = ordinal * ordinal;
        if (actual !== String(square)) return false;
        this.result += ordinal + square;
      }
      return true;
    }
  });
}
