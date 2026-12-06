namespace App\Migrations;

use namespace Hacklar;
function m_026_workflow_retention(Hacklar\Dialect $_dialect): vec<Hacklar\Sql> {
    return vec[
        Hacklar\Sql::raw(
            'CREATE TABLE IF NOT EXISTS lara_workflow_data (run_id CHAR(48) NOT NULL, kind VARCHAR(10) NOT NULL, data_key CHAR(64) NOT NULL, PRIMARY KEY(run_id,kind,data_key), FOREIGN KEY(run_id) REFERENCES lara_workflow_runs(id) ON DELETE CASCADE)',
        ),
        Hacklar\Sql::raw(
            'CREATE TABLE IF NOT EXISTS lara_retired_workflows (id CHAR(48) PRIMARY KEY)',
        ),
    ];
}
