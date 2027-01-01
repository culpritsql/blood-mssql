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
    Mixed,
}

impl Layout {
    pub fn check(self, columns: &[impl Column]) -> Result<()> {
        let Some((ordinal, fields)) = columns.split_first() else {
            return Err("missing columns");
        };
        let single;
        let expected = match self {
            Self::Pair(kind) => {
                single = [("v", kind)];
                single.as_slice()
            }
            Self::Mixed => MIXED_COLUMNS.as_slice(),
        };
        if !ordinal.matches("n", Kind::Int)
            || fields.len() != expected.len()
            || !fields
                .iter()
                .zip(expected)
                .all(|(column, &(name, kind))| column.matches(name, kind))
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
    Mixed(Box<[[Value; 2]; 7]>),
}

impl Fixture {
    pub fn parse(name: &str) -> Result<Self> {
        use Kind::*;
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
            "UnicodeMax" => (UnicodeMax, "unicodemax value"),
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
