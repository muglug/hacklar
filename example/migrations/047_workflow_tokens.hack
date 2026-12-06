namespace App\Migrations;

use namespace Lara;

function m_047_workflow_tokens(Lara\Dialect $dialect): vec<Lara\Sql> {
    $position = Lara\Sql::raw(
        'ALTER TABLE lara_workflow_data ADD COLUMN token_position BIGINT NOT NULL DEFAULT 0',
    );
    $table = Lara\Sql::raw(
        'CREATE TABLE IF NOT EXISTS lara_workflow_tokens (token_id CHAR(64) PRIMARY KEY, run_id CHAR(48) NOT NULL, inbox_id CHAR(64) NOT NULL, FOREIGN KEY(run_id) REFERENCES lara_workflow_runs(id) ON DELETE CASCADE',
    );
    if ($dialect === Lara\Dialect::MYSQL)
        return vec[
            $position,
            $table->then(Lara\Sql::raw(', INDEX lara_token_run (run_id))')),
        ];
    return vec[
        $position,
        $table->then(Lara\Sql::raw(')')),
        Lara\Sql::raw(
            'CREATE INDEX IF NOT EXISTS lara_token_run ON lara_workflow_tokens (run_id)',
        ),
    ];
}
