namespace App\Migrations;

use namespace Hacklar;

function m_049_workflow_dispatches(Hacklar\Dialect $dialect): vec<Hacklar\Sql> {
    $dispatch = Hacklar\Sql::raw(
        'CREATE TABLE IF NOT EXISTS lara_workflow_dispatches (route CHAR(64) NOT NULL, id CHAR(48) NOT NULL, run_id CHAR(48) NOT NULL, name VARCHAR(191) NOT NULL, payload LONGTEXT NOT NULL, available BIGINT NOT NULL, queued_at BIGINT, attempt_offset INTEGER, PRIMARY KEY (route, id)',
    );
    $receipt = Hacklar\Sql::raw(
        'CREATE TABLE IF NOT EXISTS lara_workflow_dispatch_receipts (id CHAR(64) PRIMARY KEY, owner CHAR(48) NOT NULL)',
    );
    if ($dialect === Hacklar\Dialect::MYSQL) {
        return vec[
            $dispatch->then(Hacklar\Sql::raw(
                ', INDEX lara_workflow_dispatch_ready (route, available, id), INDEX lara_workflow_dispatch_run (run_id))',
            )),
            $receipt,
        ];
    }
    return vec[
        $dispatch->then(Hacklar\Sql::raw(')')),
        Hacklar\Sql::raw(
            'CREATE INDEX IF NOT EXISTS lara_workflow_dispatch_ready ON lara_workflow_dispatches (route, available, id)',
        ),
        Hacklar\Sql::raw(
            'CREATE INDEX IF NOT EXISTS lara_workflow_dispatch_run ON lara_workflow_dispatches (run_id)',
        ),
        $receipt,
    ];
}
