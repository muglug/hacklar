namespace App\Migrations;

use namespace Lara;

function m_039_job_group_retries(Lara\Dialect $_dialect): vec<Lara\Sql> {
    return vec[
        Lara\Sql::raw(
            'ALTER TABLE lara_job_groups ADD COLUMN queue_route CHAR(64)',
        ),
        Lara\Sql::raw(
            'ALTER TABLE lara_job_items ADD COLUMN generation BIGINT NOT NULL DEFAULT 0',
        ),
        Lara\Sql::raw(
            'ALTER TABLE lara_job_items ADD COLUMN initial_delivery CHAR(48)',
        ),
    ];
}
