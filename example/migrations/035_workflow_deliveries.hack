namespace App\Migrations;

use namespace Hacklar;

function m_035_workflow_deliveries(
    Hacklar\Dialect $_dialect,
): vec<Hacklar\Sql> {
    return vec[Hacklar\Sql::raw(
        'CREATE TABLE IF NOT EXISTS lara_workflow_deliveries (id CHAR(48) PRIMARY KEY, run_id CHAR(48) NOT NULL, generation INTEGER NOT NULL, UNIQUE(run_id,generation), FOREIGN KEY(run_id) REFERENCES lara_workflow_runs(id) ON DELETE CASCADE)',
    )];
}
