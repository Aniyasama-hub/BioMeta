use std::io::{self, Read, Write};

use csv::{Reader, StringRecord, Writer};
use serde_json::{json, Value};

use crate::{input, output, Options, Result};

const SAMPLE_HEADERS: [&str; 6] = [
    "sample_id",
    "library_size",
    "genes_detected",
    "median_count",
    "mt_pct",
    "retained",
];
const MAD_CONSTANT: f64 = 1.4826;

struct Thresholds<'a> {
    mt_prefix: &'a str,
    min_genes: usize,
    min_umi: f64,
    max_mt: f64,
}

impl<'a> Thresholds<'a> {
    fn from_options(args: &'a Options) -> Result<Self> {
        let min_umi = args.parse("min-umi")?.unwrap_or(0.0);
        let max_mt = args.parse("max-mt")?.unwrap_or(100.0);
        if !(0.0..=f64::MAX).contains(&min_umi) {
            return Err("--min-umi must be finite and nonnegative".into());
        }
        if !(0.0..=100.0).contains(&max_mt) {
            return Err("--max-mt must be in [0, 100]".into());
        }
        let mt_prefix = args.get("mt-prefix").unwrap_or("MT-");
        if mt_prefix.is_empty() {
            return Err("--mt-prefix must be a nonempty literal prefix".into());
        }
        Ok(Self {
            mt_prefix,
            min_genes: args.parse("min-genes")?.unwrap_or(0),
            min_umi,
            max_mt,
        })
    }

    fn retains(&self, genes_detected: usize, library_size: f64, mt_pct: f64) -> bool {
        library_size > 0.0
            && genes_detected >= self.min_genes
            && library_size >= self.min_umi
            && mt_pct <= self.max_mt
    }
}

#[derive(Default)]
struct Column {
    library_size: f64,
    mt_total: f64,
    positive_counts: Vec<f64>,
}

struct Sample {
    id: String,
    library_size: f64,
    genes_detected: usize,
    median_count: f64,
    mt_pct: f64,
    retained: bool,
}

struct Qc {
    gene_rows: usize,
    invalid_counts: usize,
    samples: Vec<Sample>,
}

fn median_with_zeros(values: &mut [f64], zeros: usize) -> f64 {
    let size = values.len() + zeros;
    let upper = size / 2;
    if upper < zeros {
        return 0.0;
    }
    let (below, upper_value, _) = values.select_nth_unstable_by(upper - zeros, f64::total_cmp);
    if !size.is_multiple_of(2) {
        return *upper_value;
    }
    let lower_value = below.iter().copied().reduce(f64::max).unwrap_or(0.0);
    f64::midpoint(lower_value, *upper_value)
}

fn summarize(mut values: Vec<f64>) -> Value {
    let center = median_with_zeros(&mut values, 0);
    for value in &mut values {
        *value = (*value - center).abs();
    }
    let mad = MAD_CONSTANT * median_with_zeros(&mut values, 0);
    json!({"median": center, "mad": mad})
}

