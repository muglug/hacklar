namespace App\Migrations;

use namespace Hacklar;

function m_032_job_lifecycle(Hacklar\Dialect $_dialect): vec<Hacklar\Sql> {
    return vec[
        Hacklar\Sql::raw('ALTER TABLE lara_jobs ADD COLUMN failed_at BIGINT'),
        Hacklar\Sql::raw('ALTER TABLE lara_jobs ADD COLUMN queued_at BIGINT'),
        Hacklar\Sql::raw(
            'ALTER TABLE lara_jobs ADD COLUMN reserved INTEGER NOT NULL DEFAULT 0',
        ),
        Hacklar\Sql::raw(
            'UPDATE lara_jobs SET failed_at = available WHERE attempts >= 3',
        ),
        Hacklar\Sql::raw(
            'ALTER TABLE lara_queue_outbox ADD COLUMN queued_at BIGINT',
        ),
        Hacklar\Sql::raw(
            'ALTER TABLE lara_sqs_jobs ADD COLUMN queued_at BIGINT',
        ),
        Hacklar\Sql::raw(
            'ALTER TABLE lara_sqs_jobs ADD COLUMN offset_attempts INTEGER NOT NULL DEFAULT 0',
        ),
        Hacklar\Sql::raw(
            'ALTER TABLE lara_sqs_jobs ADD COLUMN reported_attempts INTEGER',
        ),
    ];
}
