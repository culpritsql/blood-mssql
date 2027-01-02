use super::*;
use crate::workload::{Batch, Summary, Workload};
use mssql_rs::{ColumnValues as Ms, DecimalParts};
use tiberius::{ColumnData as Data, ColumnType as Type, Row, numeric::Numeric, time::*};

fn field(n: i32, kind: Type, value: Data<'static>) -> Row {
    Row::builder()
        .column("n", Type::Int4, Data::I32(Some(n)))
        .column("v", kind, value)
        .build()
}

fn alternatives(name: &str, ty: Type, a: Data<'static>, b: Data<'static>) {
    let source = Workload::parse(name).unwrap();
    let mut check = source.check();
    let first = field(1, ty, a.clone());
    let crate::workload::Shape::Typed(layout) = check.shape() else {
        panic!("typed case");
    };
    layout.check(first.columns()).unwrap();
    assert!(check.accept(&field(1, ty, b.clone())).is_err());
    check.accept(&first).unwrap();
    assert!(check.accept(&field(2, ty, a)).is_err());
    check.accept(&field(2, ty, b)).unwrap();
    assert_eq!(check.finish(), Err("row count"));
}

#[test]
fn rejection_identifies_each_wire_workload() {
    for name in [
        "NullableBit",
        "NullableTinyInt",
        "NullableSmallInt",
        "NullableInt",
        "NullableBigInt",
        "NullableReal",
        "NullableFloat",
        "NullableSmallMoney",
        "NullableMoney",
        "NullableSmallDateTime",
        "NullableDateTime",
        "Char",
        "NChar",
        "RowVersion",
        "BinaryPlp",
        "UnicodePlp",
    ] {
        let job = Fixture::parse(name).unwrap();
        let err = job
            .check(&field(4, Type::Int4, Data::I32(None)), 4)
            .unwrap_err();
        assert_eq!(err, format!("{} value", name.to_ascii_lowercase()));
    }
}

#[test]
fn nullable_positions_check_typed_nulls_before_crediting_a_row() {
    use Data::*;
    let cases = [
        ("Bit", Type::Bitn, Bit(None)),
        ("TinyInt", Type::Int1, U8(None)),
        ("SmallInt", Type::Int2, I16(None)),
        ("Int", Type::Int4, I32(None)),
        ("BigInt", Type::Int8, I64(None)),
        ("Real", Type::Float4, F32(None)),
        ("Float", Type::Float8, F64(None)),
        ("SmallMoney", Type::Money, F64(None)),
        ("Money", Type::Money, F64(None)),
        ("SmallDateTime", Type::Datetimen, SmallDateTime(None)),
        ("DateTime", Type::Datetimen, DateTime(None)),
    ];
    for (name, ty, empty) in cases {
        let job = Fixture::parse(&format!("Nullable{name}")).unwrap();
        let row = field(2, ty, empty);
        job.layout().check(row.columns()).unwrap();
        assert_eq!(job.check(&row, 2), Ok(2));
        assert!(job.check(&row, 1).is_err());
        assert!(job.check(&row, 4).is_err());
        assert!(job.check(&field(2, ty, Bit(Some(false))), 2).is_err());
        assert!(Fixture::parse(name).unwrap().check(&row, 2).is_err());
    }
    let job = Fixture::parse("NullableInt").unwrap();
    assert!(job.check(&field(2, Type::Int4, I64(None)), 2).is_err());
    assert_eq!(
        job.check(&field(3, Type::Int4, I32(Some(-123456789))), 3),
        Ok(1)
    );
    assert_eq!(
        job.check(&field(4, Type::Int4, I32(Some(1234567890))), 4),
        Ok(2)
    );
    assert!(Fixture::parse("NullableMixedRow").is_err());
    assert!(Fixture::parse("NullableNullableInt").is_err());
}

