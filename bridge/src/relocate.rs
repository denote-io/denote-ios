//! The core remembers each vault by its absolute path, but iOS gives the app a
//! new container folder when it is updated or restored. Before the core opens,
//! vaults whose folder moved along with the container get their new path.

use std::{fs, path::Path};

use rusqlite::Connection;

const DATABASE: &str = "denote.sqlite3";

/// Points vaults that moved with `vaults_dir` at their new folder. Vaults that
/// are still where the database says, or exist in neither place, are kept as is.
pub fn relocate_vaults(
    data_dir: &Path,
    vaults_dir: &Path,
) -> Result<(), Box<dyn std::error::Error>> {
    let database = data_dir.join(DATABASE);
    if !database.is_file() || !vaults_dir.is_dir() {
        return Ok(());
    }
    let vaults_dir = fs::canonicalize(vaults_dir)?;
    let connection = Connection::open(database)?;
    let known = connection.query_row(
        "SELECT EXISTS (SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'vaults')",
        [],
        |row| row.get::<_, bool>(0),
    )?;
    if !known {
        return Ok(());
    }
    let paths = connection
        .prepare("SELECT path FROM vaults")?
        .query_map([], |row| row.get::<_, String>(0))?
        .collect::<Result<Vec<_>, _>>()?;
    for path in paths {
        let Some(name) = Path::new(&path).file_name() else {
            continue;
        };
        let moved = vaults_dir.join(name);
        if Path::new(&path).is_dir() || !moved.is_dir() {
            continue;
        }
        let Some(moved) = moved.to_str() else {
            continue;
        };
        connection.execute(
            "UPDATE vaults SET path = ?1 WHERE path = ?2",
            [moved, &path],
        )?;
    }
    Ok(())
}
