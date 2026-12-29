use std::collections::{hash_map::Entry, BTreeMap, HashMap, HashSet};

use csv::StringRecord;
use serde_json::json;

use crate::{input, output, Options, Result};

#[derive(Clone, Copy)]
enum Scale {
    Auto,
    Unit,
    Thousand,
}

impl Scale {
    fn parse(value: &str) -> Result<Self> {
        match value {
            "auto" => Ok(Self::Auto),
            "unit" => Ok(Self::Unit),
            "thousand" => Ok(Self::Thousand),
            _ => Err(format!("--scale expects auto, unit, or thousand, got {value:?}").into()),
        }
    }

    fn normalize(self, score: f64) -> Option<f64> {
        let normalized = match self {
            Self::Thousand => score / 1000.0,
            Self::Auto if score > 1.0 => score / 1000.0,
            Self::Unit | Self::Auto => score,
        };
        (0.0..=1.0).contains(&normalized).then_some(normalized)
    }
}

#[derive(Clone, Copy)]
struct Columns {
    source: usize,
    target: usize,
    score: usize,
}

impl Columns {
    fn from_header(header: &StringRecord) -> Result<Self> {
        if header.len() < 3 {
            return Err(
                "edge table requires a header with two endpoint columns and a score".into(),
            );
        }
        let find = |aliases: &[&str]| {
            aliases.iter().find_map(|alias| {
                header
                    .iter()
                    .position(|column| column.trim().eq_ignore_ascii_case(alias))
            })
        };
        let source = find(&["source", "from", "source_id", "node1", "protein1"]).unwrap_or(0);
        let target = find(&["target", "to", "target_id", "node2", "protein2"]).unwrap_or(1);
        let score = find(&["score", "combined_score", "confidence", "weight"]).unwrap_or(2);
        if source == target || source == score || target == score {
            return Err("edge table header does not identify three distinct edge columns".into());
        }
        Ok(Self {
            source,
            target,
            score,
        })
    }

    fn read(self, record: &StringRecord, scale: Scale) -> Option<(&str, &str, f64)> {
        let source = record.get(self.source)?.trim();
        let target = record.get(self.target)?.trim();
        let score = scale.normalize(input::number(record.get(self.score)?)?)?;
        (!source.is_empty() && !target.is_empty()).then_some((source, target, score))
    }
}

#[derive(Default)]
struct Network {
    scores: HashMap<(String, String), f64>,
    total: usize,
    invalid: usize,
    self_loops: usize,
    outside_nodes: usize,
    below_min_score: usize,
    duplicates: usize,
}

impl Network {
    fn add(&mut self, edge: Option<(&str, &str, f64)>, nodes: Option<&HashSet<String>>, min: f64) {
        self.total += 1;
        let Some((source, target, score)) = edge else {
            self.invalid += 1;
            return;
        };
        if source == target {
            self.self_loops += 1;
            return;
        }
        if nodes.is_some_and(|nodes| !nodes.contains(source) || !nodes.contains(target)) {
            self.outside_nodes += 1;
            return;
        }
        if score < min {
            self.below_min_score += 1;
            return;
        }

        let pair = if source < target {
            (source, target)
        } else {
            (target, source)
        };
        match self.scores.entry((pair.0.to_owned(), pair.1.to_owned())) {
            Entry::Vacant(entry) => {
                entry.insert(score);
            }
            Entry::Occupied(mut entry) => {
                self.duplicates += 1;
                *entry.get_mut() = entry.get().max(score);
            }
        }
    }

    fn degrees<'a>(&'a self, nodes: Option<&'a HashSet<String>>) -> BTreeMap<&'a str, usize> {
        let mut degrees: BTreeMap<_, _> = nodes
            .into_iter()
            .flatten()
            .map(|gene| (gene.as_str(), 0))
            .collect();
        for (source, target) in self.scores.keys() {
            *degrees.entry(source).or_default() += 1;
            *degrees.entry(target).or_default() += 1;
        }
        degrees
    }
}

