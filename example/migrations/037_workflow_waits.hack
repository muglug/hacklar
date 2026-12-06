namespace App\Migrations;

use namespace Hacklar;

function m_037_workflow_waits(Hacklar\Dialect $dialect): vec<Hacklar\Sql> {
    $table = Hacklar\Sql::raw(
        'CREATE TABLE IF NOT EXISTS lara_workflow_waits (run_id CHAR(48) NOT NULL, wait_key CHAR(64) NOT NULL, position_no BIGINT NOT NULL, kind VARCHAR(8) NOT NULL, name MEDIUMTEXT NOT NULL, deadline BIGINT, ready_at BIGINT, PRIMARY KEY(run_id,wait_key,position_no), FOREIGN KEY(run_id) REFERENCES lara_workflow_runs(id) ON DELETE CASCADE',
    );
    $deliveries = Hacklar\Sql::raw(
        'CREATE TABLE IF NOT EXISTS lara_workflow_wake_deliveries (id CHAR(48) PRIMARY KEY, run_id CHAR(48) NOT NULL, FOREIGN KEY(run_id) REFERENCES lara_workflow_runs(id) ON DELETE CASCADE)',
    );
    $active = Hacklar\Sql::raw(
        'ALTER TABLE lara_workflow_inputs ADD COLUMN active_delivery CHAR(48)',
    );
    if ($dialect === Hacklar\Dialect::MYSQL)
        return vec[
            $table->then(
                Hacklar\Sql::raw(
                    ', INDEX lara_workflow_ready (ready_at,run_id))',
                ),
            ),
            $deliveries,
            $active,
        ];
    return vec[
        $table->then(Hacklar\Sql::raw(')')),
        Hacklar\Sql::raw(
            'CREATE INDEX IF NOT EXISTS lara_workflow_ready ON lara_workflow_waits (ready_at,run_id)',
        ),
        $deliveries,
        Hacklar\Sql::raw(
            'CREATE INDEX IF NOT EXISTS lara_workflow_wake_run ON lara_workflow_wake_deliveries (run_id)',
        ),
        $active,
    ];
}
