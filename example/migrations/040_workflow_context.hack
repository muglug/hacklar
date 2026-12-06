namespace App\Migrations;

use namespace Lara;

function m_040_workflow_context(Lara\Dialect $_dialect): vec<Lara\Sql> {
    return vec[Lara\Sql::raw(
        'ALTER TABLE lara_workflow_inputs ADD COLUMN run_context MEDIUMTEXT',
    )];
}
