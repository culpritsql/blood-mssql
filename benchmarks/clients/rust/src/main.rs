mod driver;
mod stream;
mod typed;
mod workload;

use driver::{Connection, Driver};
use std::env;
use std::fmt::Write as _;
use std::io::Write as _;
use std::path::Path;
use std::process::ExitCode;
use std::time::{Duration, Instant};
use tokio::time::timeout;
use workload::{Probe, Session, Summary, Workload};

type Result<T> = std::result::Result<T, &'static str>;

const OPEN_LIMIT: Duration = Duration::from_secs(10);
const REQUEST_LIMIT: Duration = Duration::from_secs(120);
const WARMUPS: usize = 3;
const REPETITIONS: usize = 25;

fn setting(name: &'static str) -> Result<String> {
    env::var(name).ok().filter(|v| !v.is_empty()).ok_or(name)
}

fn port(text: &str) -> Result<u16> {
    if !text.bytes().all(|c| c.is_ascii_digit()) {
        return Err("invalid port");
    }
    text.parse().ok().filter(|&p| p != 0).ok_or("invalid port")
}

fn driver() -> Result<Driver> {
    let mut args = env::args_os().skip(1);
    let name = args.next().ok_or("driver required")?;
    if args.next().is_some() {
        return Err("unexpected arguments");
    }
    Driver::parse(name.to_str().ok_or("invalid driver")?)
}

#[derive(Clone, Copy, Default)]
struct Sample {
    duration_ns: u64,
    summary: Summary,
}

struct Report {
    session: Session,
    cpu_ns: u64,
    samples: [Sample; REPETITIONS],
}

impl Report {
    fn json(&self) -> Result<String> {
        let Session {
            id,
            protocol,
            packet,
        } = self.session;
        let cpu_ns = self.cpu_ns;
        let mut out = format!(
            r#"{{"session":{id},"protocol":{protocol},"packet":{packet},"cpu_ns":{cpu_ns},"samples":["#
        );
        for (i, sample) in self.samples.iter().enumerate() {
            if i != 0 {
                out.push(',');
            }
            let Sample {
                duration_ns,
                summary: Summary { rows, digest },
            } = sample;
            write!(
                out,
                r#"{{"duration_ns":{duration_ns},"rows":{rows},"digest":{digest}}}"#
            )
            .map_err(|_| "formatting receipt")?;
        }
        out.push_str("]}\n");
        Ok(out)
    }
}

async fn probe(connection: &mut Connection, sql: &str) -> Result<Session> {
    timeout(REQUEST_LIMIT, connection.batch(sql, Probe::default()))
        .await
        .map_err(|_| "probe timeout")?
}

fn process_time() -> Result<Duration> {
    cpu_time::ProcessTime::try_now()
        .map(|instant| instant.as_duration())
        .map_err(|_| "process CPU clock")
}

fn positive_ns(elapsed: Duration) -> Result<u64> {
    u64::try_from(elapsed.as_nanos())
        .ok()
        .filter(|&ns| ns > 0)
        .ok_or("invalid timing")
}

async fn measure(connection: &mut Connection, sql: &str, workload: &Workload) -> Result<Sample> {
    let check = workload.check();
    timeout(REQUEST_LIMIT, async {
        let start = Instant::now();
        let summary = connection.batch(sql, check).await?;
        let duration_ns = positive_ns(start.elapsed())?;
        Ok(Sample {
            duration_ns,
            summary,
        })
    })
    .await
    .map_err(|_| "batch timeout")?
}

async fn benchmark(
    connection: &mut Connection,
    sql: &str,
    probe_sql: &str,
    workload: Workload,
) -> Result<Report> {
    let session = probe(connection, probe_sql).await?;
    for _ in 0..WARMUPS {
        measure(connection, sql, &workload).await?;
    }
    let mut samples = [Sample::default(); REPETITIONS];
    let cpu_start = process_time()?;
    for sample in &mut samples {
        *sample = measure(connection, sql, &workload).await?;
    }
    let cpu_ns = positive_ns(process_time()?.saturating_sub(cpu_start))?;
    if session != probe(connection, probe_sql).await? {
        return Err("changed session");
    }
    Ok(Report {
        session,
        cpu_ns,
        samples,
    })
}

async fn run() -> Result<Report> {
    let driver = driver()?;
    let port = port(&setting("BLOOD_TEST_PORT")?)?;
    let certificate = setting(driver.certificate_setting())?;
    let workload = Workload::parse(&setting("BLOOD_TEST_ROW_CASE")?)?;
    let sql = setting("BLOOD_TEST_ROW_SQL")?;
    let probe_sql = setting("BLOOD_TEST_ROW_PROBE")?;
    let password = setting("BLOOD_TEST_PASSWORD")?;
    let mut connection = timeout(
        OPEN_LIMIT,
        driver.connect(port, password, Path::new(&certificate)),
    )
    .await
    .map_err(|_| "open timeout")??;
    let outcome = benchmark(&mut connection, &sql, &probe_sql, workload).await;
    let shutdown = timeout(OPEN_LIMIT, connection.close()).await;
    let report = outcome?;
    shutdown.map_err(|_| "close timeout")??;
    Ok(report)
}

fn execute() -> Result<()> {
    let runtime = tokio::runtime::Builder::new_current_thread()
        .enable_all()
        .build()
        .map_err(|_| "runtime")?;
    let report = runtime.block_on(run())?;
    std::io::stdout()
        .lock()
        .write_all(report.json()?.as_bytes())
        .map_err(|_| "output")
}

fn main() -> ExitCode {
    // A panic in a dependency must not expose login data or SQL.
    std::panic::set_hook(Box::new(|_| {
        eprintln!("row-rust: unexpected runtime failure")
    }));
    match execute() {
        Ok(()) => ExitCode::SUCCESS,
        Err(stage) => {
            eprintln!("row-rust: {stage}");
            ExitCode::FAILURE
        }
    }
}

#[cfg(test)]
mod tests;