pub(crate) fn run(args: &Options) -> Result<()> {
    let edges_path = args.required("edges")?;
    let output_path = args.required("output")?;
    let summary_path = args.required("summary")?;
    let min_score = args.parse("min-score")?.unwrap_or(0.0);
    if !(0.0..=1.0).contains(&min_score) {
        return Err("--min-score must be between 0 and 1".into());
    }
    let scale = Scale::parse(args.get("scale").unwrap_or("auto"))?;
    let nodes = args.get("nodes").map(input::genes).transpose()?;
    let mut edges = input::table(edges_path)?;
    let columns = Columns::from_header(edges.headers()?)?;
    let mut network = Network::default();
    let mut record = StringRecord::new();
    while edges.read_record(&mut record)? {
        network.add(columns.read(&record, scale), nodes.as_ref(), min_score);
    }

    let mut retained: Vec<_> = network.scores.iter().collect();
    retained.sort_unstable_by(|(first, _), (second, _)| first.cmp(second));
    let mut csv = output::csv(output_path)?;
    csv.write_record(["source", "target", "score"])?;
    for ((source, target), score) in retained {
        csv.write_record([source.as_str(), target.as_str(), &score.to_string()])?;
    }
    csv.flush()?;

    let degrees = network.degrees(nodes.as_ref());
    output::json(
        summary_path,
        &json!({
            "total_edges": network.total,
            "retained_edges": network.scores.len(),
            "node_count": degrees.len(),
            "node_degrees": degrees,
            "invalid_edges": network.invalid,
            "self_loops": network.self_loops,
            "outside_nodes": network.outside_nodes,
            "below_min_score": network.below_min_score,
            "duplicate_edges": network.duplicates,
        }),
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn normalizes_mixed_confidences_and_checks_bounds() {
        assert_eq!(Scale::Auto.normalize(0.25), Some(0.25));
        assert_eq!(Scale::Auto.normalize(1.0), Some(1.0));
        assert_eq!(Scale::Auto.normalize(250.0), Some(0.25));
        assert_eq!(Scale::Auto.normalize(1000.0), Some(1.0));
        assert_eq!(Scale::Thousand.normalize(1.0), Some(0.001));
        assert_eq!(Scale::Unit.normalize(250.0), None);
        assert_eq!(Scale::Auto.normalize(1001.0), None);
        assert_eq!(Scale::Auto.normalize(-1.0), None);
        assert_eq!(Scale::Auto.normalize(f64::NAN), None);
        assert!(Scale::parse("unknown").is_err());
    }

    #[test]
    fn finds_reordered_string_columns_and_reads_valid_rows() {
        let header = StringRecord::from(vec!["COMBINED_SCORE", "unused", "protein2", "protein1"]);
        let columns = Columns::from_header(&header).unwrap();
        let valid = StringRecord::from(vec!["400", "note", " B ", " A "]);
        let invalid = StringRecord::from(vec!["unreported", "note", "B", "A"]);
        assert_eq!(columns.read(&valid, Scale::Auto), Some(("A", "B", 0.4)));
        assert_eq!(columns.read(&invalid, Scale::Auto), None);
        assert!(Columns::from_header(&StringRecord::from(vec!["a", "b"])).is_err());
    }

    #[test]
    fn canonicalizes_pairs_and_reports_each_edge_once() {
        let mut network = Network::default();
        let nodes = HashSet::from(["A".into(), "B".into(), "C".into()]);
        for edge in [
            Some(("B", "A", 0.5)),
            Some(("A", "B", 0.7)),
            Some(("A", "B", 0.6)),
            Some(("A", "A", 1.0)),
            Some(("A", "D", 1.0)),
            Some(("B", "C", 0.49)),
            None,
        ] {
            network.add(edge, Some(&nodes), 0.5);
        }
        assert_eq!(network.total, 7);
        assert_eq!(network.invalid, 1);
        assert_eq!(network.self_loops, 1);
        assert_eq!(network.outside_nodes, 1);
        assert_eq!(network.below_min_score, 1);
        assert_eq!(network.duplicates, 2);
        assert_eq!(
            network.scores,
            HashMap::from([(("A".into(), "B".into()), 0.7)])
        );
        assert_eq!(
            network.degrees(Some(&nodes)),
            BTreeMap::from([("A", 1), ("B", 1), ("C", 0)])
        );
        assert_eq!(network.degrees(None), BTreeMap::from([("A", 1), ("B", 1)]));
    }
}
