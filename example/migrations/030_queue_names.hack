namespace App\Migrations;

use namespace Lara;

function workflow_queue_route_sql(): Lara\Sql {
    return Lara\Sql::raw(
        'ALTER TABLE lara_workflow_inputs ADD COLUMN queue_route CHAR(64)',
    );
}

function m_030_queue_names(Lara\Dialect $dialect): vec<Lara\Sql> {
    $name = $dialect === Lara\Dialect::MYSQL
        ? Lara\Sql::raw(
            ' ADD COLUMN queue_name VARCHAR(100) CHARACTER SET ascii COLLATE ascii_bin NOT NULL DEFAULT ',
        )->then(Lara\Sql::value('default'))
        : Lara\Sql::raw(
            " ADD COLUMN queue_name VARCHAR(100) NOT NULL DEFAULT 'default'",
        );
    return vec[
        Lara\Sql::raw('ALTER TABLE lara_jobs')->then($name),
        Lara\Sql::raw('ALTER TABLE lara_queue_outbox')->then($name),
        workflow_queue_route_sql(),
        Lara\Sql::raw(
            'CREATE INDEX lara_jobs_queue_ready ON lara_jobs (queue_name, available, id)',
        ),
        Lara\Sql::raw(
            'CREATE INDEX lara_outbox_queue_ready ON lara_queue_outbox (queue_name, available, id)',
        ),
    ];
}
