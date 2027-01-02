mod metadata;
mod values;

use crate::Result;
pub use metadata::Column;
pub use values::TypedRow;
use values::Value;

// The outer SQL type is independent from the decoded value. In particular,
// a variant containing an INT and an ordinary INT have different metadata.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Kind {
    Bit,
    TinyInt,
    SmallInt,
    Int,
    BigInt,
    Real,
    Float,
    Decimal,
    Decimal38,
    SmallMoney,
    Money,
    Date,
    Time,
    DateTime2,
    DateTimeOffset,
    SmallDateTime,
    DateTime,
    Guid,
    Char,
    NChar,
    RowVersion,
    Binary,
    VarBinary,
    VarChar,
    Utf8,
    Variant,
    Udt,
    Json,
    Vector,
    LegacyText,
    NText,
    Image,
    Xml,
    BinaryMax,
    UnicodeMax,
    Label,
}

const MIXED_COLUMNS: [(&str, Kind); 7] = [
    ("k", Kind::BigInt),
    ("enabled", Kind::Bit),
    ("amount", Kind::Decimal),
    ("changed", Kind::DateTime2),
    ("id", Kind::Guid),
    ("payload", Kind::VarBinary),
    ("label", Kind::Label),
];

const STANDARD_ROWS: u32 = 16_384;
const LOB_ROWS: u32 = 1024;
const MAX_TYPE_ROWS: u32 = 256;

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Layout {
    Pair(Kind),
    Nullable(Kind),
    Mixed,
}

impl Layout {
    pub fn check(self, columns: &[impl Column]) -> Result<()> {
        let Some((ordinal, fields)) = columns.split_first() else {
            return Err("missing columns");
        };
        let single;
        let expected = match self {
            Self::Pair(kind) | Self::Nullable(kind) => {
                single = [("v", kind)];
                single.as_slice()
            }
            Self::Mixed => MIXED_COLUMNS.as_slice(),
        };
        if !ordinal.matches("n", Kind::Int, false)
            || fields.len() != expected.len()
            || !fields.iter().zip(expected).all(|(column, &(name, kind))| {
                column.matches(name, kind, matches!(self, Self::Nullable(_)))
            })
        {
            return Err("column metadata");
        }
        Ok(())
    }
}

pub enum Fixture {
    Pair {
        kind: Kind,
        values: [Value; 2],
        mismatch: &'static str,
    },
    Nullable {
        kind: Kind,
        values: [Value; 2],
        mismatch: &'static str,
    },
    Mixed(Box<[[Value; 2]; 7]>),
}

impl Fixture {
    pub fn parse(name: &str) -> Result<Self> {
        use Kind::*;
        if let Some(base) = name.strip_prefix("Nullable") {
            let (kind, mismatch) = match base {
                "Bit" => (Bit, "nullablebit value"),
                "TinyInt" => (TinyInt, "nullabletinyint value"),
                "SmallInt" => (SmallInt, "nullablesmallint value"),
                "Int" => (Int, "nullableint value"),
                "BigInt" => (BigInt, "nullablebigint value"),
                "Real" => (Real, "nullablereal value"),
                "Float" => (Float, "nullablefloat value"),
                "SmallMoney" => (SmallMoney, "nullablesmallmoney value"),
                "Money" => (Money, "nullablemoney value"),
                "SmallDateTime" => (SmallDateTime, "nullablesmalldatetime value"),
                "DateTime" => (DateTime, "nullabledatetime value"),
                _ => return Err("unknown nullable scalar"),
            };
            return Ok(Self::Nullable {
                kind,
                mismatch,
                values: kind.values(),
            });
        }
        let (kind, mismatch) = match name {
            "Bit" => (Bit, "bit value"),
            "TinyInt" => (TinyInt, "tinyint value"),
            "SmallInt" => (SmallInt, "smallint value"),
            "Int" => (Int, "int value"),
            "BigInt" => (BigInt, "bigint value"),
            "Real" => (Real, "real value"),
            "Float" => (Float, "float value"),
            "Decimal" => (Decimal, "decimal value"),
            "Decimal38" => (Decimal38, "decimal38 value"),
            "SmallMoney" => (SmallMoney, "smallmoney value"),
            "Money" => (Money, "money value"),
            "Date" => (Date, "date value"),
            "Time" => (Time, "time value"),
            "DateTime2" => (DateTime2, "datetime2 value"),
            "DateTimeOffset" => (DateTimeOffset, "datetimeoffset value"),
            "SmallDateTime" => (SmallDateTime, "smalldatetime value"),
            "DateTime" => (DateTime, "datetime value"),
            "Guid" => (Guid, "guid value"),
            "Char" => (Char, "char value"),
            "NChar" => (NChar, "nchar value"),
            "RowVersion" => (RowVersion, "rowversion value"),
            "Binary" => (Binary, "binary value"),
            "VarBinary" => (VarBinary, "varbinary value"),
            "VarChar" => (VarChar, "varchar value"),
            "Utf8" => (Utf8, "utf8 value"),
            "Variant" => (Variant, "variant value"),
            "Udt" => (Udt, "udt value"),
            "Json" => (Json, "json value"),
            "Vector" => (Vector, "vector value"),
            "LegacyText" => (LegacyText, "legacytext value"),
            "NText" => (NText, "ntext value"),
            "Image" => (Image, "image value"),
            "Xml" => (Xml, "xml value"),
            "BinaryMax" => (BinaryMax, "binarymax value"),
            "BinaryPlp" => (BinaryMax, "binaryplp value"),
            "UnicodeMax" => (UnicodeMax, "unicodemax value"),
            "UnicodePlp" => (UnicodeMax, "unicodeplp value"),
            "MixedRow" => {
                return Ok(Self::Mixed(Box::new(
                    MIXED_COLUMNS.map(|(_, kind)| kind.values()),
                )));
            }
            _ => return Err("unknown workload"),
        };
        Ok(Self::Pair {
            kind,
            values: kind.values(),
            mismatch,
        })
    }

    pub fn layout(&self) -> Layout {
        match self {
            Self::Pair { kind, .. } => Layout::Pair(*kind),
            Self::Nullable { kind, .. } => Layout::Nullable(*kind),
            Self::Mixed(_) => Layout::Mixed,
        }
    }

    pub fn rows(&self) -> u32 {
        match self {
            Self::Pair {
                kind: Kind::LegacyText | Kind::NText | Kind::Image | Kind::Xml,
                ..
            } => LOB_ROWS,
            Self::Pair {
                kind: Kind::BinaryMax | Kind::UnicodeMax,
                ..
            } => MAX_TYPE_ROWS,
            _ => STANDARD_ROWS,
        }
    }

    // Only credit the parity once every field matches the expected alternative.
    pub fn check(&self, row: &impl TypedRow, ordinal: u32) -> Result<u64> {
        let which = ((ordinal - 1) & 1) as usize;
        match self {
            Self::Pair {
                values, mismatch, ..
            } => {
                if !row.matches_value(1, &values[which])? {
                    return Err(mismatch);
                }
            }
            Self::Nullable {
                kind,
                values,
                mismatch,
            } => {
                let expected = if ordinal % 4 == 2 {
                    &Value::Null(*kind)
                } else {
                    &values[which]
                };
                if !row.matches_value(1, expected)? {
                    return Err(mismatch);
                }
            }
            Self::Mixed(fields) => {
                for (i, pair) in fields.iter().enumerate() {
                    if !row.matches_value(i + 1, &pair[which])? {
                        return Err("mixedrow value");
                    }
                }
            }
        }
        Ok(which as u64 + 1)
    }
}

#[cfg(test)]
mod tests;
