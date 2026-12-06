namespace App\Migrations;

use namespace Hacklar;

function m_040_workflow_context(Hacklar\Dialect $_dialect): vec<Hacklar\Sql> {
    return vec[Hacklar\Sql::raw(
        'ALTER TABLE lara_workflow_inputs ADD COLUMN run_context MEDIUMTEXT',
    )];
}
