namespace App\Migrations;

use namespace Hacklar;

// Laravel's job_batches table, which the database batch repository uses.
function m_052_job_batches(Hacklar\Dialect $_dialect): vec<Hacklar\Sql> {
    return vec[
        Hacklar\Sql::raw(
            'CREATE TABLE IF NOT EXISTS job_batches (id VARCHAR(255) PRIMARY KEY, name VARCHAR(255) NOT NULL, total_jobs INTEGER NOT NULL, pending_jobs INTEGER NOT NULL, failed_jobs INTEGER NOT NULL, failed_job_ids LONGTEXT NOT NULL, options MEDIUMTEXT, cancelled_at INTEGER, created_at INTEGER NOT NULL, finished_at INTEGER)',
        ),
    ];
}
