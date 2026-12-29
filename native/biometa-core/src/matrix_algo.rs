use serde_json::json;

use crate::{input, output, Options, Result};

struct Matrix {
    id_column: String,
    row_ids: Vec<String>,
    col_ids: Vec<String>,
    values: Vec<Vec<f64>>,
}

impl Matrix {
    fn read(path: &str) -> Result<Self> {
        let mut reader = input::table(path)?;
        let header = reader.headers()?.clone();
        if header.len() < 2 {
            return Err("matrix requires a row ID column and at least one numeric column".into());
        }

        let mut matrix = Self {
            id_column: header[0].to_owned(),
            row_ids: Vec::new(),
            col_ids: header.iter().skip(1).map(str::to_owned).collect(),
            values: Vec::new(),
        };
        let mut record = csv::StringRecord::new();
        while reader.read_record(&mut record)? {
            let mut row = Vec::with_capacity(matrix.col_ids.len());
            for (column, raw) in record.iter().skip(1).enumerate() {
                row.push(input::number(raw).ok_or_else(|| {
                    format!(
                        "invalid numeric value {raw:?} in row {:?}, column {:?}",
                        &record[0], matrix.col_ids[column]
                    )
                })?);
            }
            matrix.row_ids.push(record[0].to_owned());
            matrix.values.push(row);
        }
        if matrix.values.is_empty() {
            return Err("matrix requires at least one data row".into());
        }
        Ok(matrix)
    }
}

pub(crate) fn run(args: &Options) -> Result<()> {
    let mode = args.required("mode")?;
    let matrix = Matrix::read(args.required("input")?)?;
    match mode {
        "var-scale" => var_scale(matrix, args),
        "dist" => distance_matrix(matrix, args),
        "kmeans" => cluster_matrix(matrix, args),
        _ => {
            Err(format!("unknown matrix mode {mode:?}; expected var-scale, dist, or kmeans").into())
        }
    }
}

// Center in scaled units to avoid overflow for large inputs and loss of variance
// for small inputs. Subtracting a common origin first preserves nearby values.
fn center(values: &mut [f64]) -> f64 {
    let max = values.iter().fold(0.0_f64, |max, &x| max.max(x.abs()));
    if max == 0.0 {
        return 0.0;
    }
    // A power of two keeps the rescaling exact for ordinary finite differences.
    let scale = f64::from_bits(max.to_bits() & f64::INFINITY.to_bits()).max(f64::MIN_POSITIVE);

    let origin = values[0];
    let mut sum = 0.0;
    for value in &mut *values {
        let delta = *value - origin;
        *value = if delta.is_finite() {
            delta / scale
        } else {
            *value / scale - origin / scale
        };
        sum += *value;
    }
    let mean = sum / values.len() as f64;
    for value in values {
        *value -= mean;
    }
    scale
}

fn squared_norm(values: &[f64]) -> f64 {
    values.iter().map(|x| x * x).sum()
}

fn sample_sd_centered(values: &[f64]) -> f64 {
    if values.len() < 2 {
        return 0.0;
    }
    (squared_norm(values) / (values.len() - 1) as f64).sqrt()
}

fn zscore(row: &mut [f64]) {
    center(row);
    let sd = sample_sd_centered(row);
    if sd == 0.0 {
        row.fill(0.0);
    } else {
        for value in row {
            *value /= sd;
        }
    }
}

