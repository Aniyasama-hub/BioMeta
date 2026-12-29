use crate::Result;
use std::fs::File;
use std::io::{BufWriter, Write};

pub(crate) fn csv(path: &str) -> Result<csv::Writer<BufWriter<File>>> {
    Ok(csv::Writer::from_writer(file(path)?))
}

pub(crate) fn json(path: &str, data: &serde_json::Value) -> Result<()> {
    let mut writer = file(path)?;
    serde_json::to_writer(&mut writer, data)?;
    writeln!(writer)?;
    writer.flush()?;
    Ok(())
}

fn file(path: &str) -> Result<BufWriter<File>> {
    let file = File::create(path).map_err(|err| format!("{path}: {err}"))?;
    Ok(BufWriter::new(file))
}
