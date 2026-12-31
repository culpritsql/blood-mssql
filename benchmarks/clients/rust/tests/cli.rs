use std::process::Command;

fn rejected(args: &[&str], stage: &str) {
    // Invalid local paths ensure no socket is opened.
    let output = Command::new(env!("CARGO_BIN_EXE_row-rust"))
        .args(args)
        .env_clear()
        .env("BLOOD_TEST_PORT", "8000")
        .env("BLOOD_TEST_ROW_CASE", "Numeric")
        .env("BLOOD_TEST_ROW_SQL", "UNPRINTABLE_QUERY")
        .env("BLOOD_TEST_ROW_PROBE", "UNPRINTABLE_PROBE")
        .env("BLOOD_TEST_PASSWORD", "UNPRINTABLE_CREDENTIAL")
        .env("BLOOD_TEST_ROOT", "relative-root")
        .env("BLOOD_TEST_CERT", "relative-leaf")
        .output()
        .unwrap();
    assert!(!output.status.success());
    assert!(output.stdout.is_empty());
    assert_eq!(output.stderr, format!("row-rust: {stage}\n").as_bytes());
}

#[test]
fn rejects_bad_inputs_without_printing_arguments_sql_or_credentials() {
    rejected(&[], "driver required");
    rejected(&["unexpected"], "expected tiberius or mssql-rs");
    rejected(&["tiberius", "extra"], "unexpected arguments");
    for name in ["tiberius", "mssql-rs"] {
        rejected(&[name], "certificate file");
    }
}
