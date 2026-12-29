use std::collections::HashSet;
use std::io::BufRead;

use serde_json::{json, Value};

use crate::{input, output, Options, Result};

fn filter_gmt(
    reader: impl BufRead,
    universe: &HashSet<String>,
    min_size: usize,
    max_size: usize,
) -> Result<Value> {
    let mut sets = Vec::new();
    let mut total_sets = 0;
    for (index, line) in reader.lines().enumerate() {
        let line = line?;
        let line = if index == 0 {
            line.trim_start_matches('\u{feff}')
        } else {
            &line
        };
        if line.trim().is_empty() {
            continue;
        }

        let mut fields = line.split('\t').map(str::trim);
        let name = fields.next().unwrap_or_default();
        let Some(description) = fields.next().filter(|_| !name.is_empty()) else {
            return Err(format!(
                "GMT line {} requires a term name and description field",
                index + 1
            )
            .into());
        };
        total_sets += 1;
        let mut seen = HashSet::new();
        let genes: Vec<_> = fields
            .filter(|gene| universe.contains(*gene) && seen.insert(*gene))
            .collect();
        if (min_size..=max_size).contains(&genes.len()) {
            sets.push(json!({
                "name": name,
                "description": description,
                "genes": genes,
                "size": genes.len(),
            }));
        }
    }
    Ok(json!({
        "total_sets": total_sets,
        "retained_sets": sets.len(),
        "universe_size": universe.len(),
        "sets": sets,
    }))
}

pub(crate) fn run(args: &Options) -> Result<()> {
    let gmt_path = args.required("gmt")?;
    let genes_path = args.required("genes")?;
    let output_path = args.required("output")?;
    let min_size = args.parse("min-size")?.unwrap_or(1);
    let max_size = args.parse("max-size")?.unwrap_or(usize::MAX);
    if min_size > max_size {
        return Err("--min-size must not exceed --max-size".into());
    }
    let universe = input::genes(genes_path)?;
    let sets = filter_gmt(input::reader(gmt_path)?, &universe, min_size, max_size)?;
    output::json(output_path, &sets)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Cursor;

    #[test]
    fn intersects_deduplicates_and_applies_inclusive_size_bounds() {
        let text = concat!(
            "\u{feff}Two\tdescription\tB\tA\tB\tX\r\n",
            "Three\tdescription\tA\tB\tC\r\n",
            "\r\n",
            "One\tdescription\tC\tX\r\n",
            "Zero\tdescription\tX\r\n",
        );
        let universe = HashSet::from(["A".into(), "B".into(), "C".into()]);
        let result = filter_gmt(Cursor::new(text), &universe, 1, 2).unwrap();
        assert_eq!(
            result,
            json!({
                "total_sets": 4,
                "retained_sets": 2,
                "universe_size": 3,
                "sets": [
                    {"name": "Two", "description": "description", "genes": ["B", "A"], "size": 2},
                    {"name": "One", "description": "description", "genes": ["C"], "size": 1},
                ],
            })
        );
    }

    #[test]
    fn matches_exact_identifiers_and_allows_an_explicit_zero_size() {
        let text = "term\t\t gene \tGENE\tGENE.2\t";
        let universe = HashSet::from(["GENE.2".into(), "unused".into()]);
        let exact = filter_gmt(Cursor::new(text), &universe, 1, 1).unwrap();
        assert_eq!(exact["sets"][0]["genes"], json!(["GENE.2"]));
        let zero = filter_gmt(Cursor::new(text), &HashSet::new(), 0, 0).unwrap();
        assert_eq!(zero["sets"][0]["genes"], json!([]));
        assert_eq!(zero["sets"][0]["description"], "");
    }

    #[test]
    fn explains_invalid_term_lines() {
        let text = "set\tdesc\tA\n\nmalformed";
        let error = filter_gmt(Cursor::new(text), &HashSet::new(), 1, 2).unwrap_err();
        assert!(error.to_string().contains("GMT line 3"));
    }
}
