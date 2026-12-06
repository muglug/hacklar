namespace App\Migrations;

use namespace Lara;

function m_048_workflow_starts(Lara\Dialect $_dialect): vec<Lara\Sql> {
    return vec[
        Lara\Sql::raw(
            'CREATE TABLE IF NOT EXISTS lara_workflow_starts (start_id CHAR(64) PRIMARY KEY, run_id CHAR(48) NOT NULL UNIQUE)',
        ),
    ];
}
