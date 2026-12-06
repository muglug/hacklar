namespace App\Migrations;

use namespace Hacklar;

function m_044_job_group_graph(Hacklar\Dialect $_dialect): vec<Hacklar\Sql> {
    return vec[
        Hacklar\Sql::raw(
            'ALTER TABLE lara_job_groups ADD COLUMN graph_root CHAR(48)',
        ),
        Hacklar\Sql::raw(
            'ALTER TABLE lara_job_groups ADD COLUMN graph_parent CHAR(48)',
        ),
        Hacklar\Sql::raw(
            'ALTER TABLE lara_job_groups ADD COLUMN graph_slot INTEGER',
        ),
        Hacklar\Sql::raw(
            'ALTER TABLE lara_job_groups ADD COLUMN graph_batch CHAR(48)',
        ),
        Hacklar\Sql::raw(
            'ALTER TABLE lara_job_groups ADD COLUMN graph_active INTEGER',
        ),
        Hacklar\Sql::raw(
            'ALTER TABLE lara_job_items ADD COLUMN child_group_id CHAR(48)',
        ),
        Hacklar\Sql::raw(
            'ALTER TABLE lara_job_items ADD COLUMN graph_hold INTEGER',
        ),
        Hacklar\Sql::raw(
            'ALTER TABLE lara_job_items ADD COLUMN graph_callback INTEGER',
        ),
        Hacklar\Sql::raw(
            'ALTER TABLE lara_job_group_history ADD COLUMN graph_outcome VARCHAR(16)',
        ),
        Hacklar\Sql::raw(
            'CREATE INDEX lara_job_group_root ON lara_job_groups (graph_root)',
        ),
        Hacklar\Sql::raw(
            'CREATE INDEX lara_job_group_parent ON lara_job_groups (graph_parent)',
        ),
        Hacklar\Sql::raw(
            'CREATE INDEX lara_job_group_batch ON lara_job_groups (graph_batch)',
        ),
    ];
}
