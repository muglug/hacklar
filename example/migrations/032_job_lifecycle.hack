namespace App\Migrations;

use namespace Lara;

function m_032_job_lifecycle(Lara\Dialect $_dialect): vec<Lara\Sql> {
    return vec[
        Lara\Sql::raw('ALTER TABLE lara_jobs ADD COLUMN failed_at BIGINT'),
        Lara\Sql::raw('ALTER TABLE lara_jobs ADD COLUMN queued_at BIGINT'),
        Lara\Sql::raw(
            'ALTER TABLE lara_jobs ADD COLUMN reserved INTEGER NOT NULL DEFAULT 0',
        ),
        Lara\Sql::raw(
            'UPDATE lara_jobs SET failed_at = available WHERE attempts >= 3',
        ),
        Lara\Sql::raw(
            'ALTER TABLE lara_queue_outbox ADD COLUMN queued_at BIGINT',
        ),
        Lara\Sql::raw('ALTER TABLE lara_sqs_jobs ADD COLUMN queued_at BIGINT'),
        Lara\Sql::raw(
            'ALTER TABLE lara_sqs_jobs ADD COLUMN offset_attempts INTEGER NOT NULL DEFAULT 0',
        ),
        Lara\Sql::raw(
            'ALTER TABLE lara_sqs_jobs ADD COLUMN reported_attempts INTEGER',
        ),
    ];
}
