use crate::Result;
use crate::workload::{Batch, Fields, Shape};
use futures_util::{TryStream, TryStreamExt};

// Consume all events, including metadata for empty sets and errors after the
// final data row. An early return on reaching the expected count misses both.
pub async fn drain<S, B>(mut events: S, check: B) -> Result<B::Output>
where
    S: TryStream + Unpin,
    S::Ok: Event,
    B: Batch,
{
    let mut result = OneSet {
        check,
        started: false,
    };
    while let Some(event) = events.try_next().await.map_err(|_| "query stream")? {
        event.deliver(&mut result)?;
    }
    if !result.started {
        return Err("missing result");
    }
    result.check.finish()
}

pub struct OneSet<B> {
    check: B,
    started: bool,
}

impl<B: Batch> OneSet<B> {
    fn start(&mut self, index: usize, shape: Shape) -> Result<()> {
        if self.started || index != 0 {
            return Err("extra result");
        }
        if self.check.shape() != shape {
            return Err("column types");
        }
        self.started = true;
        Ok(())
    }

    fn row(&mut self, index: usize, row: &impl Fields) -> Result<()> {
        if !self.started || index != 0 {
            return Err("unexpected row");
        }
        self.check.accept(row)
    }
}

trait Header {
    fn shape(&self) -> Result<Shape>;
}

pub trait Event {
    fn deliver(self, result: &mut OneSet<impl Batch>) -> Result<()>;
}

fn required<T, E>(field: std::result::Result<Option<T>, E>) -> Result<T> {
    field.map_err(|_| "field type")?.ok_or("null field")
}

// Both public streaming interfaces have the same item and column API.
// Keep the projections static, with no intermediate or copied row values.
macro_rules! typed_events {
    ($driver:ident, $event:path) => {
        impl Fields for $driver::Row {
            fn int(&self, index: usize) -> Result<i32> {
                required(self.try_get(index))
            }

            fn bigint(&self, index: usize) -> Result<Option<i64>> {
                self.try_get(index).map_err(|_| "field type")
            }

            fn text(&self, index: usize) -> Result<&str> {
                required(self.try_get(index))
            }
        }

        impl Header for [$driver::Column] {
            fn shape(&self) -> Result<Shape> {
                use $driver::ColumnType::{Int4, Int8, NVarchar};
                match self {
                    [n, v] if n.name() == "n" && v.name() == "v" && n.column_type() == Int4 => {
                        match v.column_type() {
                            Int8 => Ok(Shape::Numeric),
                            NVarchar => Ok(Shape::Unicode),
                            _ => Err("value type"),
                        }
                    }
                    columns
                        if columns.len() == 4
                            && columns.iter().all(|c| c.column_type() == Int4) =>
                    {
                        Ok(Shape::Probe)
                    }
                    _ => Err("unexpected columns"),
                }
            }
        }

        impl Event for $event {
            fn deliver(self, result: &mut OneSet<impl Batch>) -> Result<()> {
                match self {
                    Self::Metadata(meta) => {
                        let shape = match result.check.shape() {
                            Shape::Typed(layout) => {
                                layout.check(meta.columns())?;
                                Shape::Typed(layout)
                            }
                            _ => meta.columns().shape()?,
                        };
                        result.start(meta.result_index(), shape)
                    }
                    Self::Row(row) => result.row(row.result_index(), &row),
                }
            }
        }
    };
}

typed_events!(tiberius, tiberius::QueryItem);
typed_events!(mssql_rs, mssql_rs::compat::QueryItem);

#[cfg(test)]
mod tests;
