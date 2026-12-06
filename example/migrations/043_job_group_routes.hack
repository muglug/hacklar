namespace App\Migrations;

use namespace Hacklar;

function m_043_job_group_routes(Hacklar\Dialect $dialect): vec<Hacklar\Sql> {
    $names = $dialect === Hacklar\Dialect::MYSQL
        ? Hacklar\Sql::raw(' CHARACTER SET ascii COLLATE ascii_bin')
        : Hacklar\Sql::raw('');
    return vec[
        Hacklar\Sql::raw(
            'ALTER TABLE lara_job_groups ADD COLUMN origin_target TEXT',
        ),
        Hacklar\Sql::raw(
            'ALTER TABLE lara_job_groups ADD COLUMN member_target TEXT',
        ),
        Hacklar\Sql::raw(
            'ALTER TABLE lara_job_groups ADD COLUMN member_queue_explicit INTEGER',
        ),
        Hacklar\Sql::raw(
            'ALTER TABLE lara_job_items ADD COLUMN delivery_connection VARCHAR(80)',
        )->then($names),
        Hacklar\Sql::raw(
            'ALTER TABLE lara_job_items ADD COLUMN delivery_queue VARCHAR(100)',
        )->then($names),
        Hacklar\Sql::raw(
            'ALTER TABLE lara_job_items ADD COLUMN delivery_route CHAR(64)',
        ),
        Hacklar\Sql::raw(
            'ALTER TABLE lara_job_group_history ADD COLUMN completion_target TEXT',
        ),
    ];
}
