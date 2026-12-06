namespace App\Migrations;

use namespace Lara;

function m_035_workflow_deliveries(Lara\Dialect $_dialect): vec<Lara\Sql> {
    return vec[Lara\Sql::raw(
        'CREATE TABLE IF NOT EXISTS lara_workflow_deliveries (id CHAR(48) PRIMARY KEY, run_id CHAR(48) NOT NULL, generation INTEGER NOT NULL, UNIQUE(run_id,generation), FOREIGN KEY(run_id) REFERENCES lara_workflow_runs(id) ON DELETE CASCADE)',
    )];
}
