use super::Kind;
use crate::Result;

pub trait TypedRow {
    fn matches_value(&self, index: usize, expected: &Value) -> Result<bool>;
}

pub enum Value {
    Null(Kind),
    Bit(bool),
    TinyInt(u8),
    SmallInt(i16),
    Int(i32),
    BigInt(i64),
    Real(f32),
    Float(f64),
    Decimal {
        coefficient: i128,
        precision: u8,
        scale: u8,
    },
    SmallMoney {
        units: i32,
        exact: f64,
    },
    Money {
        units: i64,
        exact: f64,
    },
    Date(u32),
    Time(u64),
    DateTime2(u32, u64),
    DateTimeOffset {
        days: u32,
        ticks: u64,
        offset: i16,
    },
    SmallDateTime(u16, u16),
    DateTime(i32, u32),
    Guid(u128),
    Bytes(Vec<u8>),
    Text(String),
    Xml(&'static str),
    Json(&'static str),
    Vector([f32; 4]),
}

// Days since 0001-01-01. The legacy types use 1900-01-01.
const FEB_29_2000: u32 = 730_178;
const DEC_31_2024: u32 = 739_250;
const JAN_1_1900: u32 = 693_595;
const SCALE: u8 = 7;

const fn ticks(hour: u64, minute: u64, second: u64, millis: u64) -> u64 {
    (((hour * 60 + minute) * 60 + second) * 1000 + millis) * 10_000
}

const EARLY: u64 = ticks(1, 2, 3, 125);
const LATE: u64 = ticks(21, 22, 23, 875);

fn bytes(a: usize, b: usize) -> [Value; 2] {
    [
        Value::Bytes([0, 127, 128, 255].repeat(a)),
        Value::Bytes([255, 128, 127, 0].repeat(b)),
    ]
}

fn text(a: &str, m: usize, b: &str, n: usize) -> [Value; 2] {
    [Value::Text(a.repeat(m)), Value::Text(b.repeat(n))]
}

impl Kind {
    pub(super) fn values(self) -> [Value; 2] {
        use Value as V;
        match self {
            Self::Bit => [true, false].map(V::Bit),
            Self::TinyInt => [7, 251].map(V::TinyInt),
            Self::SmallInt => [-12_345, 23_456].map(V::SmallInt),
            Self::Int | Self::Variant => [-123_456_789, 1_234_567_890].map(V::Int),
            Self::BigInt => [-1_234_567_890_123, 4_567_890_123_456].map(V::BigInt),
            Self::Real => [-123.125, 456.5].map(V::Real),
            Self::Float => [-1_234_567.625, 987_654.125].map(V::Float),
            Self::Decimal => [-123_456_250, 987_651_250].map(|coefficient| V::Decimal {
                coefficient,
                precision: 18,
                scale: 4,
            }),
            Self::Decimal38 => [
                -12_345_678_901_234_567_890_123_456_789_012_345_678,
                23_456_789_012_345_678_901_234_567_890_123_456_789,
            ]
            .map(|coefficient| V::Decimal {
                coefficient,
                precision: 38,
                scale: 8,
            }),
            Self::SmallMoney => [-1_231_250, 54_328_750].map(|units| V::SmallMoney {
                units,
                exact: f64::from(units) / 10_000.0,
            }),
            Self::Money => [-12_345_676_250, 9_876_541_250].map(|units| V::Money {
                units,
                exact: units as f64 / 10_000.0,
            }),
            Self::Date => [FEB_29_2000, DEC_31_2024].map(V::Date),
            Self::Time => [EARLY, LATE].map(V::Time),
            Self::DateTime2 => [
                V::DateTime2(FEB_29_2000, EARLY),
                V::DateTime2(DEC_31_2024, LATE),
            ],
            // UTC ticks cross midnight in opposite directions. Compare the original offsets too.
            Self::DateTimeOffset => [
                V::DateTimeOffset {
                    days: FEB_29_2000 - 1,
                    ticks: ticks(19, 32, 3, 125),
                    offset: 330,
                },
                V::DateTimeOffset {
                    days: DEC_31_2024 + 1,
                    ticks: ticks(0, 52, 23, 875),
                    offset: -210,
                },
            ],
            Self::SmallDateTime => [
                V::SmallDateTime((FEB_29_2000 - JAN_1_1900) as u16, 62),
                V::SmallDateTime((DEC_31_2024 - JAN_1_1900) as u16, 21 * 60 + 22),
            ],
            Self::DateTime => [
                V::DateTime((FEB_29_2000 - JAN_1_1900) as i32, 3723 * 300 + 36),
                V::DateTime((DEC_31_2024 - JAN_1_1900) as i32, 76_943 * 300 + 144),
            ],
            Self::Guid => [
                0x00112233_4455_6677_8899_aabbccddeeff,
                0xfedcba98_7654_3210_0123_456789abcdef,
            ]
            .map(V::Guid),
            Self::Char => text("Aé€ñ", 8, "BÅ£ø", 8),
            Self::NChar => text("λ雪🌿", 8, "β水🚲", 8),
            Self::RowVersion => [
                V::Bytes(vec![1, 2, 3, 4, 5, 6, 7, 8]),
                V::Bytes(vec![255, 254, 253, 252, 251, 250, 249, 248]),
            ],
            Self::Binary | Self::Udt => bytes(8, 8),
            Self::VarBinary => bytes(32, 48),
            Self::Image => bytes(64, 128),
            Self::BinaryMax => bytes(2500, 3500),
            Self::VarChar => text("café £", 16, "naïve €", 24),
            Self::Utf8 => text("café λ", 16, "東京🌍", 24),
            Self::LegacyText => text("café £", 32, "naïve €", 48),
            Self::NText => text("λz", 96, "東京🌍", 64),
            Self::UnicodeMax => text("λz", 2500, "東京🌍", 1750),
            Self::Label => text("café λ", 1, "東京🌍", 1),
            Self::Json => [r#"{"id":1,"s":"café"}"#, r#"{"id":2,"s":"東京"}"#].map(V::Json),
            Self::Xml => [r#"<r id="1">café</r>"#, r#"<r id="2">東京</r>"#].map(V::Xml),
            Self::Vector => [[1., -2., 3.5, 0.], [-0.125, 8., 2., 4.25]].map(V::Vector),
        }
    }
}

impl TypedRow for tiberius::Row {
    fn matches_value(&self, index: usize, expected: &Value) -> Result<bool> {
        use Value as V;
        use tiberius::ColumnData as Data;

        let value = self.get_column_data(index).map_err(|_| "missing field")?;
        Ok(match (expected, value) {
            (V::Null(Kind::Bit), Data::Bit(None))
            | (V::Null(Kind::TinyInt), Data::U8(None))
            | (V::Null(Kind::SmallInt), Data::I16(None))
            | (V::Null(Kind::Int), Data::I32(None))
            | (V::Null(Kind::BigInt), Data::I64(None))
            | (V::Null(Kind::Real), Data::F32(None))
            | (V::Null(Kind::Float | Kind::SmallMoney | Kind::Money), Data::F64(None))
            | (V::Null(Kind::SmallDateTime), Data::SmallDateTime(None))
            | (V::Null(Kind::DateTime), Data::DateTime(None)) => true,
            (V::Bit(a), Data::Bit(Some(b))) => a == b,
            (V::TinyInt(a), Data::U8(Some(b))) => a == b,
            (V::SmallInt(a), Data::I16(Some(b))) => a == b,
            (V::Int(a), Data::I32(Some(b))) => a == b,
            (V::BigInt(a), Data::I64(Some(b))) => a == b,
            (V::Real(a), Data::F32(Some(b))) => a.to_bits() == b.to_bits(),
            (V::Float(a), Data::F64(Some(b))) => a.to_bits() == b.to_bits(),
            (
                V::Decimal {
                    coefficient, scale, ..
                },
                Data::Numeric(Some(d)),
            ) => *coefficient == d.value() && *scale == d.scale(),
            // Fixed money arrives as f64. The exact test amounts are binary fractions.
            (V::SmallMoney { exact, .. } | V::Money { exact, .. }, Data::F64(Some(b))) => {
                exact.to_bits() == b.to_bits()
            }
            (V::Date(days), Data::Date(Some(d))) => *days == d.days(),
            (V::Time(ticks), Data::Time(Some(t))) => *ticks == t.increments() && t.scale() == SCALE,
            (V::DateTime2(days, ticks), Data::DateTime2(Some(d))) => {
                *days == d.date().days()
                    && *ticks == d.time().increments()
                    && d.time().scale() == SCALE
            }
            (
                V::DateTimeOffset {
                    days,
                    ticks,
                    offset,
                },
                Data::DateTimeOffset(Some(d)),
            ) => {
                let utc = d.datetime2();
                *days == utc.date().days()
                    && *ticks == utc.time().increments()
                    && utc.time().scale() == SCALE
                    && *offset == d.offset()
            }
            (V::SmallDateTime(days, minutes), Data::SmallDateTime(Some(d))) => {
                *days == d.days() && *minutes == d.seconds_fragments()
            }
            (V::DateTime(days, fragments), Data::DateTime(Some(d))) => {
                *days == d.days() && *fragments == d.seconds_fragments()
            }
            (V::Guid(a), Data::Guid(Some(b))) => *a == b.as_u128(),
            (V::Bytes(a), Data::Binary(Some(b))) => a.as_slice() == b.as_ref(),
            (V::Text(a), Data::String(Some(b))) => a == b.as_ref(),
            (V::Xml(a), Data::Xml(Some(b))) => *a == b.as_ref().as_ref(),
            _ => false,
        })
    }
}

impl TypedRow for mssql_rs::Row {
    fn matches_value(&self, index: usize, expected: &Value) -> Result<bool> {
        use Value as V;
        use mssql_rs::ColumnValues as Data;

        // Borrow the driver's native values. The compatibility column iterator
        // materializes an owned copy of each field, including max-length values.
        let value = self.raw_value(index).ok_or("missing field")?;
        Ok(match (expected, value) {
            (V::Null(_), Data::Null) => true,
            (V::Bit(a), Data::Bit(b)) => a == b,
            (V::TinyInt(a), Data::TinyInt(b)) => a == b,
            (V::SmallInt(a), Data::SmallInt(b)) => a == b,
            (V::Int(a), Data::Int(b)) => a == b,
            (V::BigInt(a), Data::BigInt(b)) => a == b,
            (V::Real(a), Data::Real(b)) => a.to_bits() == b.to_bits(),
            (V::Float(a), Data::Float(b)) => a.to_bits() == b.to_bits(),
            (
                V::Decimal {
                    coefficient,
                    precision,
                    scale,
                },
                Data::Decimal(d) | Data::Numeric(d),
            ) => {
                *precision == d.precision
                    && *scale == d.scale
                    && d.is_positive == (*coefficient >= 0)
                    && coefficient.unsigned_abs() == d.magnitude()
            }
            (V::SmallMoney { units, .. }, Data::SmallMoney(b)) => *units == b.int_val,
            (V::Money { units, .. }, Data::Money(b)) => {
                *units == (i64::from(b.msb_part) << 32 | i64::from(b.lsb_part as u32))
            }
            (V::Date(days), Data::Date(d)) => *days == d.get_days(),
            (V::Time(ticks), Data::Time(t)) => *ticks == t.time_nanoseconds && t.scale == SCALE,
            (V::DateTime2(days, ticks), Data::DateTime2(d)) => {
                *days == d.days && *ticks == d.time.time_nanoseconds && d.time.scale == SCALE
            }
            (
                V::DateTimeOffset {
                    days,
                    ticks,
                    offset,
                },
                Data::DateTimeOffset(d),
            ) => {
                *days == d.datetime2.days
                    && *ticks == d.datetime2.time.time_nanoseconds
                    && d.datetime2.time.scale == SCALE
                    && *offset == d.offset
            }
            (V::SmallDateTime(days, minutes), Data::SmallDateTime(d)) => {
                *days == d.days && *minutes == d.time
            }
            (V::DateTime(days, fragments), Data::DateTime(d)) => {
                *days == d.days && *fragments == d.time
            }
            (V::Guid(a), Data::Uuid(b)) => *a == b.as_u128(),
            (V::Bytes(a), Data::Bytes(b)) => a == b,
            (V::Json(a), Data::Json(b)) => a.as_bytes() == b.bytes.as_slice(),
            (V::Text(a), Data::String(_)) => {
                self.try_get::<&str, _>(index).map_err(|_| "text field")? == Some(a.as_str())
            }
            (V::Xml(a), Data::Xml(_)) => {
                self.try_get::<&str, _>(index).map_err(|_| "xml field")? == Some(*a)
            }
            (V::Vector(a), Data::Vector(b)) => {
                b.base_type().element_size_bytes() == size_of::<f32>()
                    && b.as_f32().is_some_and(|v| same_lanes(a, v))
            }
            _ => false,
        })
    }
}

pub(super) fn same_lanes(expected: &[f32; 4], actual: &[f32]) -> bool {
    actual.len() == expected.len()
        && actual
            .iter()
            .zip(expected)
            .all(|(x, y)| x.to_bits() == y.to_bits())
}
