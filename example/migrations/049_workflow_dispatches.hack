namespace App\Migrations;

use namespace Lara;

function m_049_workflow_dispatches(Lara\Dialect $dialect): vec<Lara\Sql> {
    $dispatch = Lara\Sql::raw(
        'CREATE TABLE IF NOT EXISTS lara_workflow_dispatches (route CHAR(64) NOT NULL, id CHAR(48) NOT NULL, run_id CHAR(48) NOT NULL, name VARCHAR(191) NOT NULL, payload LONGTEXT NOT NULL, available BIGINT NOT NULL, queued_at BIGINT, attempt_offset INTEGER, PRIMARY KEY (route, id)',
    );
    $receipt = Lara\Sql::raw(
        'CREATE TABLE IF NOT EXISTS lara_workflow_dispatch_receipts (id CHAR(64) PRIMARY KEY, owner CHAR(48) NOT NULL)',
    );
    if ($dialect === Lara\Dialect::MYSQL) {
        return vec[
            $dispatch->then(Lara\Sql::raw(
                ', INDEX lara_workflow_dispatch_ready (route, available, id), INDEX lara_workflow_dispatch_run (run_id))',
            )),
            $receipt,
        ];
    }
    return vec[
        $dispatch->then(Lara\Sql::raw(')')),
        Lara\Sql::raw(
            'CREATE INDEX IF NOT EXISTS lara_workflow_dispatch_ready ON lara_workflow_dispatches (route, available, id)',
        ),
        Lara\Sql::raw(
            'CREATE INDEX IF NOT EXISTS lara_workflow_dispatch_run ON lara_workflow_dispatches (run_id)',
        ),
        $receipt,
    ];
}
