namespace App\Migrations;

use namespace Lara;

function m_044_job_group_graph(Lara\Dialect $_dialect): vec<Lara\Sql> {
    return vec[
        Lara\Sql::raw(
            'ALTER TABLE lara_job_groups ADD COLUMN graph_root CHAR(48)',
        ),
        Lara\Sql::raw(
            'ALTER TABLE lara_job_groups ADD COLUMN graph_parent CHAR(48)',
        ),
        Lara\Sql::raw(
            'ALTER TABLE lara_job_groups ADD COLUMN graph_slot INTEGER',
        ),
        Lara\Sql::raw(
            'ALTER TABLE lara_job_groups ADD COLUMN graph_batch CHAR(48)',
        ),
        Lara\Sql::raw(
            'ALTER TABLE lara_job_groups ADD COLUMN graph_active INTEGER',
        ),
        Lara\Sql::raw(
            'ALTER TABLE lara_job_items ADD COLUMN child_group_id CHAR(48)',
        ),
        Lara\Sql::raw(
            'ALTER TABLE lara_job_items ADD COLUMN graph_hold INTEGER',
        ),
        Lara\Sql::raw(
            'ALTER TABLE lara_job_items ADD COLUMN graph_callback INTEGER',
        ),
        Lara\Sql::raw(
            'ALTER TABLE lara_job_group_history ADD COLUMN graph_outcome VARCHAR(16)',
        ),
        Lara\Sql::raw(
            'CREATE INDEX lara_job_group_root ON lara_job_groups (graph_root)',
        ),
        Lara\Sql::raw(
            'CREATE INDEX lara_job_group_parent ON lara_job_groups (graph_parent)',
        ),
        Lara\Sql::raw(
            'CREATE INDEX lara_job_group_batch ON lara_job_groups (graph_batch)',
        ),
    ];
}