fn read_matrix<R: Read>(table: &mut Reader<R>, thresholds: &Thresholds<'_>) -> Result<Qc> {
    let sample_ids: Vec<String> = table.headers()?.iter().skip(1).map(str::to_owned).collect();
    if sample_ids.is_empty() || sample_ids.iter().any(|id| id.trim().is_empty()) {
        return Err("the matrix must have a gene column followed by named sample columns".into());
    }

    let mut columns: Vec<Column> = (0..sample_ids.len()).map(|_| Column::default()).collect();
    let mut gene_rows = 0;
    let mut invalid_counts = 0;
    let mut row = StringRecord::new();
    let mt_prefix = thresholds.mt_prefix;
    let folded_prefix = (!mt_prefix.is_ascii()).then(|| mt_prefix.to_lowercase());
    while table.read_record(&mut row)? {
        gene_rows += 1;
        let gene = row[0].trim();
        let is_mt = match &folded_prefix {
            Some(prefix) => gene.to_lowercase().starts_with(prefix),
            None => gene
                .get(..mt_prefix.len())
                .is_some_and(|start| start.eq_ignore_ascii_case(mt_prefix)),
        };
        for (column, field) in columns.iter_mut().zip(row.iter().skip(1)) {
            match input::number(field).filter(|count| *count >= 0.0) {
                Some(count) if count > 0.0 => {
                    column.library_size += count;
                    if is_mt {
                        column.mt_total += count;
                    }
                    column.positive_counts.push(count);
                }
                Some(_) => {}
                None => invalid_counts += 1,
            }
        }
    }
    if gene_rows == 0 {
        return Err("the matrix contains no gene rows".into());
    }

    let samples = sample_ids
        .into_iter()
        .zip(columns)
        .map(|(id, mut column)| {
            let library_size = column.library_size;
            if !library_size.is_finite() {
                return Err(format!("library size overflow for sample {id:?}").into());
            }
            let genes_detected = column.positive_counts.len();
            let median_count =
                median_with_zeros(&mut column.positive_counts, gene_rows - genes_detected);
            let mt_pct = if library_size == 0.0 {
                0.0
            } else if column.mt_total <= f64::MAX / 100.0 {
                (100.0 * column.mt_total) / library_size
            } else {
                100.0 * (column.mt_total / library_size)
            };
            Ok(Sample {
                id,
                library_size,
                genes_detected,
                median_count,
                mt_pct,
                retained: thresholds.retains(genes_detected, library_size, mt_pct),
            })
        })
        .collect::<Result<Vec<_>>>()?;

    Ok(Qc {
        gene_rows,
        invalid_counts,
        samples,
    })
}

fn write_samples<W: Write>(mut writer: Writer<W>, samples: &[Sample]) -> Result<()> {
    writer.write_record(SAMPLE_HEADERS)?;
    for sample in samples {
        writer.write_record([
            sample.id.as_str(),
            &sample.library_size.to_string(),
            &sample.genes_detected.to_string(),
            &sample.median_count.to_string(),
            &sample.mt_pct.to_string(),
            if sample.retained { "true" } else { "false" },
        ])?;
    }
    writer.flush()?;
    Ok(())
}

fn summary(qc: &Qc, thresholds: &Thresholds<'_>) -> Value {
    let samples = &qc.samples;
    let retained = samples.iter().filter(|sample| sample.retained).count();
    json!({
        "gene_rows": qc.gene_rows,
        "total_samples": samples.len(),
        "retained_samples": retained,
        "dropped_samples": samples.len() - retained,
        "invalid_counts": qc.invalid_counts,
        "thresholds": {
            "mt_prefix": thresholds.mt_prefix,
            "min_genes": thresholds.min_genes,
            "min_umi": thresholds.min_umi,
            "max_mt": thresholds.max_mt,
        },
        "metrics": {
            "library_size": summarize(samples.iter().map(|sample| sample.library_size).collect()),
            "genes_detected": summarize(samples.iter().map(|sample| sample.genes_detected as f64).collect()),
            "median_count": summarize(samples.iter().map(|sample| sample.median_count).collect()),
            "mt_pct": summarize(samples.iter().map(|sample| sample.mt_pct).collect()),
        },
    })
}

