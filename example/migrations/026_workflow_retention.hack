namespace App\Migrations;

use namespace Lara;
function m_026_workflow_retention(Lara\Dialect $_dialect): vec<Lara\Sql> {
    return vec[
        Lara\Sql::raw(
            'CREATE TABLE IF NOT EXISTS lara_workflow_data (run_id CHAR(48) NOT NULL, kind VARCHAR(10) NOT NULL, data_key CHAR(64) NOT NULL, PRIMARY KEY(run_id,kind,data_key), FOREIGN KEY(run_id) REFERENCES lara_workflow_runs(id) ON DELETE CASCADE)',
        ),
        Lara\Sql::raw(
            'CREATE TABLE IF NOT EXISTS lara_retired_workflows (id CHAR(48) PRIMARY KEY)',
        ),
    ];
}
