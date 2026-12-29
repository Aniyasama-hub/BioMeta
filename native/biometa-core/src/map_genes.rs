use crate::{input, output, Options, Result};
use serde_json::json;
use std::collections::{HashMap, HashSet};

#[derive(Debug, PartialEq, Eq)]
enum Mapping {
    Unique(String),
    Ambiguous,
}

fn add_mapping(index: &mut HashMap<String, Mapping>, key: &str, target: &str) {
    if key.is_empty() || target.is_empty() {
        return;
    }
    // Repeated copies of one destination still resolve to a single identifier.
    match index.get_mut(key) {
        None => {
            index.insert(key.to_owned(), Mapping::Unique(target.to_owned()));
        }
        Some(entry) if *entry != Mapping::Ambiguous => {
            if matches!(entry, Mapping::Unique(previous) if previous != target) {
                *entry = Mapping::Ambiguous;
            }
        }
        Some(_) => {}
    }
}

fn column(headers: &csv::StringRecord, requested: &str, path: &str) -> Result<usize> {
    let mut matches = headers
        .iter()
        .enumerate()
        .filter(|(_, name)| name.trim() == requested);
    let (index, _) = matches
        .next()
        .ok_or_else(|| format!("{path}: missing column {requested:?}"))?;
    if matches.next().is_some() {
        return Err(format!("{path}: duplicate column {requested:?}").into());
    }
    Ok(index)
}

fn append_mapping_header(headers: &mut csv::StringRecord) {
    let mut name = "mapped_id".to_owned();
    let mut suffix = 2;
    while headers.iter().any(|header| header.trim() == name) {
        name = format!("mapped_id_{suffix}");
        suffix += 1;
    }
    headers.push_field(&name);
}

pub(crate) fn run(args: &Options) -> Result<()> {
    let source = args.required("input")?;
    let reference = args.required("ref")?;
    let output_path = args.required("output")?;
    let audit_path = args.required("audit")?;
    let key_col = args.required("key-col")?;
    let from_col = args.required("ref-from")?;
    let to_col = args.required("ref-to")?;

    let mut reference_table = input::table(reference)?;
    let headers = reference_table.headers()?;
    let from = column(headers, from_col, reference)?;
    let to = column(headers, to_col, reference)?;
    let mut index = HashMap::new();
    let mut record = csv::StringRecord::new();
    while reference_table
        .read_record(&mut record)
        .map_err(|err| format!("{reference}: {err}"))?
    {
        add_mapping(&mut index, record[from].trim(), record[to].trim());
    }

    let mut source_table = input::table(source)?;
    let mut headers = source_table.headers()?.clone();
    let source_key = column(&headers, key_col, source)?;
    append_mapping_header(&mut headers);
    let mut mapped_table = output::csv(output_path)?;
    mapped_table.write_record(&headers)?;

    let mut total_rows = 0usize;
    let mut mapped_rows = 0usize;
    let mut ambiguous_keys = HashSet::new();
    let mut unmapped_keys = HashSet::new();
    while source_table
        .read_record(&mut record)
        .map_err(|err| format!("{source}: {err}"))?
    {
        total_rows += 1;
        let key = record[source_key].trim();
        let mapped = match index.get(key) {
            Some(Mapping::Unique(target)) => {
                mapped_rows += 1;
                target.as_str()
            }
            Some(Mapping::Ambiguous) => {
                if !ambiguous_keys.contains(key) {
                    ambiguous_keys.insert(key.to_owned());
                }
                ""
            }
            None => {
                if !unmapped_keys.contains(key) {
                    unmapped_keys.insert(key.to_owned());
                }
                ""
            }
        };
        mapped_table.write_record(record.iter().chain(std::iter::once(mapped)))?;
    }
    mapped_table.flush()?;
    let mapped_fraction = if total_rows == 0 {
        0.0
    } else {
        mapped_rows as f64 / total_rows as f64
    };
    output::json(
        audit_path,
        &json!({
            "total_rows": total_rows,
            "mapped_rows": mapped_rows,
            "ambiguous_keys": ambiguous_keys.len(),
            "unmapped_keys": unmapped_keys.len(),
            "mapped_fraction": mapped_fraction,
        }),
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_distinct_nonempty_targets_make_a_key_ambiguous() {
        let mut index = HashMap::new();
        for target in ["ENSG0001", "ENSG0001", ""] {
            add_mapping(&mut index, "ID", target);
        }
        add_mapping(&mut index, "", "ENSG0002");
        assert_eq!(index.len(), 1);
        assert_eq!(index["ID"], Mapping::Unique("ENSG0001".into()));
        add_mapping(&mut index, "ID", "ENSG0002");
        add_mapping(&mut index, "ID", "ENSG0001");
        assert_eq!(index["ID"], Mapping::Ambiguous);
    }

    #[test]
    fn keeps_existing_mapped_columns_and_detects_duplicate_input_headers() {
        let mut headers = csv::StringRecord::from(vec!["gene", "mapped_id", "mapped_id_2", "gene"]);
        assert!(column(&headers, "gene", "input").is_err());
        append_mapping_header(&mut headers);
        assert_eq!(&headers[4], "mapped_id_3");
    }
}
