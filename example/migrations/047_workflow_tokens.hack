namespace App\Migrations;

use namespace Hacklar;

function m_047_workflow_tokens(Hacklar\Dialect $dialect): vec<Hacklar\Sql> {
    $position = Hacklar\Sql::raw(
        'ALTER TABLE lara_workflow_data ADD COLUMN token_position BIGINT NOT NULL DEFAULT 0',
    );
    $table = Hacklar\Sql::raw(
        'CREATE TABLE IF NOT EXISTS lara_workflow_tokens (token_id CHAR(64) PRIMARY KEY, run_id CHAR(48) NOT NULL, inbox_id CHAR(64) NOT NULL, FOREIGN KEY(run_id) REFERENCES lara_workflow_runs(id) ON DELETE CASCADE',
    );
    if ($dialect === Hacklar\Dialect::MYSQL)
        return vec[
            $position,
            $table->then(Hacklar\Sql::raw(', INDEX lara_token_run (run_id))')),
        ];
    return vec[
        $position,
        $table->then(Hacklar\Sql::raw(')')),
        Hacklar\Sql::raw(
            'CREATE INDEX IF NOT EXISTS lara_token_run ON lara_workflow_tokens (run_id)',
        ),
    ];
}
