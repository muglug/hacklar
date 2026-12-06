namespace App\Migrations;

use namespace Lara;
function m_024_workflow_attributes(Lara\Dialect $_dialect): vec<Lara\Sql> {
    return vec[Lara\Sql::raw(
        'CREATE TABLE IF NOT EXISTS lara_workflow_attributes (run_id CHAR(48) NOT NULL, label VARCHAR(80) NOT NULL, contents VARCHAR(255) NOT NULL, PRIMARY KEY(run_id,label), FOREIGN KEY(run_id) REFERENCES lara_workflow_runs(id) ON DELETE CASCADE)',
    )];
}
