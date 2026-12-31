use super::*;
use crate::workload::{Probe, Session, Summary, Workload};
use futures_util::stream;
use tiberius::{ColumnData as Data, ColumnType as Kind, QueryItem, Row};

fn pair(n: &str, value_name: &str, kind: Kind, value: Data<'static>) -> Row {
    Row::builder()
        .column(n, Kind::Int4, Data::I32(Some(1)))
        .column(value_name, kind, value)
        .build()
}

#[test]
fn headers_check_names_widths_and_arity() {
    let numeric = pair("n", "v", Kind::Int8, Data::I64(Some(1)));
    assert!(matches!(numeric.columns().shape(), Ok(Shape::Numeric)));
    assert!(numeric.columns()[..1].shape().is_err());
    let text = pair("n", "v", Kind::NVarchar, Data::String(None));
    assert!(matches!(text.columns().shape(), Ok(Shape::Unicode)));
    for bad in [
        pair("x", "v", Kind::Int8, Data::I64(None)),
        pair("n", "x", Kind::Int8, Data::I64(None)),
        pair("n", "v", Kind::Int4, Data::I32(None)),
    ] {
        assert!(bad.columns().shape().is_err());
    }
}

#[test]
fn both_driver_getters_preserve_typed_null_and_reject_wrong_values() {
    use mssql_rs::ColumnValues::{BigInt, Int, Null};
    let workload = Workload::Numeric;
    let baseline = pair("n", "v", Kind::Int8, Data::I64(Some(1)));
    let mut check = workload.check();
    check.accept(&baseline).unwrap();
    assert!(check.accept(&baseline).is_err());
    assert!(check.finish().is_err());
    for value in [Data::I64(None), Data::I64(Some(2)), Data::String(None)] {
        assert!(
            workload
                .check()
                .accept(&pair("n", "v", Kind::Int8, value))
                .is_err()
        );
    }

    // Only the native value getters are exercised here. Shape checks run
    // when metadata arrives, independently of data rows.
    let microsoft = |n, v| mssql_rs::Row::from_tds(&[], vec![n, v]);
    workload
        .check()
        .accept(&microsoft(Int(1), BigInt(1)))
        .unwrap();
    assert!(
        workload
            .check()
            .accept(&microsoft(Null, BigInt(1)))
            .is_err()
    );
    assert!(workload.check().accept(&microsoft(Int(1), Null)).is_err());
    assert!(
        workload
            .check()
            .accept(&microsoft(Int(2), BigInt(4)))
            .is_err()
    );
}

#[test]
fn numeric_and_unicode_validate_every_row_and_their_exact_digest() {
    use mssql_rs::ColumnValues::{BigInt, Int};
    let workload = Workload::Numeric;
    let mut check = workload.check();
    for n in 1..=65_536 {
        let square = i64::from(n).pow(2);
        let row = mssql_rs::Row::from_tds(&[], vec![Int(n), BigInt(square)]);
        check.accept(&row).unwrap();
    }
    assert_eq!(
        check.finish().unwrap(),
        Summary {
            rows: 65_536,
            digest: 93_829_287_247_872
        }
    );

    let unicode = Workload::parse("Unicode").unwrap();
    let mut check = unicode.check();
    let value = "λz".repeat(128);
    assert_eq!(value.len(), 384);
    let incorrect = Data::String(Some("zλ".repeat(128).into()));
    assert!(
        check
            .accept(&pair("n", "v", Kind::NVarchar, incorrect))
            .is_err()
    );
    for n in 1..=8192 {
        let row = Row::builder()
            .column("n", Kind::Int4, Data::I32(Some(n)))
            .column(
                "v",
                Kind::NVarchar,
                Data::String(Some(value.clone().into())),
            )
            .build();
        check.accept(&row).unwrap();
    }
    assert_eq!(
        check.finish().unwrap(),
        Summary {
            rows: 8192,
            digest: 36_704_256
        }
    );
}

