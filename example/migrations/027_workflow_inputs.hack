namespace App\Migrations;

use namespace Hacklar;

function m_027_workflow_inputs(Hacklar\Dialect $_dialect): vec<Hacklar\Sql> {
    return vec[
        Hacklar\Sql::raw(
            'CREATE TABLE IF NOT EXISTS lara_workflow_inputs (run_id CHAR(48) PRIMARY KEY, payload MEDIUMTEXT, purge_on_finish INTEGER NOT NULL, recover_at BIGINT NOT NULL, result MEDIUMTEXT, FOREIGN KEY(run_id) REFERENCES lara_workflow_runs(id) ON DELETE CASCADE)',
        ),
        Hacklar\Sql::raw(
            'CREATE TABLE IF NOT EXISTS lara_workflow_signal_times (id CHAR(64) PRIMARY KEY, received_at BIGINT NOT NULL, FOREIGN KEY(id) REFERENCES lara_checkpoints(id) ON DELETE CASCADE)',
        ),
    ];
}
