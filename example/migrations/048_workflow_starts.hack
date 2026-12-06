namespace App\Migrations;

use namespace Hacklar;

function m_048_workflow_starts(Hacklar\Dialect $_dialect): vec<Hacklar\Sql> {
    return vec[
        Hacklar\Sql::raw(
            'CREATE TABLE IF NOT EXISTS lara_workflow_starts (start_id CHAR(64) PRIMARY KEY, run_id CHAR(48) NOT NULL UNIQUE)',
        ),
    ];
}