#[test]
fn signed_unsigned_and_floating_point_values_are_exact() {
    use Data::*;
    alternatives("Bit", Type::Bit, Bit(Some(true)), Bit(Some(false)));
    alternatives("TinyInt", Type::Int1, U8(Some(7)), U8(Some(251)));
    alternatives("SmallInt", Type::Int2, I16(Some(-12345)), I16(Some(23456)));
    alternatives(
        "Int",
        Type::Int4,
        I32(Some(-123456789)),
        I32(Some(1234567890)),
    );
    alternatives(
        "Variant",
        Type::SSVariant,
        I32(Some(-123456789)),
        I32(Some(1234567890)),
    );
    alternatives(
        "BigInt",
        Type::Int8,
        I64(Some(-1234567890123)),
        I64(Some(4567890123456)),
    );
    alternatives("Real", Type::Float4, F32(Some(-123.125)), F32(Some(456.5)));
    alternatives(
        "Float",
        Type::Float8,
        F64(Some(-1234567.625)),
        F64(Some(987654.125)),
    );
    alternatives(
        "SmallMoney",
        Type::Money4,
        F64(Some(-123.125)),
        F64(Some(5432.875)),
    );
    alternatives(
        "Money",
        Type::Money,
        F64(Some(-1234567.625)),
        F64(Some(987654.125)),
    );
}

fn decimal(coefficient: i128, scale: u8) -> Data<'static> {
    Data::Numeric(Some(Numeric::new_with_scale(coefficient, scale)))
}

#[test]
fn decimals_preserve_all_digits_scale_and_sign() {
    alternatives(
        "Decimal",
        Type::Decimaln,
        decimal(-123456250, 4),
        decimal(987651250, 4),
    );
    let magnitude = 12345678901234567890123456789012345678;
    alternatives(
        "Decimal38",
        Type::Numericn,
        decimal(-magnitude, 8),
        decimal(23456789012345678901234567890123456789, 8),
    );
    let source = Workload::parse("Decimal38").unwrap();
    let mut check = source.check();
    let coefficient = magnitude as u128;
    for invalid in [
        DecimalParts::new(true, 38, 8, coefficient),
        DecimalParts::new(false, 37, 8, coefficient),
        DecimalParts::new(false, 38, 7, coefficient),
        DecimalParts::new(false, 38, 8, coefficient + 1),
        DecimalParts::new(false, 38, 8, coefficient ^ (1 << 64)),
    ] {
        let row = mssql_rs::Row::from_tds(&[], vec![Ms::Int(1), Ms::Numeric(invalid)]);
        assert_eq!(check.accept(&row), Err("decimal38 value"));
    }
    let valid = DecimalParts::new(false, 38, 8, coefficient);
    check
        .accept(&mssql_rs::Row::from_tds(
            &[],
            vec![Ms::Int(1), Ms::Numeric(valid)],
        ))
        .unwrap();
}

fn instant(days: u32, ticks: u64) -> DateTime2 {
    DateTime2::new(Date::new(days), Time::new(ticks, 7))
}

#[test]
fn calendar_clock_and_both_utc_day_changes() {
    let a = instant(730178, 37_231_250_000);
    let b = instant(739250, 769_438_750_000);
    alternatives(
        "Date",
        Type::Daten,
        Data::Date(Some(a.date())),
        Data::Date(Some(b.date())),
    );
    alternatives(
        "Time",
        Type::Timen,
        Data::Time(Some(a.time())),
        Data::Time(Some(b.time())),
    );
    alternatives(
        "DateTime2",
        Type::Datetime2,
        Data::DateTime2(Some(a)),
        Data::DateTime2(Some(b)),
    );
    alternatives(
        "SmallDateTime",
        Type::Datetime4,
        Data::SmallDateTime(Some(SmallDateTime::new(36583, 62))),
        Data::SmallDateTime(Some(SmallDateTime::new(45655, 1282))),
    );
    alternatives(
        "DateTime",
        Type::Datetime,
        Data::DateTime(Some(DateTime::new(36583, 1_116_936))),
        Data::DateTime(Some(DateTime::new(45655, 23_083_044))),
    );
    let utc_a = instant(730177, 703_231_250_000);
    let utc_b = instant(739251, 31_438_750_000);
    let dto = |date, minutes| Data::DateTimeOffset(Some(DateTimeOffset::new(date, minutes)));
    alternatives(
        "DateTimeOffset",
        Type::DatetimeOffsetn,
        dto(utc_a, 330),
        dto(utc_b, -210),
    );
    let fixture = Workload::parse("DateTimeOffset").unwrap();
    for invalid in [
        dto(utc_a, 0),
        dto(a, 330),
        dto(instant(730177, 703_231_250_001), 330),
    ] {
        assert_eq!(
            fixture
                .check()
                .accept(&field(1, Type::DatetimeOffsetn, invalid)),
            Err("datetimeoffset value")
        );
    }
}

fn guid(text: &str) -> Data<'static> {
    Data::Guid(Some(tiberius::Uuid::parse_str(text).unwrap()))
}

