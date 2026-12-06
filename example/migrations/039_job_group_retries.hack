namespace App\Migrations;

use namespace Hacklar;

function m_039_job_group_retries(Hacklar\Dialect $_dialect): vec<Hacklar\Sql> {
    return vec[
        Hacklar\Sql::raw(
            'ALTER TABLE lara_job_groups ADD COLUMN queue_route CHAR(64)',
        ),
        Hacklar\Sql::raw(
            'ALTER TABLE lara_job_items ADD COLUMN generation BIGINT NOT NULL DEFAULT 0',
        ),
        Hacklar\Sql::raw(
            'ALTER TABLE lara_job_items ADD COLUMN initial_delivery CHAR(48)',
        ),
    ];
}