#[test]
fn nullable_distinguishes_null_from_zero_and_a_missing_value_from_a_wrong_value() {
    use mssql_rs::ColumnValues::{BigInt, Int, Null};
    let workload = Workload::parse("Nullable").unwrap();
    let mut check = workload.check();
    for n in 1..=65_536 {
        let row = |v| mssql_rs::Row::from_tds(&[], vec![Int(n), v]);
        let square = i64::from(n).pow(2);
        if n == 1 {
            assert_eq!(check.accept(&row(Null)), Err("nullable value"));
        }
        if n == 5 || n == 10 {
            assert_eq!(check.accept(&row(BigInt(0))), Err("nullable value"));
            assert_eq!(check.accept(&row(BigInt(square))), Err("nullable value"));
        }
        if n == 65_536 {
            assert_eq!(
                check.accept(&row(BigInt(4_294_967_297))),
                Err("nullable value")
            );
        }
        check
            .accept(&row(if n % 5 == 0 { Null } else { BigInt(square) }))
            .unwrap();
    }
    assert_eq!(
        check.finish().unwrap(),
        Summary {
            rows: 65_536,
            digest: 75_063_000_308_122
        }
    );
}

#[test]
fn mixed_text_requires_ordinal_equality_even_when_byte_lengths_match() {
    let workload = Workload::parse("MixedText").unwrap();
    let mut check = workload.check();
    let fields = [
        "North ".repeat(24),
        String::new(),
        "café".into(),
        "A\0B".into(),
        "東京港".repeat(24),
        "orbit 🌍/".repeat(16),
        "e\u{301}|ß".repeat(24),
        "q".repeat(255),
    ];
    for n in 1..=8192 {
        let row = |value: String| {
            Row::builder()
                .column("n", Kind::Int4, Data::I32(Some(n)))
                .column("v", Kind::NVarchar, Data::String(Some(value.into())))
                .build()
        };
        let incorrect = match n {
            3 => Some("A".into()),
            6 => Some("é|ß".repeat(24)),
            8192 => Some(format!("{}Northx", "North ".repeat(23))),
            _ => None,
        };
        if let Some(value) = incorrect {
            assert_eq!(check.accept(&row(value)), Err("mixedtext value"));
        }
        check.accept(&row(fields[n as usize % 8].clone())).unwrap();
    }
    assert_eq!(
        check.finish().unwrap(),
        Summary {
            rows: 8192,
            digest: 34_524_160
        }
    );
}

enum ProbeEvent {
    Header(usize),
    Values([i32; 4]),
}

impl Event for ProbeEvent {
    fn deliver(self, set: &mut OneSet<impl Batch>) -> Result<()> {
        match self {
            Self::Header(index) => set.start(index, Shape::Probe),
            Self::Values(values) => {
                let mut row = Row::builder();
                for value in values {
                    row = row.column("probe", Kind::Int4, Data::I32(Some(value)));
                }
                let row = row.build();
                assert!(matches!(row.columns().shape(), Ok(Shape::Probe)));
                QueryItem::Row(row).deliver(set)
            }
        }
    }
}

fn probe_events(events: Vec<Result<ProbeEvent>>) -> Result<Session> {
    let runtime = tokio::runtime::Builder::new_current_thread()
        .build()
        .unwrap();
    runtime.block_on(drain(stream::iter(events), Probe::default()))
}

#[test]
fn consume_to_completion_and_fail_on_late_errors_or_extra_empty_sets() {
    use ProbeEvent::{Header, Values};
    let header = || Ok(Header(0));
    let row = || Ok(Values([4, 0x0800_0000, 8000, 1]));
    for bad in [
        vec![],
        vec![header()],
        vec![row()],
        vec![Ok(Header(1)), row()],
        vec![header(), row(), row()],
        vec![header(), row(), Ok(Header(1))],
        vec![header(), row(), header()],
        vec![header(), row(), Err("server detail")],
    ] {
        assert!(probe_events(bad).is_err_and(|e| e != "server detail"));
    }
}

#[test]
fn probes_preserve_signed_protocol_and_require_encrypted_sessions() {
    use ProbeEvent::{Header, Values};
    let probe = |values| probe_events(vec![Ok(Header(0)), Ok(Values(values))]);
    for protocol in [0x0800_0000, i32::MIN] {
        assert_eq!(
            probe([9, protocol, 8000, 1]).unwrap(),
            Session {
                id: 9,
                protocol,
                packet: 8000
            }
        );
    }
    for bad in [
        [0, 1, 8000, 1],
        [1, 2, 0, 1],
        [1, 2, 8000, 0],
        [1, 2, 8000, 2],
    ] {
        assert!(probe(bad).is_err());
    }
}
