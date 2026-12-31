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

export function workload(name) {
  if (name !== 'Numeric' && name !== 'Unicode') throw new Error();
  const numeric = name === 'Numeric';
  const text = numeric ? '' : 'λz'.repeat(128);
  const bytes = Buffer.byteLength(text, 'utf8');
  const count = numeric ? 65_536 : 8_192;
  return () => ({
    count,
    result: 0,
    columns(fields) {
      return fields.length === 2 && fields[0].colName === 'n' && fields[1].colName === 'v' &&
        integer(fields[0], 4) &&
        (numeric ? integer(fields[1], 8) : fields[1].type.name === 'NVarChar');
    },
    row(fields, ordinal) {
      if (fields.length !== 2 || fields[0].value !== ordinal) return false;
      // BIGINT arrives as a decimal string. The maximum square is 2^32
      // and the largest complete sum is 93,829,287,247,872, both exact.
      const value = numeric ? ordinal * ordinal : bytes;
      if (fields[1].value !== (numeric ? String(value) : text)) return false;
      this.result += ordinal + value;
      return true;
    }
  });
}
