namespace App\Migrations;

use namespace Lara;

function m_043_job_group_routes(Lara\Dialect $dialect): vec<Lara\Sql> {
    $names = $dialect === Lara\Dialect::MYSQL
        ? Lara\Sql::raw(' CHARACTER SET ascii COLLATE ascii_bin')
        : Lara\Sql::raw('');
    return vec[
        Lara\Sql::raw(
            'ALTER TABLE lara_job_groups ADD COLUMN origin_target TEXT',
        ),
        Lara\Sql::raw(
            'ALTER TABLE lara_job_groups ADD COLUMN member_target TEXT',
        ),
        Lara\Sql::raw(
            'ALTER TABLE lara_job_groups ADD COLUMN member_queue_explicit INTEGER',
        ),
        Lara\Sql::raw(
            'ALTER TABLE lara_job_items ADD COLUMN delivery_connection VARCHAR(80)',
        )->then($names),
        Lara\Sql::raw(
            'ALTER TABLE lara_job_items ADD COLUMN delivery_queue VARCHAR(100)',
        )->then($names),
        Lara\Sql::raw(
            'ALTER TABLE lara_job_items ADD COLUMN delivery_route CHAR(64)',
        ),
        Lara\Sql::raw(
            'ALTER TABLE lara_job_group_history ADD COLUMN completion_target TEXT',
        ),
    ];
}