fn variable_rows(values: &[Vec<f64>], top_n: usize) -> Vec<usize> {
    let mut centered = vec![0.0; values[0].len()];
    let mut ranked: Vec<_> = values
        .iter()
        .enumerate()
        .map(|(index, row)| {
            centered.copy_from_slice(row);
            let scale = center(&mut centered);
            // Standard deviation and variance have the same order. Ranking
            // by SD avoids squaring tiny and very large finite values.
            let sd = sample_sd_centered(&centered) * scale;
            (index, sd)
        })
        .collect();
    ranked.sort_unstable_by(|a, b| b.1.total_cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
    ranked
        .into_iter()
        .take(top_n)
        .map(|entry| entry.0)
        .collect()
}

fn var_scale(mut matrix: Matrix, args: &Options) -> Result<()> {
    let pseudocount = args.parse::<f64>("log2")?;
    if pseudocount.is_some_and(|value| !value.is_finite() || value < 0.0) {
        return Err("--log2 requires a finite nonnegative pseudocount".into());
    }
    let indices = match args.parse::<usize>("top-n")? {
        Some(top_n) => variable_rows(&matrix.values, top_n),
        None => (0..matrix.values.len()).collect(),
    };
    for &index in &indices {
        let row = &mut matrix.values[index];
        if let Some(pseudocount) = pseudocount {
            for (column, value) in row.iter_mut().enumerate() {
                let transformed = (*value + pseudocount).log2();
                if !transformed.is_finite() {
                    return Err(format!(
                        "log2(count + pseudocount) is not finite in row {:?}, column {:?}",
                        matrix.row_ids[index], matrix.col_ids[column]
                    )
                    .into());
                }
                *value = transformed;
            }
        }
        if args.flag("row-zscore") {
            zscore(row);
        }
    }

    let mut writer = output::csv(args.required("output")?)?;
    writer.write_record(
        std::iter::once(matrix.id_column.as_str()).chain(matrix.col_ids.iter().map(String::as_str)),
    )?;
    for index in indices {
        writer.write_record(
            std::iter::once(matrix.row_ids[index].clone())
                .chain(matrix.values[index].iter().map(f64::to_string)),
        )?;
    }
    writer.flush()?;
    Ok(())
}

#[derive(Clone, Copy)]
enum Metric {
    Pearson,
    Spearman,
    Euclidean,
    Manhattan,
}

impl Metric {
    fn from_option(raw: &str) -> Result<Self> {
        match raw {
            "pearson" => Ok(Self::Pearson),
            "spearman" => Ok(Self::Spearman),
            "euclidean" => Ok(Self::Euclidean),
            "manhattan" => Ok(Self::Manhattan),
            _ => Err(format!("unknown distance metric {raw:?}").into()),
        }
    }

    fn correlation(self) -> bool {
        matches!(self, Self::Pearson | Self::Spearman)
    }

    fn distance(self, a: &[f64], b: &[f64]) -> f64 {
        match self {
            Self::Pearson | Self::Spearman => {
                let r: f64 = a.iter().zip(b).map(|(x, y)| x * y).sum();
                1.0 - r.clamp(-1.0, 1.0)
            }
            Self::Euclidean => {
                let squared = squared_distance(a, b);
                if squared.is_normal() {
                    squared.sqrt()
                } else {
                    a.iter()
                        .zip(b)
                        .fold(0.0_f64, |norm, (x, y)| norm.hypot(x - y))
                }
            }
            Self::Manhattan => a.iter().zip(b).map(|(x, y)| (x - y).abs()).sum(),
        }
    }
}

fn average_ranks(values: &mut [f64]) {
    let mut order: Vec<_> = (0..values.len()).collect();
    order.sort_unstable_by(|&i, &j| values[i].total_cmp(&values[j]));
    let mut start = 0;
    while start < order.len() {
        let mut end = start + 1;
        while end < order.len() && values[order[end]] == values[order[start]] {
            end += 1;
        }
        let rank = (start as f64 + 1.0 + end as f64) / 2.0;
        for &index in &order[start..end] {
            values[index] = rank;
        }
        start = end;
    }
}

fn unit_centered(values: &mut [f64]) -> bool {
    center(values);
    let norm = squared_norm(values).sqrt();
    if norm == 0.0 {
        return false;
    }
    for value in values {
        *value /= norm;
    }
    true
}

fn transpose(values: Vec<Vec<f64>>) -> Vec<Vec<f64>> {
    let mut columns: Vec<_> = (0..values[0].len())
        .map(|_| Vec::with_capacity(values.len()))
        .collect();
    for row in values {
        for (column, value) in columns.iter_mut().zip(row) {
            column.push(value);
        }
    }
    columns
}

fn distance_matrix(matrix: Matrix, args: &Options) -> Result<()> {
    let metric = Metric::from_option(args.get("metric").unwrap_or("euclidean"))?;
    let (ids, mut values) = match args.get("axis").unwrap_or("rows") {
        "rows" => (matrix.row_ids, matrix.values),
        "cols" => (matrix.col_ids, transpose(matrix.values)),
        axis => return Err(format!("unknown matrix axis {axis:?}; expected rows or cols").into()),
    };
    let mut defined = vec![true; ids.len()];
    if metric.correlation() {
        for (row, defined) in values.iter_mut().zip(&mut defined) {
            if matches!(metric, Metric::Spearman) {
                average_ranks(row);
            }
            *defined = unit_centered(row);
        }
    }

    let mut writer = output::csv(args.required("output")?)?;
    writer.write_record(std::iter::once("").chain(ids.iter().map(String::as_str)))?;
    let mut record = Vec::with_capacity(ids.len() + 1);
    // Stream rows to keep memory proportional to the input dimensions.
    for (i, a) in values.iter().enumerate() {
        record.clear();
        record.push(ids[i].clone());
        for (j, b) in values.iter().enumerate() {
            let value = if i == j {
                "0".to_owned()
            } else if defined[i] && defined[j] {
                let distance = metric.distance(a, b);
                if !distance.is_finite() {
                    return Err(format!(
                        "distance between {:?} and {:?} exceeds numeric range",
                        ids[i], ids[j]
                    )
                    .into());
                }
                distance.to_string()
            } else {
                "NA".to_owned()
            };
            record.push(value);
        }
        writer.write_record(&record)?;
    }
    writer.flush()?;
    Ok(())
}

fn squared_distance(a: &[f64], b: &[f64]) -> f64 {
    a.iter().zip(b).map(|(x, y)| (x - y) * (x - y)).sum()
}

// SplitMix64 keeps initialization reproducible without a random-number dependency.
struct SplitMix64(u64);

impl SplitMix64 {
    fn next(&mut self) -> u64 {
        self.0 = self.0.wrapping_add(0x9e3779b97f4a7c15);
        let mut x = self.0;
        x = (x ^ (x >> 30)).wrapping_mul(0xbf58476d1ce4e5b9);
        x = (x ^ (x >> 27)).wrapping_mul(0x94d049bb133111eb);
        x ^ (x >> 31)
    }

    fn unit(&mut self) -> f64 {
        (self.next() >> 11) as f64 / (1_u64 << 53) as f64
    }
}

fn initial_centers(values: &[Vec<f64>], k: usize, seed: u64) -> Result<Vec<Vec<f64>>> {
    let mut rng = SplitMix64(seed);
    let mut next = ((u128::from(rng.next()) * values.len() as u128) >> 64) as usize;
    let mut centers = Vec::with_capacity(k);
    let mut nearest = vec![f64::INFINITY; values.len()];
    let mut selected = vec![false; values.len()];
    for step in 0..k {
        centers.push(values[next].clone());
        selected[next] = true;
        if step + 1 == k {
            break;
        }

        let mut max = 0.0_f64;
        for (row, distance) in values.iter().zip(&mut nearest) {
            *distance = distance.min(squared_distance(row, &values[next]));
            max = max.max(*distance);
        }
        if !max.is_finite() {
            return Err(
                "squared distance exceeds numeric range during k-means initialization".into(),
            );
        }
        if max == 0.0 {
            next = selected.iter().position(|&used| !used).unwrap();
            continue;
        }

        // k-means++ samples the next center with probability proportional to
        // squared distance to the nearest chosen center. Scaling preserves weights.
        let total: f64 = nearest.iter().map(|d| d / max).sum();
        let mut ticket = rng.unit() * total;
        for (index, &distance) in nearest.iter().enumerate().filter(|(_, d)| **d > 0.0) {
            next = index;
            ticket -= distance / max;
            if ticket < 0.0 {
                break;
            }
        }
    }
    Ok(centers)
}

struct Clusters {
    assignments: Vec<usize>,
    cluster_sizes: Vec<usize>,
    withinss: Vec<f64>,
    iterations: usize,
    converged: bool,
}

fn lloyd(values: &[Vec<f64>], k: usize, max_iter: usize, seed: u64) -> Result<Clusters> {
    if k == 0 || k > values.len() {
        return Err(format!(
            "--k must be between 1 and the number of rows ({})",
            values.len()
        )
        .into());
    }
    if max_iter == 0 {
        return Err("--max-iter must be at least 1".into());
    }
    let mut centers = initial_centers(values, k, seed)?;
    let mut assignments = vec![0; values.len()];
    let mut next = vec![0; values.len()];
    let mut errors = vec![0.0; values.len()];
    let mut cluster_sizes = vec![0; k];
    let mut iterations = 0;
    let mut converged = false;

    for iteration in 1..=max_iter {
        cluster_sizes.fill(0);
        for ((row, &previous), (group, error)) in values
            .iter()
            .zip(&assignments)
            .zip(next.iter_mut().zip(&mut errors))
        {
            *group = previous;
            *error = squared_distance(row, &centers[previous]);
            for (candidate, center) in centers.iter().enumerate() {
                let distance = squared_distance(row, center);
                if distance < *error {
                    *group = candidate;
                    *error = distance;
                }
            }
            cluster_sizes[*group] += 1;
        }
        for empty in 0..k {
            if cluster_sizes[empty] != 0 {
                continue;
            }
            // Split off the farthest point from a cluster that can spare it.
            let index = (0..values.len())
                .filter(|&i| cluster_sizes[next[i]] > 1)
                .max_by(|&i, &j| errors[i].total_cmp(&errors[j]).then_with(|| j.cmp(&i)))
                .unwrap();
            cluster_sizes[next[index]] -= 1;
            next[index] = empty;
            cluster_sizes[empty] = 1;
        }

        iterations = iteration;
        if iteration > 1 && next == assignments {
            converged = true;
            break;
        }
        std::mem::swap(&mut assignments, &mut next);
        for center in &mut centers {
            center.fill(0.0);
        }
        for (row, &group) in values.iter().zip(&assignments) {
            let size = cluster_sizes[group] as f64;
            for (mean, x) in centers[group].iter_mut().zip(row) {
                *mean += x / size;
            }
        }
    }

    let mut withinss = vec![0.0; k];
    for (row, &group) in values.iter().zip(&assignments) {
        withinss[group] += squared_distance(row, &centers[group]);
    }
    if !withinss.iter().sum::<f64>().is_finite() {
        return Err("within-cluster sum of squares exceeds numeric range".into());
    }
    Ok(Clusters {
        assignments,
        cluster_sizes,
        withinss,
        iterations,
        converged,
    })
}

fn cluster_matrix(matrix: Matrix, args: &Options) -> Result<()> {
    let k = args
        .parse::<usize>("k")?
        .ok_or("--k is required for kmeans")?;
    let max_iter = args.parse::<usize>("max-iter")?.unwrap_or(100);
    let seed = args.parse::<u64>("seed")?.unwrap_or(10429);
    let clusters = lloyd(&matrix.values, k, max_iter, seed)?;

    let mut writer = output::csv(args.required("output")?)?;
    writer.write_record(["row_id", "cluster"])?;
    for (id, group) in matrix.row_ids.iter().zip(&clusters.assignments) {
        writer.write_record([id.as_str(), &(group + 1).to_string()])?;
    }
    writer.flush()?;

    let metrics = json!({
        "k": k,
        "seed": seed,
        "iterations": clusters.iterations,
        "converged": clusters.converged,
        "cluster_sizes": clusters.cluster_sizes,
        "withinss": clusters.withinss,
        "tot_withinss": clusters.withinss.iter().sum::<f64>(),
    });
    if let Some(path) = args.get("summary") {
        output::json(path, &metrics)
    } else {
        println!("{}", metrics);
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn close(actual: f64, expected: f64) {
        assert!((actual - expected).abs() < 1e-12, "{actual} != {expected}");
    }

    #[test]
    fn selects_rows_by_ddof_one_dispersion_with_input_order_ties() {
        let rows = vec![
            vec![7.0, 7.0, 7.0],
            vec![1.0, 2.0, 3.0],
            vec![1.0, 10.0, 19.0],
            vec![101.0, 102.0, 103.0],
        ];
        assert_eq!(variable_rows(&rows, 3), vec![2, 1, 3]);
        assert_eq!(variable_rows(&rows, 0), Vec::<usize>::new());
        assert_eq!(variable_rows(&rows, 10), vec![2, 1, 3, 0]);
    }

    #[test]
    fn sample_z_scores_and_constant_rows() {
        let mut row = [2.0, 4.0, 6.0];
        zscore(&mut row);
        for (actual, expected) in row.into_iter().zip([-1.0, 0.0, 1.0]) {
            close(actual, expected);
        }
        let mut constant = [5.0, 5.0, 5.0];
        zscore(&mut constant);
        assert_eq!(constant, [0.0; 3]);
        let mut singleton = [-5.0];
        zscore(&mut singleton);
        assert_eq!(singleton, [0.0]);
    }

    #[test]
    fn metric_values_and_average_ranks() {
        close(Metric::Euclidean.distance(&[0.0, 0.0], &[3.0, 4.0]), 5.0);
        close(Metric::Manhattan.distance(&[0.0, 0.0], &[3.0, 4.0]), 7.0);
        let mut a = [2.0, 1.0, 2.0, 4.0];
        let mut b = [3.0, 1.0, 2.0, 4.0];
        average_ranks(&mut a);
        average_ranks(&mut b);
        assert_eq!(a, [2.5, 1.0, 2.5, 4.0]);
        assert!(unit_centered(&mut a));
        assert!(unit_centered(&mut b));
        close(Metric::Spearman.distance(&a, &b), 1.0 - 0.9_f64.sqrt());
        let mut reverse = [4.0, 3.0, 2.0, 1.0];
        let mut forward = [1.0, 2.0, 3.0, 4.0];
        assert!(unit_centered(&mut reverse));
        assert!(unit_centered(&mut forward));
        close(Metric::Pearson.distance(&reverse, &forward), 2.0);
        assert!(!unit_centered(&mut [3.0, 3.0, 3.0]));
        assert!(!unit_centered(&mut [3.0]));
    }

    #[test]
    fn seeded_lloyd_is_repeatable_and_measures_residuals() {
        let rows = vec![
            vec![0.0, 1.0],
            vec![0.0, 3.0],
            vec![10.0, 2.0],
            vec![12.0, 2.0],
        ];
        let first = lloyd(&rows, 2, 100, 10429).unwrap();
        let second = lloyd(&rows, 2, 100, 10429).unwrap();
        assert_eq!(first.assignments, second.assignments);
        assert_eq!(first.cluster_sizes, vec![2, 2]);
        assert_eq!(first.assignments[0], first.assignments[1]);
        assert_eq!(first.assignments[2], first.assignments[3]);
        assert_ne!(first.assignments[0], first.assignments[2]);
        assert_eq!(first.withinss, vec![2.0, 2.0]);
        assert!(first.converged);
        let capped = lloyd(&rows, 2, 1, 10429).unwrap();
        assert_eq!(capped.iterations, 1);
        assert!(!capped.converged);
        assert!(lloyd(&rows, 0, 100, 10429).is_err());
        assert!(lloyd(&rows, 5, 100, 10429).is_err());
        assert!(lloyd(&rows, 2, 0, 10429).is_err());
    }

    #[test]
    fn lloyd_keeps_clusters_nonempty_for_identical_values() {
        let rows = vec![vec![3.0, 7.0]; 4];
        let fit = lloyd(&rows, 4, 100, 0).unwrap();
        assert_eq!(fit.cluster_sizes, vec![1; 4]);
        assert_eq!(fit.withinss, vec![0.0; 4]);
        assert!(fit.converged);
    }
}
