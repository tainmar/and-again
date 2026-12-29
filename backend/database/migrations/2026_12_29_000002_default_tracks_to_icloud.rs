use laravel::db::AnyTransaction;

/// Only for tracks created without saying where, as an agent may. The app always says it, and no longer
/// offers Apple Photos: a new iPhone can't find the pictures there again.
pub async fn migrate(tx: &mut AnyTransaction<'_>) -> laravel::Result<()> {
    tx.schema()
        .alter("tracks", |table| {
            table.string("storage").length(24).default("icloud").change();
        })
        .await
}
