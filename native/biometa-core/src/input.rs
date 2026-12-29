use crate::Result;
use flate2::read::MultiGzDecoder;
use std::collections::HashSet;
use std::fs::File;
use std::io::{BufRead, BufReader, Read};

pub(crate) type Input = BufReader<Box<dyn Read>>;
pub(crate) type Table = csv::Reader<Input>;

pub(crate) fn reader(path: &str) -> Result<Input> {
    let mut source = BufReader::new(File::open(path).map_err(|err| format!("{path}: {err}"))?);
    let stream: Box<dyn Read> = if source.fill_buf()?.starts_with(&[0x1f, 0x8b]) {
        Box::new(MultiGzDecoder::new(source))
    } else {
        Box::new(source)
    };
    Ok(BufReader::with_capacity(64 * 1024, stream))
}

pub(crate) fn table(path: &str) -> Result<Table> {
    delimited(path, true)
}

fn delimited(path: &str, headers: bool) -> Result<Table> {
    let mut source = reader(path)?;
    let lower = path.to_ascii_lowercase();
    let name = lower.strip_suffix(".gz").unwrap_or(&lower);
    let delimiter = if name.ends_with(".csv") {
        b','
    } else if name.ends_with(".tsv") {
        b'\t'
    } else {
        sniff_delimiter(source.fill_buf()?)
    };
    Ok(csv::ReaderBuilder::new()
        .delimiter(delimiter)
        .has_headers(headers)
        .trim(csv::Trim::None)
        .from_reader(source))
}

fn sniff_delimiter(sample: &[u8]) -> u8 {
    let mut quoted = false;
    let mut tabs = 0;
    let mut commas = 0;
    for &byte in sample {
        match byte {
            b'"' => quoted = !quoted,
            b'\t' if !quoted => tabs += 1,
            b',' if !quoted => commas += 1,
            b'\n' | b'\r' if !quoted && (tabs > 0 || commas > 0) => break,
            _ => {}
        }
    }
    if tabs > 0 {
        b'\t'
    } else {
        b','
    }
}

pub(crate) fn number(raw: &str) -> Option<f64> {
    raw.trim()
        .parse::<f64>()
        .ok()
        .filter(|value| value.is_finite())
}

pub(crate) fn genes(path: &str) -> Result<HashSet<String>> {
    // Gene lists can have a header and extra annotation columns.
    let mut input = delimited(path, false)?;
    let mut genes = HashSet::new();
    let mut first = true;
    for record in input.records() {
        let record = record.map_err(|err| format!("{path}: {err}"))?;
        let name = record.get(0).unwrap_or_default().trim();
        if name.is_empty() {
            continue;
        }
        if first {
            first = false;
            if matches!(
                name.to_ascii_lowercase().as_str(),
                "gene"
                    | "genes"
                    | "gene_id"
                    | "gene_symbol"
                    | "symbol"
                    | "id"
                    | "node"
                    | "nodes"
                    | "node_id"
                    | "protein"
                    | "protein_id"
            ) {
                continue;
            }
        }
        genes.insert(name.to_owned());
    }
    Ok(genes)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sniffs_delimiter_outside_quoted_fields() {
        assert_eq!(sniff_delimiter(b"\"gene, name\"\tvalue\r\n"), b'\t');
        assert_eq!(sniff_delimiter(b"\"gene\tname\",value\n"), b',');
    }

    #[test]
    fn parses_finite_counts_with_whitespace_and_exponents() {
        assert_eq!(number(" 1e2\t"), Some(100.0));
        for invalid in ["", "NA", "NaN", "inf", "1e999"] {
            assert_eq!(number(invalid), None, "{invalid}");
        }
    }
}
