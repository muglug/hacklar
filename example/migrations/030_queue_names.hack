namespace App\Migrations;

use namespace Hacklar;

function workflow_queue_route_sql(): Hacklar\Sql {
    return Hacklar\Sql::raw(
        'ALTER TABLE lara_workflow_inputs ADD COLUMN queue_route CHAR(64)',
    );
}

function m_030_queue_names(Hacklar\Dialect $dialect): vec<Hacklar\Sql> {
    $name = $dialect === Hacklar\Dialect::MYSQL
        ? Hacklar\Sql::raw(
            ' ADD COLUMN queue_name VARCHAR(100) CHARACTER SET ascii COLLATE ascii_bin NOT NULL DEFAULT ',
        )->then(Hacklar\Sql::value('default'))
        : Hacklar\Sql::raw(
            " ADD COLUMN queue_name VARCHAR(100) NOT NULL DEFAULT 'default'",
        );
    return vec[
        Hacklar\Sql::raw('ALTER TABLE lara_jobs')->then($name),
        Hacklar\Sql::raw('ALTER TABLE lara_queue_outbox')->then($name),
        workflow_queue_route_sql(),
        Hacklar\Sql::raw(
            'CREATE INDEX lara_jobs_queue_ready ON lara_jobs (queue_name, available, id)',
        ),
        Hacklar\Sql::raw(
            'CREATE INDEX lara_outbox_queue_ready ON lara_queue_outbox (queue_name, available, id)',
        ),
    ];
}