pub(crate) fn run(args: &Options) -> Result<()> {
    let thresholds = Thresholds::from_options(args)?;
    let sample_path = args.get("output-sample");
    let summary_path = args.get("output-summary");
    if sample_path.is_some() && sample_path == summary_path {
        return Err("--output-sample and --output-summary must be different files".into());
    }
    let mut table = input::table(args.required("input")?)?;
    let qc = read_matrix(&mut table, &thresholds)?;
    if let Some(path) = sample_path {
        write_samples(output::csv(path)?, &qc.samples)?;
    } else if summary_path.is_none() {
        write_samples(Writer::from_writer(io::stdout().lock()), &qc.samples)?;
    }
    if let Some(path) = summary_path {
        output::json(path, &summary(&qc, &thresholds))?;
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn thresholds() -> Thresholds<'static> {
        Thresholds {
            mt_prefix: "MT-",
            min_genes: 2,
            min_umi: 8.0,
            max_mt: 25.0,
        }
    }

    fn qc(data: &str) -> Result<Qc> {
        read_matrix(&mut Reader::from_reader(data.as_bytes()), &thresholds())
    }

    #[test]
    fn median_includes_implicit_zeros_and_averages_middle_values() {
        assert_eq!(median_with_zeros(&mut [4.0], 3), 0.0);
        assert_eq!(median_with_zeros(&mut [8.0, 4.0], 2), 2.0);
        assert_eq!(median_with_zeros(&mut [9.0, 1.0, 3.0], 1), 2.0);
        assert_eq!(median_with_zeros(&mut [5.0, 3.0], 1), 3.0);
        assert_eq!(median_with_zeros(&mut [f64::MAX, f64::MAX], 0), f64::MAX);
    }

    #[test]
    fn mad_uses_the_r_constant_and_the_same_median() {
        let values = summarize(vec![8.0, 2.0, 4.0, 6.0]);
        assert_eq!(values["median"], 5.0);
        assert_eq!(values["mad"], 2.0 * 1.4826);
        assert_eq!(summarize(vec![7.0])["mad"], 0.0);
    }

    #[test]
    fn computes_qc_in_sample_order_and_checks_inclusive_thresholds() {
        let qc = qc("gene,at-limit,high-mt,low-depth\nmt-Co1,2,4,1\nA,6,4,2\nB,0,0,0\n").unwrap();
        let sample = &qc.samples[0];
        assert_eq!(sample.id, "at-limit");
        assert_eq!(sample.library_size, 8.0);
        assert_eq!(sample.genes_detected, 2);
        assert_eq!(sample.median_count, 2.0);
        assert_eq!(sample.mt_pct, 25.0);
        assert!(sample.retained);
        assert!(!qc.samples[1].retained);
        assert!(!qc.samples[2].retained);
        let audit = summary(&qc, &thresholds());
        assert_eq!(audit["gene_rows"], 3);
        assert_eq!(audit["retained_samples"], 1);
        assert_eq!(audit["dropped_samples"], 2);
        assert_eq!(audit["metrics"]["library_size"]["median"], 8.0);
    }

    #[test]
    fn tolerates_invalid_counts_and_rejects_zero_libraries() {
        let qc = qc("gene,empty,valid\nMT-G,NA,2e0\nG,+inf,6\nI,-1,\nJ,oops,0\n").unwrap();
        assert_eq!(qc.invalid_counts, 5);
        let sample = &qc.samples[0];
        assert_eq!(sample.library_size, 0.0);
        assert_eq!(sample.genes_detected, 0);
        assert_eq!(sample.median_count, 0.0);
        assert_eq!(sample.mt_pct, 0.0);
        assert!(!sample.retained);
        assert!(!Thresholds {
            min_genes: 0,
            min_umi: 0.0,
            ..thresholds()
        }
        .retains(0, 0.0, 0.0));
        assert_eq!(qc.samples[1].median_count, 1.0);
    }

    #[test]
    fn applies_mitochondrial_threshold_at_integer_percent_boundaries() {
        let thresholds = Thresholds {
            max_mt: 7.0,
            ..thresholds()
        };
        let mut reader = Reader::from_reader("gene,S\nMT-G,7\nG,93\n".as_bytes());
        let qc = read_matrix(&mut reader, &thresholds).unwrap();
        assert_eq!(qc.samples[0].mt_pct, 7.0);
        assert!(qc.samples[0].retained);
    }

    #[test]
    fn rejects_header_only_or_ragged_matrices_and_library_overflow() {
        assert!(qc("gene,S\n").is_err());
        assert!(qc("gene,S,T\nG,1\n").is_err());
        assert!(qc("gene,S\nG,1e308\nH,1e308\n").is_err());
    }
}
