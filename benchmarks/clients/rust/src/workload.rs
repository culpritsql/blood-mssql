use crate::Result;
use crate::typed::{Fixture, Layout, TypedRow};

#[derive(Clone, Copy, PartialEq, Eq)]
pub enum Shape {
    Probe,
    Numeric,
    Unicode,
    Typed(Layout),
}

pub trait Fields: TypedRow {
    fn int(&self, index: usize) -> Result<i32>;
    fn bigint(&self, index: usize) -> Result<Option<i64>>;
    fn text(&self, index: usize) -> Result<&str>;
}

pub trait Batch {
    type Output;
    fn shape(&self) -> Shape;
    fn accept(&mut self, row: &impl Fields) -> Result<()>;
    fn finish(self) -> Result<Self::Output>;
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Session {
    pub id: i32,
    pub protocol: i32,
    pub packet: i32,
}

#[derive(Default)]
pub struct Probe(Option<Session>);

impl Batch for Probe {
    type Output = Session;

    fn shape(&self) -> Shape {
        Shape::Probe
    }

    fn accept(&mut self, row: &impl Fields) -> Result<()> {
        if self.0.is_some() {
            return Err("extra probe row");
        }
        let session = Session {
            id: row.int(0)?,
            protocol: row.int(1)?,
            packet: row.int(2)?,
        };
        if session.id <= 0 || session.packet <= 0 || row.int(3)? != 1 {
            return Err("invalid session or encryption");
        }
        self.0 = Some(session);
        Ok(())
    }

    fn finish(self) -> Result<Session> {
        self.0.ok_or("missing probe row")
    }
}

pub struct TextField {
    expected: String,
    bytes: u64,
}

impl TextField {
    fn new(expected: String) -> Self {
        let bytes = expected.len() as u64;
        Self { expected, bytes }
    }

    fn check(&self, text: &str, mismatch: &'static str) -> Result<u64> {
        if text != self.expected {
            return Err(mismatch);
        }
        Ok(self.bytes)
    }
}

pub enum Workload {
    Numeric,
    Nullable,
    Unicode(TextField),
    MixedText(Box<[TextField; 8]>),
    Typed(Box<Fixture>),
}

impl Workload {
    pub fn parse(name: &str) -> Result<Self> {
        match name {
            "Numeric" => Ok(Self::Numeric),
            "Nullable" => Ok(Self::Nullable),
            "Unicode" => Ok(Self::Unicode(TextField::new("λz".repeat(128)))),
            "MixedText" => Ok(Self::MixedText(Box::new(
                [
                    "North ".repeat(24),
                    String::new(),
                    "café".into(),
                    "A\0B".into(),
                    "東京港".repeat(24),
                    "orbit 🌍/".repeat(16),
                    "e\u{301}|ß".repeat(24),
                    "q".repeat(255),
                ]
                .map(TextField::new),
            ))),
            _ => Ok(Self::Typed(Box::new(Fixture::parse(name)?))),
        }
    }

    fn count(&self) -> u32 {
        match self {
            Self::Numeric | Self::Nullable => 65_536,
            Self::Unicode(_) | Self::MixedText(_) => 8192,
            Self::Typed(fixture) => fixture.rows(),
        }
    }

    pub fn check(&self) -> RowCheck<'_> {
        RowCheck {
            workload: self,
            result: Summary::default(),
        }
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Summary {
    pub rows: u32,
    pub digest: u64,
}

pub struct RowCheck<'a> {
    workload: &'a Workload,
    result: Summary,
}

impl Batch for RowCheck<'_> {
    type Output = Summary;

    fn shape(&self) -> Shape {
        match self.workload {
            Workload::Numeric | Workload::Nullable => Shape::Numeric,
            Workload::Unicode(_) | Workload::MixedText(_) => Shape::Unicode,
            Workload::Typed(fixture) => Shape::Typed(fixture.layout()),
        }
    }

    fn accept(&mut self, row: &impl Fields) -> Result<()> {
        let n = row.int(0)?;
        let next = self.result.rows + 1;
        if next > self.workload.count() || n != next as i32 {
            return Err("row ordinal");
        }
        let value = match self.workload {
            Workload::Numeric | Workload::Nullable => {
                let nullable = matches!(self.workload, Workload::Nullable);
                let expected = if nullable && n % 5 == 0 {
                    None
                } else {
                    Some(i64::from(n) * i64::from(n))
                };
                let actual = row.bigint(1)?;
                if actual != expected {
                    return Err(if nullable {
                        "nullable value"
                    } else {
                        "numeric value"
                    });
                }
                actual.unwrap_or(0) as u64
            }
            Workload::Unicode(field) => field.check(row.text(1)?, "unicode value")?,
            Workload::Typed(fixture) => fixture.check(row, next)?,
            Workload::MixedText(fields) => {
                let field = &fields[n as usize % fields.len()];
                field.check(row.text(1)?, "mixedtext value")?
            }
        };
        self.result.rows = next;
        self.result.digest += u64::from(next) + value;
        Ok(())
    }

    fn finish(self) -> Result<Summary> {
        if self.result.rows != self.workload.count() {
            return Err("row count");
        }
        Ok(self.result)
    }
}