fn blob(pattern: [u8; 4], repeat: usize) -> Data<'static> {
    Data::Binary(Some(pattern.repeat(repeat).into()))
}

fn string(pattern: &str, repeat: usize) -> Data<'static> {
    Data::String(Some(pattern.repeat(repeat).into()))
}

#[test]
fn guid_order_complete_payloads_and_exact_text() {
    alternatives(
        "Guid",
        Type::Guid,
        guid("00112233-4455-6677-8899-aabbccddeeff"),
        guid("fedcba98-7654-3210-0123-456789abcdef"),
    );
    for (name, kind, a, b) in [
        ("Binary", Type::BigBinary, 8, 8),
        ("VarBinary", Type::BigVarBin, 32, 48),
        ("Udt", Type::Udt, 8, 8),
        ("Image", Type::Image, 64, 128),
        ("BinaryMax", Type::BigVarBin, 2500, 3500),
        ("BinaryPlp", Type::BigVarBin, 2500, 3500),
    ] {
        alternatives(
            name,
            kind,
            blob([0, 127, 128, 255], a),
            blob([255, 128, 127, 0], b),
        );
    }
    for (name, kind, a, m, b, n) in [
        ("VarChar", Type::BigVarChar, "café £", 16, "naïve €", 24),
        ("Utf8", Type::BigVarChar, "café λ", 16, "東京🌍", 24),
        ("LegacyText", Type::Text, "café £", 32, "naïve €", 48),
        ("NText", Type::NText, "λz", 96, "東京🌍", 64),
        ("UnicodeMax", Type::NVarchar, "λz", 2500, "東京🌍", 1750),
        ("UnicodePlp", Type::NVarchar, "λz", 2500, "東京🌍", 1750),
        ("Char", Type::BigChar, "Aé€ñ", 8, "BÅ£ø", 8),
        ("NChar", Type::NChar, "λ雪🌿", 8, "β水🚲", 8),
    ] {
        alternatives(name, kind, string(a, m), string(b, n));
    }
    alternatives(
        "RowVersion",
        Type::BigBinary,
        Data::Binary(Some(vec![1, 2, 3, 4, 5, 6, 7, 8].into())),
        Data::Binary(Some(vec![255, 254, 253, 252, 251, 250, 249, 248].into())),
    );
    let xml = |text: &str| {
        Data::Xml(Some(std::borrow::Cow::Owned(tiberius::xml::XmlData::new(
            text,
        ))))
    };
    alternatives(
        "Xml",
        Type::Xml,
        xml(r#"<r id="1">café</r>"#),
        xml(r#"<r id="2">東京</r>"#),
    );
}

fn mixed_row(replace: Option<usize>) -> Row {
    let a = [
        ("k", Type::Int8, Data::I64(Some(-1234567890123))),
        ("enabled", Type::Bit, Data::Bit(Some(true))),
        ("amount", Type::Decimaln, decimal(-123456250, 4)),
        (
            "changed",
            Type::Datetime2,
            Data::DateTime2(Some(instant(730178, 37_231_250_000))),
        ),
        (
            "id",
            Type::Guid,
            guid("00112233-4455-6677-8899-aabbccddeeff"),
        ),
        ("payload", Type::BigVarBin, blob([0, 127, 128, 255], 32)),
        ("label", Type::NVarchar, string("café λ", 1)),
    ];
    let b = [
        Data::I64(Some(4567890123456)),
        Data::Bit(Some(false)),
        decimal(987651250, 4),
        Data::DateTime2(Some(instant(739250, 769_438_750_000))),
        guid("fedcba98-7654-3210-0123-456789abcdef"),
        blob([255, 128, 127, 0], 48),
        string("東京🌍", 1),
    ];
    let mut row = Row::builder().column("n", Type::Int4, Data::I32(Some(1)));
    for (i, ((name, ty, value), other)) in a.into_iter().zip(b).enumerate() {
        row = row.column(name, ty, if Some(i) == replace { other } else { value });
    }
    row.build()
}

#[test]
fn mixed_checks_every_label_ordinal_and_field() {
    let source = Workload::parse("MixedRow").unwrap();
    let mut check = source.check();
    let valid = mixed_row(None);
    Layout::Mixed.check(valid.columns()).unwrap();
    for i in 0..7 {
        let mut columns = valid.columns().to_vec();
        columns.swap(i, i + 1);
        assert!(Layout::Mixed.check(&columns).is_err());
        assert_eq!(check.accept(&mixed_row(Some(i))), Err("mixedrow value"));
    }
    assert!(Layout::Mixed.check(&valid.columns()[..7]).is_err());
    check.accept(&valid).unwrap();
    assert_eq!(check.accept(&valid), Err("row ordinal"));
}

#[test]
fn native_json_exact_lexemes_and_float32_lane_bits() {
    let source = Workload::parse("Json").unwrap();
    let mut check = source.check();
    let json = |n, text: &str| {
        mssql_rs::Row::from_tds(&[], vec![Ms::Int(n), Ms::Json(text.to_owned().into())])
    };
    assert!(check.accept(&json(1, r#"{ "id":1,"s":"café"}"#)).is_err());
    check.accept(&json(1, r#"{"id":1,"s":"café"}"#)).unwrap();
    assert!(check.accept(&json(2, r#"{"id":1,"s":"café"}"#)).is_err());
    check.accept(&json(2, r#"{"id":2,"s":"東京"}"#)).unwrap();
    let [Value::Vector(a), Value::Vector(b)] = Kind::Vector.values() else {
        panic!("float vector")
    };
    assert!(values::same_lanes(&a, &[1., -2., 3.5, 0.]));
    assert!(values::same_lanes(&b, &[-0.125, 8., 2., 4.25]));
    assert!(!values::same_lanes(&b, &a));
    assert!(!values::same_lanes(&a, &[1., -2., 3.5, -0.]));
    assert!(!values::same_lanes(&a, &a[..3]));
}

#[test]
fn typed_summary_requires_the_final_ordinal_and_full_row_count() {
    let source = Workload::parse("Int").unwrap();
    let mut check = source.check();
    let row = |n, v| mssql_rs::Row::from_tds(&[], vec![Ms::Int(n), v]);
    assert_eq!(check.accept(&row(1, Ms::Null)), Err("int value"));
    for n in 1..=16_384 {
        let value = if n % 2 == 1 { -123456789 } else { 1234567890 };
        if n == 16_384 {
            assert_eq!(check.accept(&row(n, Ms::Int(-123456789))), Err("int value"));
        }
        check.accept(&row(n, Ms::Int(value))).unwrap();
    }
    assert_eq!(
        check.accept(&row(16_385, Ms::Int(-123456789))),
        Err("row ordinal")
    );
    assert_eq!(
        check.finish(),
        Ok(Summary {
            rows: 16_384,
            digest: 134_250_496
        })
    );
    for (name, n) in [
        ("Date", 16_384),
        ("MixedRow", 16_384),
        ("Xml", 1024),
        ("NText", 1024),
        ("Image", 1024),
        ("LegacyText", 1024),
        ("BinaryMax", 256),
        ("UnicodeMax", 256),
    ] {
        assert_eq!(Fixture::parse(name).unwrap().rows(), n);
    }
    for name in ["", "Label", "mixedrow", "Decimal38 ", "INT", "Vector4"] {
        assert!(Workload::parse(name).is_err());
    }
}

#[test]
fn matching_values_never_substitute_for_the_expected_sql_type() {
    for (expected, actual, value) in [
        (Kind::Variant, Type::Int4, Data::I32(Some(-123456789))),
        (Kind::Int, Type::SSVariant, Data::I32(Some(-123456789))),
        (Kind::Money, Type::Float8, Data::F64(Some(-1234567.625))),
        (Kind::Binary, Type::BigVarBin, blob([0, 127, 128, 255], 8)),
    ] {
        let row = field(1, actual, value);
        let [first, _] = expected.values();
        assert!(row.matches_value(1, &first).unwrap());
        assert!(Layout::Pair(expected).check(row.columns()).is_err());
    }
}

#[test]
fn signed_money_requires_both_words() {
    let source = Workload::parse("Money").unwrap();
    let mut check = source.check();
    let scaled = -12_345_676_250i64;
    let low = scaled as i32;
    let high = (scaled >> 32) as i32;
    let row = |a, b| mssql_rs::Row::from_tds(&[], vec![Ms::Int(1), Ms::Money((a, b).into())]);
    assert_eq!(check.accept(&row(low, high + 1)), Err("money value"));
    assert_eq!(check.accept(&row(low + 1, high)), Err("money value"));
    check.accept(&row(low, high)).unwrap();
}
