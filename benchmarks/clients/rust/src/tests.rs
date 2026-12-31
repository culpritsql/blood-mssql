use super::*;

#[test]
fn explicit_driver_workload_and_decimal_port_only() {
    assert!(matches!(Driver::parse("tiberius"), Ok(Driver::Tiberius)));
    assert!(matches!(Driver::parse("mssql-rs"), Ok(Driver::Microsoft)));
    assert!(Driver::parse("other").is_err());
    assert!(Workload::parse("numeric").is_err());
    assert_eq!(port("65535").unwrap(), 65535);
    for invalid in ["", " 1433", "0", "65536", "1.0", "127.0.0.1:1433", "+1433"] {
        assert!(port(invalid).is_err());
    }
}

#[test]
fn report_contains_only_the_session_and_ordered_timed_samples() {
    assert_eq!(WARMUPS, 3);
    let report = Report {
        session: Session {
            id: 8,
            protocol: -7,
            packet: 8000,
        },
        cpu_ns: 127,
        samples: std::array::from_fn(|i| Sample {
            duration_ns: (100 + i) as u64,
            summary: Summary {
                rows: 8192,
                digest: 36_704_256,
            },
        }),
    };
    let samples = (100..125)
        .map(|time| format!(r#"{{"duration_ns":{time},"rows":8192,"digest":36704256}}"#))
        .collect::<Vec<_>>()
        .join(",");
    assert_eq!(
        report.json().unwrap(),
        format!(
            "{{\"session\":8,\"protocol\":-7,\"packet\":8000,\"cpu_ns\":127,\"samples\":[{samples}]}}\n"
        )
    );
}

#[test]
fn positive_nanoseconds_reject_clock_regression_zero_and_overflow() {
    let now = process_time().unwrap();
    assert!(positive_ns(now.saturating_sub(now + Duration::from_secs(1))).is_err());
    assert!(positive_ns(Duration::ZERO).is_err());
    assert!(positive_ns(Duration::MAX).is_err());
    assert_eq!(
        positive_ns(Duration::from_nanos(u64::MAX)).unwrap(),
        u64::MAX
    );
}
