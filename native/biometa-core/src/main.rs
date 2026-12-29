mod gmt_filter;
mod input;
mod map_genes;
mod matrix_algo;
mod output;
mod ppi_filter;
mod qc_matrix;

use std::collections::HashMap;
use std::fmt::Display;
use std::path::Path;
use std::process::ExitCode;
use std::str::FromStr;

type Result<T> = std::result::Result<T, Box<dyn std::error::Error>>;

struct Options(HashMap<String, Option<String>>);

impl Options {
    fn read(args: &[String], values: &[&str], flags: &[&str]) -> Result<Self> {
        let mut options = HashMap::new();
        let mut args = args.iter();
        while let Some(argument) = args.next() {
            let option = argument
                .strip_prefix("--")
                .ok_or_else(|| format!("expected an option, got {argument:?}"))?;
            let (key, inline) = match option.split_once('=') {
                Some((key, value)) => (key, Some(value)),
                None => (option, None),
            };
            let value = if values.contains(&key) {
                let value = match inline {
                    Some(value) => value,
                    None => args
                        .next()
                        .map(String::as_str)
                        .filter(|value| !value.starts_with("--"))
                        .ok_or_else(|| format!("--{key} requires a value"))?,
                };
                Some(value.to_owned())
            } else if flags.contains(&key) {
                if inline.is_some() {
                    return Err(format!("--{key} is a flag and takes no value").into());
                }
                None
            } else {
                return Err(format!("unknown option --{key}").into());
            };
            let canonical_key = match key {
                "output-summary" if values.contains(&"summary") => "summary",
                _ => key,
            };
            if options.insert(canonical_key.to_owned(), value).is_some() {
                return Err(format!("--{canonical_key} specified more than once").into());
            }
        }
        Ok(Self(options))
    }

    fn get(&self, key: &str) -> Option<&str> {
        self.0.get(key).and_then(Option::as_deref)
    }

    fn required(&self, key: &str) -> Result<&str> {
        self.get(key)
            .filter(|value| !value.is_empty())
            .ok_or_else(|| format!("--{key} is required").into())
    }

    fn parse<T>(&self, key: &str) -> Result<Option<T>>
    where
        T: FromStr,
        T::Err: Display,
    {
        self.get(key)
            .map(|raw| {
                raw.parse()
                    .map_err(|err| format!("invalid --{key} {raw:?}: {err}").into())
            })
            .transpose()
    }

    fn flag(&self, key: &str) -> bool {
        self.0.contains_key(key)
    }

    fn check_output_paths(&self, inputs: &[&str], outputs: &[&str]) -> Result<()> {
        let mut used = HashMap::new();
        for &key in inputs {
            if let Some(path) = self.get(key) {
                used.insert(path_identity(path)?, key);
            }
        }
        for &key in outputs {
            if let Some(path) = self.get(key) {
                if let Some(existing) = used.insert(path_identity(path)?, key) {
                    return Err(format!("--{key} and --{existing} refer to the same path").into());
                }
            }
        }
        Ok(())
    }
}

fn path_identity(path: &str) -> Result<String> {
    let path = std::path::absolute(Path::new(path))?;
    let resolved = path.canonicalize().unwrap_or_else(|_| {
        match (path.parent(), path.file_name()) {
            (Some(parent), Some(name)) => parent.canonicalize().map(|parent| parent.join(name)),
            _ => Ok(path.clone()),
        }
        .unwrap_or(path)
    });
    let identity = resolved.to_string_lossy().into_owned();
    if cfg!(windows) {
        Ok(identity.to_lowercase())
    } else {
        Ok(identity)
    }
}

struct Command {
    name: &'static str,
    help: &'static str,
    values: &'static [&'static str],
    flags: &'static [&'static str],
    inputs: &'static [&'static str],
    outputs: &'static [&'static str],
    run: fn(&Options) -> Result<()>,
}

const COMMANDS: &[Command] = &[
    Command {
        name: "qc-matrix",
        help: "qc-matrix --input <matrix> [--output-sample <csv>] [--output-summary <json>]\n    [--mt-prefix <MT->] [--min-genes <N>] [--min-umi <N>] [--max-mt <pct>]",
        values: &["input", "output-sample", "output-summary", "mt-prefix", "min-genes", "min-umi", "max-mt"],
        flags: &[], inputs: &["input"], outputs: &["output-sample", "output-summary"],
        run: qc_matrix::run,
    },
    Command {
        name: "map-genes",
        help: "map-genes --input <table> --key-col <col> --ref <table> --ref-from <col>\n    --ref-to <col> --output <csv> --audit <json>",
        values: &["input", "key-col", "ref", "ref-from", "ref-to", "output", "audit"],
        flags: &[], inputs: &["input", "ref"], outputs: &["output", "audit"],
        run: map_genes::run,
    },
    Command {
        name: "matrix-algo",
        help: "matrix-algo --input <matrix> --output <csv> --mode <mode>\n    var-scale [--top-n <N>] [--log2 <pseudocount>] [--row-zscore]\n    dist [--metric <pearson|spearman|euclidean|manhattan>] [--axis <rows|cols>]\n    kmeans --k <K> [--max-iter <100>] [--seed <10429>] [--summary <json>]",
        values: &["input", "output", "mode", "top-n", "log2", "metric", "axis", "k", "max-iter", "seed", "summary", "output-summary"],
        flags: &["row-zscore"], inputs: &["input"], outputs: &["output", "summary"],
        run: matrix_algo::run,
    },
    Command {
        name: "ppi-filter",
        help: "ppi-filter --edges <table> [--nodes <list>] [--min-score <0..1>]\n    [--scale <auto|unit|thousand>] --output <csv> --summary <json>",
        values: &["edges", "nodes", "min-score", "scale", "output", "summary"],
        flags: &[], inputs: &["edges", "nodes"], outputs: &["output", "summary"],
        run: ppi_filter::run,
    },
    Command {
        name: "gmt-filter",
        help: "gmt-filter --gmt <path.gmt> --genes <list> [--min-size <N>]\n    [--max-size <N>] --output <json>",
        values: &["gmt", "genes", "min-size", "max-size", "output"],
        flags: &[], inputs: &["gmt", "genes"], outputs: &["output"],
        run: gmt_filter::run,
    },
];

fn run(args: &[String]) -> Result<()> {
    let Some((command_name, tail)) = args.split_first() else {
        print_help();
        return Ok(());
    };
    match command_name.as_str() {
        "--help" | "-h" => {
            print_help();
            return Ok(());
        }
        "--version" | "-V" => {
            println!("biometa-core {}", env!("CARGO_PKG_VERSION"));
            return Ok(());
        }
        _ => {}
    }
    let command = COMMANDS
        .iter()
        .find(|command| command.name == command_name)
        .ok_or_else(|| format!("unknown command {command_name:?}; see --help"))?;
    if matches!(tail, [flag] if flag == "--help" || flag == "-h") {
        println!("Usage: biometa-core {}", command.help);
        return Ok(());
    }
    let options = Options::read(tail, command.values, command.flags)?;
    options.check_output_paths(command.inputs, command.outputs)?;
    (command.run)(&options)
}

fn print_help() {
    println!(
        "BioWorkbench native matrix and gene tools\n\nUsage: biometa-core <command> [options]\n"
    );
    for command in COMMANDS {
        println!("  {}\n", command.help);
    }
    println!("Use biometa-core <command> --help for a command's options.");
}

fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().skip(1).collect();
    match run(&args) {
        Ok(()) => ExitCode::SUCCESS,
        Err(err) => {
            eprintln!("biometa-core: {err}");
            ExitCode::FAILURE
        }
    }
}
