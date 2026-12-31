use crate::Result;

#[derive(Clone, Copy, PartialEq, Eq)]
pub enum Shape {
    Probe,
    Numeric,
    Unicode,
}

pub trait Fields {
    fn int(&self, index: usize) -> Result<i32>;
    fn bigint(&self, index: usize) -> Result<i64>;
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

pub enum Workload {
    Numeric,
    Unicode { expected: String, bytes: u64 },
}

impl Workload {
    pub fn parse(name: &str) -> Result<Self> {
        match name {
            "Numeric" => Ok(Self::Numeric),
            "Unicode" => {
                let expected = "λz".repeat(128);
                let bytes = expected.len() as u64;
                Ok(Self::Unicode { expected, bytes })
            }
            _ => Err("unknown workload"),
        }
    }

    fn count(&self) -> u32 {
        match self {
            Self::Numeric => 65_536,
            Self::Unicode { .. } => 8192,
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
            Workload::Numeric => Shape::Numeric,
            Workload::Unicode { .. } => Shape::Unicode,
        }
    }

    fn accept(&mut self, row: &impl Fields) -> Result<()> {
        let n = row.int(0)?;
        let next = self.result.rows + 1;
        if next > self.workload.count() || n != next as i32 {
            return Err("row ordinal");
        }
        let value = match self.workload {
            Workload::Numeric => {
                let square = row.bigint(1)?;
                if square != i64::from(n) * i64::from(n) {
                    return Err("numeric value");
                }
                square as u64
            }
            Workload::Unicode { expected, bytes } => {
                if row.text(1)? != expected {
                    return Err("unicode value");
                }
                *bytes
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
